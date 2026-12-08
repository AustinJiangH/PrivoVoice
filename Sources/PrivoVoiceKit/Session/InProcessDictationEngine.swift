// A `DictationEngine` that drives `VoixfulAnalyzer` in this process. This is the
// portable path (iOS, or a single-process macOS build) and is also what the
// engine sidecar runs inside itself.

import AVFoundation
import Foundation
import VoixfulSpeech
import VoixfulEngine
import VoixfulKit

public actor InProcessDictationEngine: DictationEngine {
    private var analyzer: VoixfulAnalyzer?
    private var inputContinuation: AsyncStream<AnalyzerInput>.Continuation?
    private var startTask: Task<Void, Error>?
    private var readerTask: Task<String?, Never>?
    private var format: AVAudioFormat?
    /// Resident transcript formatter (and the model directory it was built
    /// for), kept warm across utterances so only the first format cold-loads.
    private var formatter: TranscriptFormatter?
    private var formatterPath: String?
    /// The resident speech model (full-context backends): loaded + warmed once
    /// and reused by every utterance, so a dictation never reloads functions
    /// or re-pays first-pass costs. Replaced when another model is selected.
    private var resident: (path: String, load: Task<any ResidentModel, Error>, model: (any ResidentModel)?)?

    /// Keep the speech model loaded while it is the selected model; free it
    /// only under OS memory pressure (the next dictation then reloads it and
    /// says so). No idle timer: dictation comes in bursts with long gaps, and
    /// an idle offload is exactly the "warming up again" the user notices.
    static let residentOffload = OffloadPolicy(idle: nil, onMemoryPressure: true)

    public init() {}

    public func begin(
        modelURL: URL,
        backend: ModelBackend,
        locale: Locale,
        format streamFormat: AudioStreamFormat,
        onPartial: @escaping @Sendable (String) -> Void
    ) async throws {
        try await begin(modelURL: modelURL, backend: backend, locale: locale, format: streamFormat,
                        onPartial: onPartial, onModelLoading: { _ in })
    }

    public func begin(
        modelURL: URL,
        backend declaredBackend: ModelBackend,
        locale: Locale,
        format streamFormat: AudioStreamFormat,
        onPartial: @escaping @Sendable (String) -> Void,
        onModelLoading: @escaping @Sendable (Bool) -> Void
    ) async throws {
        guard let fmt = AVAudioFormat(
            standardFormatWithSampleRate: streamFormat.sampleRate,
            channels: AVAudioChannelCount(max(1, streamFormat.channels))
        ) else {
            throw EngineError.badFormat
        }
        let backend = TranscriberFactory.resolvedBackend(modelURL: modelURL, declared: declaredBackend)
        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .unbounded)
        self.format = fmt
        self.inputContinuation = continuation

        guard TranscriberFactory.usesResidency(backend) else {
            // Streaming (Nemotron): a fresh transcriber per utterance, built up
            // front so a bad model fails before capture; it loads in prepare().
            let transcriber = try TranscriberFactory.makeLive(
                modelURL: modelURL, backend: backend, locale: locale)
            onModelLoading(true)
            run(transcriber, stream: stream, onPartial: onPartial,
                loaded: { onModelLoading(false) })
            return
        }

        // Full-context: the shared resident model. Returning promptly matters
        // (the sidecar acks `.begin` only after this returns, under a 20 s
        // timeout, and the mic audio is held until then): a cold load runs in
        // `startTask`, and the audio fed meanwhile queues in `stream`.
        let load = residentLoad(modelURL: modelURL, backend: backend, locale: locale)
        let path = modelURL.path
        let ready = await isReady(path: path)
        onModelLoading(!ready)
        self.startTask = Task {
            let model: any ResidentModel
            do { model = try await load.value } catch {
                self.loadFailed(path: path)   // the next begin retries
                throw error
            }
            self.loaded(model, path: path)
            let transcriber = try await model.transcriber(locale: locale)   // reloads if offloaded
            // Cancelled while loading: never wire up a session nobody ends.
            if Task.isCancelled { await transcriber.cancel(); throw CancellationError() }
            if !ready { onModelLoading(false) }
            try await self.start(transcriber, stream: stream, onPartial: onPartial)
        }
    }

    /// The resident model for `modelURL`, loading it when it isn't resident
    /// (and dropping a different one: one speech model at a time).
    private func residentLoad(modelURL: URL, backend: ModelBackend, locale: Locale)
        -> Task<any ResidentModel, Error> {
        if let resident, resident.path == modelURL.path { return resident.load }
        if let old = resident?.load {
            Task { if let model = try? await old.value { await model.unload() } }
        }
        let load = Task<any ResidentModel, Error> {
            try await loadResidentModel(
                model: modelURL, locale: locale, backend: backend, offload: Self.residentOffload)
        }
        resident = (modelURL.path, load, nil)
        return load
    }

    /// The resident model for `path` has finished loading and is warm (not
    /// offloaded under memory pressure, not reloading).
    private func isReady(path: String) async -> Bool {
        guard let resident, resident.path == path, let model = resident.model else { return false }
        return await model.state == .ready
    }

    private func loadFailed(path: String) {
        if resident?.path == path { resident = nil }
    }

    private func loaded(_ model: any ResidentModel, path: String) {
        guard resident?.path == path else { return }
        resident?.model = model
    }

    /// Drop the cached resident speech model (tests, memory).
    public func unloadSpeechModel() async {
        guard let load = resident?.load else { return }
        resident = nil
        await (try? load.value)?.unload()
    }

    /// Wire `transcriber` into a fresh analyzer and start pumping `stream`.
    private func start(
        _ transcriber: any Transcribing, stream: AsyncStream<AnalyzerInput>,
        onPartial: @escaping @Sendable (String) -> Void
    ) async throws {
        let analyzer = VoixfulAnalyzer(modules: [transcriber])
        self.analyzer = analyzer
        self.readerTask = Self.reader(transcriber, onPartial: onPartial)
        try await analyzer.start(inputSequence: stream)
    }

    private func run(
        _ transcriber: any Transcribing, stream: AsyncStream<AnalyzerInput>,
        onPartial: @escaping @Sendable (String) -> Void, loaded: @escaping @Sendable () -> Void
    ) {
        let analyzer = VoixfulAnalyzer(modules: [transcriber])
        self.analyzer = analyzer
        self.readerTask = Self.reader(transcriber, onPartial: onPartial)
        // Cold-load the model + start pumping in the background; end() waits on it.
        self.startTask = Task {
            try await analyzer.start(inputSequence: stream)
            loaded()
        }
    }

    /// Read results: partials via the callback, keep the last final.
    private static func reader(
        _ transcriber: any Transcribing, onPartial: @escaping @Sendable (String) -> Void
    ) -> Task<String?, Never> {
        Task {
            var lastFinal: String?
            do {
                for try await result in transcriber.results {
                    let text = String(result.text.characters)
                    if result.isFinal { lastFinal = text } else { onPartial(text) }
                }
            } catch {
                // Surfaced by end()/cancel() via the empty/failed transcript.
            }
            return lastFinal
        }
    }

    public func feed(_ samples: [Float]) {
        guard let inputContinuation, let format,
              let buffer = Self.makeBuffer(samples, format: format) else { return }
        inputContinuation.yield(AnalyzerInput(buffer: buffer))
    }

    public func end() async throws -> String {
        inputContinuation?.finish()
        do {
            try await startTask?.value
            try await analyzer?.finalizeAndFinishThroughEndOfInput()
        } catch {
            // prepare()/finalize threw and never closed the result stream — cancel
            // so the reader unblocks instead of hanging forever.
            await analyzer?.cancelAndFinishNow()
            cleanup()
            throw EngineError.transcription("\(error)")
        }
        let final = (await readerTask?.value ?? nil) ?? ""
        cleanup()
        return final.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func cancel() async {
        inputContinuation?.finish()
        startTask?.cancel()
        await analyzer?.cancelAndFinishNow()
        readerTask?.cancel()
        cleanup()
    }

    /// Cancellation-responsive: cancelling the calling task (the session's
    /// polish timeout) stops the generation within a token and throws — see
    /// `TranscriptFormatter.format`.
    public func format(
        text: String, modelPath: String, options: FormatterOptions
    ) async throws -> String {
        try await resolvedFormatter(modelPath: modelPath).format(text, options: options)
    }

    /// Load the formatter model + warm its kernels and prompt cache (anchored
    /// for `options`, so the user's real toggles don't re-anchor on the first
    /// format). Returns when the warm-up attempt finishes (callers
    /// fire-and-forget it); failure is swallowed — the first real format then
    /// cold-loads as before.
    public func warmFormatter(modelPath: String, options: FormatterOptions) async {
        try? await resolvedFormatter(modelPath: modelPath).prewarm(options: options)
    }

    /// Drop the resident formatter (model container + prompt cache, ~1 GB).
    /// The formatter is asked to unload its own heavy state explicitly —
    /// merely dropping our reference leaves the weights resident until the
    /// actor's deferred deallocation, which can be arbitrarily late. The next
    /// format — if any — reloads as on first use (cheap within the same
    /// process: the kernels stay JIT-compiled and the weights page-cached).
    public func unloadFormatter() async {
        // Nil the reference BEFORE the await: actor reentrancy would otherwise
        // let a racing warm/format grab the outgoing instance mid-unload and
        // reload ~1 GB into a formatter nothing references — which could then
        // never be unloaded.
        let outgoing = formatter
        formatter = nil
        formatterPath = nil
        await outgoing?.unload()
    }

    /// The resident formatter for `modelPath` (rebuilt if the path changed).
    private func resolvedFormatter(modelPath: String) -> TranscriptFormatter {
        if formatter == nil || formatterPath != modelPath {
            // Unload a replaced instance explicitly (fire-and-forget) — same
            // reasoning as `unloadFormatter`: dropping the reference alone
            // leaves its weights resident indefinitely. The reference is
            // already swapped out by the time the task runs, so a concurrent
            // request can only see the new instance.
            if let outgoing = formatter {
                Task { await outgoing.unload() }
            }
            formatter = TranscriptFormatter(directory: URL(fileURLWithPath: modelPath))
            formatterPath = modelPath
        }
        return formatter!
    }

    private func cleanup() {
        analyzer = nil
        inputContinuation = nil
        startTask = nil
        readerTask = nil
        format = nil
    }

    /// Wrap mono Float32 samples in an `AVAudioPCMBuffer` at `format`.
    private static func makeBuffer(_ samples: [Float], format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard !samples.isEmpty,
              let buffer = AVAudioPCMBuffer(pcmFormat: format,
                                            frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData else { return nil }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { src in
            channel[0].update(from: src.baseAddress!, count: samples.count)
        }
        return buffer
    }

    enum EngineError: Error, CustomStringConvertible {
        case badFormat
        case transcription(String)
        var description: String {
            switch self {
            case .badFormat: return "Unsupported audio format."
            case .transcription(let m): return m
            }
        }
    }
}
