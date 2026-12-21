// The macOS `DictationEngine` that runs transcription in the sidecar process.
//
// Spawns `PrivoVoiceHelper` lazily, keeps it resident across utterances, and
// forwards begin/audio/end over the stdio protocol. If the sidecar dies, the
// reader hits EOF (or, should something else still hold its pipe open, the
// process's termination handler fires), any in-flight `begin()`/`end()` fails
// with `DictationEngineError.crashed`, and the next `begin()` respawns it — the
// UI process is never taken down by an engine crash. Whether to respawn, and
// how often, is the session's call (see `DictationController`).
//
// Requests are written on a per-process serial queue, never on the actor: a
// sidecar that stops reading (busy, or suspended while the crash reporter
// runs) would otherwise block the actor in `write(2)` once the pipe fills, and
// with it every timeout and the termination handling that unsticks the UI.

import Foundation
import os
import PrivoVoiceKit
import PrivoVoiceIPC
import VoixfulEngine

public actor HelperProcessDictationEngine: DictationEngine {
    private let helperURL: URL

    private static let log = Logger(subsystem: "com.privovoice.app", category: "engine")

    private var process: Process?
    private var stdin: RequestWriter?
    /// A begin succeeded and its `end()`/`cancel()` hasn't come yet.
    private var sessionOpen = false
    /// The sidecar died while a session was open (between begin and end, so
    /// nothing was pending to fail): the coming `end()` throws `.crashed`
    /// instead of returning an empty transcript.
    private var sessionLostToCrash = false
    private var consumeTask: Task<Void, Never>?
    private var onPartial: (@Sendable (String) -> Void)?
    private var onModelLoading: (@Sendable (Bool) -> Void)?
    private var pendingBegin: CheckedContinuation<Void, Error>?
    private var pendingEnd: CheckedContinuation<String, Error>?
    private var pendingFormat: CheckedContinuation<String, Error>?
    private var beginTimeout: Task<Void, Never>?
    private var endTimeout: Task<Void, Never>?
    private var formatTimeout: Task<Void, Never>?
    /// Which spawned sidecar the reader/termination callbacks belong to.
    /// Incremented on every spawn AND on `killProcess()`: a killed process's
    /// reader keeps draining until EOF, and without the epoch its late frames /
    /// termination would clobber a freshly respawned sidecar's state (failing
    /// the new pending begin with `.crashed`, nilling the new stdin).
    private var processGeneration = 0
    /// True from sending a `.format` until its OUTCOME frame (`.formatted` /
    /// `.error`) arrives or the sidecar dies. Deliberately outlives a
    /// cooperatively- or hard-cancelled continuation: the sidecar's serial
    /// loop guarantees the format's outcome frame precedes any later
    /// request's response, so while this is set an incoming `.error` is
    /// consumed as the format's outcome (dropped when nothing awaits it, like
    /// a late `.formatted`) and never misrouted to a NEW session's pending
    /// begin/end. Recovery when the outcome never comes: both cancel paths
    /// disarm the 75 s wedge timer (`cancelPendingFormat` explicitly,
    /// `cancel()` via `resumeFormat`), delegating a genuinely hung sidecar to
    /// the next begin's 20 s timeout, which kills and respawns it.
    private var formatInFlight = false
    /// Which `format()` call a cooperative-cancel hop belongs to — the hop is
    /// concurrent, so without this a stale cancel could fail a LATER format's
    /// continuation.
    private var formatEpoch = 0

    /// A begin that hasn't acknowledged (`.ready`/`.error`) in this long is
    /// treated as a hung sidecar. `.begin` only builds the transcriber (the model
    /// loads later), so this is generous.
    private let beginTimeoutSeconds: UInt64 = 20
    /// A finalize that doesn't return in this long is treated as a hang.
    private let endTimeoutSeconds: UInt64 = 60
    /// A transcript format that doesn't answer in this long means the sidecar's
    /// serial loop is wedged behind a hung generate — kill it so the next
    /// request respawns a clean one. Purely a wedge-guard: the SESSION's
    /// fallback is its own (shorter, 60 s) timeout, which cancels `format`
    /// cooperatively without killing a sidecar that's merely slow.
    private let formatTimeoutSeconds: UInt64 = 75

    public init(helperURL: URL) {
        self.helperURL = helperURL
    }

    // MARK: DictationEngine

    public func begin(
        modelURL: URL, backend: ModelBackend, locale: Locale,
        format: AudioStreamFormat, onPartial: @escaping @Sendable (String) -> Void
    ) async throws {
        try await begin(modelURL: modelURL, backend: backend, locale: locale, format: format,
                        onPartial: onPartial, onModelLoading: { _ in })
    }

    public func begin(
        modelURL: URL, backend: ModelBackend, locale: Locale,
        format: AudioStreamFormat, onPartial: @escaping @Sendable (String) -> Void,
        onModelLoading: @escaping @Sendable (Bool) -> Void
    ) async throws {
        try ensureRunning()
        self.onPartial = onPartial
        self.onModelLoading = onModelLoading
        sessionOpen = false
        sessionLostToCrash = false
        // Await the sidecar's ack so a bad model/backend surfaces as a thrown
        // error here (not a silent empty transcript later).
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            pendingBegin = c
            send(.begin(
                modelPath: modelURL.path, backend: backend.rawValue, locale: locale.identifier,
                sampleRate: format.sampleRate, channels: format.channels))
            let seconds = beginTimeoutSeconds
            beginTimeout = Task { [weak self] in
                try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
                await self?.timedOut(begin: true)
            }
        }
        sessionOpen = true
    }

    public func feed(_ samples: [Float]) {
        send(.audio(samples))
    }

    public func end() async throws -> String {
        let wasOpen = sessionOpen
        sessionOpen = false
        guard process != nil else {
            if wasOpen || sessionLostToCrash {
                sessionLostToCrash = false
                throw DictationEngineError.crashed
            }
            return ""
        }
        return try await withCheckedThrowingContinuation { continuation in
            pendingEnd = continuation
            send(.end)
            let seconds = endTimeoutSeconds
            endTimeout = Task { [weak self] in
                try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
                await self?.timedOut(begin: false)
            }
        }
    }

    public func cancel() {
        sessionOpen = false
        sessionLostToCrash = false
        send(.cancel)
        resumeBegin(.failure(HelperError.cancelled))
        resumeEnd(.success(""))
        resumeFormat(.failure(HelperError.cancelled))
    }

    /// Format the final transcript in the sidecar (the formatter LLM stays
    /// resident there). Any failure is thrown; the session layer falls back to
    /// the raw transcript. Cancellation-responsive: cancelling the calling
    /// task (the session's polish timeout) fails the wait promptly with
    /// `CancellationError` — the sidecar itself is left alone (its late
    /// outcome frame is consumed via `formatInFlight`; a genuinely hung
    /// sidecar is recycled by the next begin's timeout — see
    /// `cancelPendingFormat`).
    public func format(
        text: String, modelPath: String, options: FormatterOptions
    ) async throws -> String {
        try ensureRunning()
        try Task.checkCancellation()
        formatEpoch += 1
        let epoch = formatEpoch
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                pendingFormat = continuation
                formatInFlight = true
                send(.format(text: text, modelPath: modelPath,
                             removesFillers: options.removesFillers,
                             formatsLists: options.formatsLists,
                             appliesCorrections: options.appliesCorrections))
                let seconds = formatTimeoutSeconds
                formatTimeout = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
                    await self?.formatTimedOut()
                }
            }
        } onCancel: {
            // Runs concurrently with the actor — hop onto it; the actor method
            // no-ops if the format already resumed (response/timeout/kill).
            Task { await self.cancelPendingFormat(epoch: epoch) }
        }
    }

    /// Fire-and-forget: spawn the sidecar if needed and ask it to pre-load the
    /// formatter model, anchored for the caller's real options. No
    /// continuation — the sidecar's `.warmed` ack is ignored here (see
    /// `handle(_:)`); if the spawn or load fails, the first real format simply
    /// pays the cold cost as before.
    public func warmFormatter(modelPath: String, options: FormatterOptions) async {
        try? ensureRunning()
        send(.warmFormatter(modelPath: modelPath,
                            removesFillers: options.removesFillers,
                            formatsLists: options.formatsLists,
                            appliesCorrections: options.appliesCorrections))
    }

    /// Fire-and-forget: drop the sidecar's resident formatter model (~1 GB).
    /// Never spawns a sidecar just to unload — no process means nothing is
    /// resident.
    public func unloadFormatter() async {
        guard process != nil else { return }
        send(.unloadFormatter)
    }

    /// Stop the sidecar so nothing holds the speech model (or its Core AI
    /// cache) any more: ask it to quit, give it a moment, then SIGTERM and
    /// finally SIGKILL. Returns once the process has exited (or after the
    /// last resort). Anything still waiting on it fails as cancelled; the
    /// next request spawns a fresh sidecar that loads cold. Not a crash: the
    /// session's crash counting never sees it.
    public func unloadSpeechModel() async {
        guard let proc = process else { return }
        // Detach first so the dying process's frames/termination are ignored
        // (same epoch rule as `killProcess`).
        send(.quit)
        processGeneration += 1
        formatInFlight = false
        sessionOpen = false
        sessionLostToCrash = false
        resumeBegin(.failure(HelperError.cancelled))
        resumeEnd(.failure(HelperError.cancelled))
        resumeFormat(.failure(HelperError.cancelled))
        process = nil
        stdin = nil
        onPartial = nil
        onModelLoading = nil
        consumeTask = nil

        // `.quit` is handled between requests; a sidecar busy in a long
        // request gets SIGTERM, then SIGKILL.
        if await waitForExit(proc, seconds: 3) { return }
        proc.terminate()
        if await waitForExit(proc, seconds: 2) { return }
        kill(proc.processIdentifier, SIGKILL)
        _ = await waitForExit(proc, seconds: 2)
    }

    private func waitForExit(_ proc: Process, seconds: Double) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while proc.isRunning {
            if Date() >= deadline { return false }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return true
    }

    /// The caller's task was cancelled (the session already fell back to the
    /// raw transcript): fail the waiting continuation, but do NOT kill the
    /// sidecar — it may be merely slow, and its late outcome frame is
    /// consumed via `formatInFlight` (see that flag's doc). The 75 s wedge
    /// timer is disarmed too: it exists to catch a hung format while a caller
    /// still waits; once nobody waits, letting it fire could kill a HEALTHY
    /// sidecar much later — one that already answered and moved on, or a
    /// respawned one busy with a new session. A genuinely hung sidecar is
    /// instead recycled by the next begin's 20 s timeout.
    private func cancelPendingFormat(epoch: Int) {
        guard epoch == formatEpoch, let continuation = pendingFormat else { return }
        pendingFormat = nil
        formatTimeout?.cancel(); formatTimeout = nil
        continuation.resume(throwing: CancellationError())
    }

    /// No `.formatted`/`.error` for the in-flight format within the window —
    /// the serial request loop is wedged behind a hung generate. Fail any
    /// still-pending wait and kill the sidecar so the next request respawns a
    /// clean one. A late `.formatted` after this is dropped by `handle(_:)`.
    private func formatTimedOut() {
        guard formatInFlight else { return }
        formatInFlight = false
        resumeFormat(.failure(HelperError.timeout))
        killProcess()
    }

    /// A pending begin/end didn't get a response in time — fail it and kill the
    /// sidecar so the next `begin()` respawns a clean one.
    private func timedOut(begin: Bool) {
        let stillPending = begin ? (pendingBegin != nil) : (pendingEnd != nil)
        guard stillPending else { return }
        if begin { resumeBegin(.failure(HelperError.timeout)) }
        else { resumeEnd(.failure(HelperError.timeout)) }
        killProcess()
    }

    // MARK: Process lifecycle

    private func ensureRunning() throws {
        if let process, process.isRunning { return }

        let proc = Process()
        proc.executableURL = helperURL
        let inPipe = Pipe()
        let outPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        // stderr inherits the parent's for debug visibility.
        let generation = processGeneration + 1
        // Backstop for EOF: if anything else still holds the sidecar's stdout
        // open, the reader never sees EOF — the exit itself still reaches us.
        // A short grace lets the EOF path (which first drains the frames the
        // sidecar wrote before dying) win the usual race.
        proc.terminationHandler = { [weak self] process in
            let reason = process.terminationReason == .uncaughtSignal ? "signal" : "exit"
            let status = process.terminationStatus
            Self.log.error("engine helper ended: \(reason, privacy: .public) \(status, privacy: .public)")
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 250_000_000)
                await self?.handleTermination(generation: generation)
            }
        }
        try proc.run()

        processGeneration = generation
        self.process = proc
        self.stdin = RequestWriter(inPipe.fileHandleForWriting)

        // Decode the sidecar's stdout on a dedicated thread, funnel through an
        // ordered stream so partials always precede the final they belong to.
        let (responses, continuation) = AsyncStream<EngineResponse>.makeStream(bufferingPolicy: .unbounded)
        let reader = ResponseReader(
            handle: outPipe.fileHandleForReading,
            onFrame: { continuation.yield($0) },
            onEOF: { continuation.finish() })
        reader.start()

        // The epoch pins every frame (and the EOF) to the process it came
        // from: a killed process's reader drains to EOF in the background, and
        // its stale frames/termination must not touch a respawned sidecar.
        consumeTask = Task { [weak self] in
            for await response in responses { await self?.handle(response, generation: generation) }
            await self?.handleTermination(generation: generation)
        }
    }

    private func handle(_ response: EngineResponse, generation: Int) {
        guard generation == processGeneration else { return }   // stale reader
        switch response {
        case .pong:
            break
        case .ready:
            resumeBegin(.success(()))
        case let .partial(text):
            onPartial?(text)
        case let .modelLoading(loading):
            onModelLoading?(loading)
        case let .final(text):
            resumeEnd(.success(text))
        case let .formatted(text):
            formatInFlight = false
            // No pending format (timeout/cancel already resumed it) ⇒ a late
            // response from a recycled request — drop it (resumeFormat still
            // cancels the wedge-guard: the sidecar answered, it isn't hung).
            resumeFormat(.success(text))
        case .warmed:
            break   // warm-ups are fire-and-forget; the ack is informational
        case let .error(message):
            // Route by what the serial sidecar loop must answer next. While a
            // format's outcome is still expected — including after a
            // cancelled continuation already resumed (see `formatInFlight`) —
            // this error IS that outcome: consume it (a no-op resume when
            // nothing awaits, mirroring the late-`.formatted` drop) so it can
            // never fail a NEW session's begin/end sent behind the format.
            // Otherwise a begin-time failure (bad model) routes to the pending
            // begin, a finalize failure to the pending end.
            if formatInFlight {
                formatInFlight = false
                resumeFormat(.failure(HelperError.engine(message)))
            } else if pendingBegin != nil {
                resumeBegin(.failure(HelperError.engine(message)))
            } else if pendingEnd != nil {
                resumeEnd(.failure(HelperError.engine(message)))
            } else {
                // Nothing expected at all — a stray frame; resumeFormat is a
                // no-op here but keeps any stale wedge timer disarmed.
                resumeFormat(.failure(HelperError.engine(message)))
            }
        }
    }

    /// The sidecar exited (crash or clean). Fail any in-flight begin/end and clear
    /// state so the next `begin()` respawns it.
    private func handleTermination(generation: Int) {
        guard generation == processGeneration else { return }   // stale reader
        // Handle each death once (EOF and the termination handler both report
        // it); frames from the dead process are dropped from here on.
        processGeneration += 1
        formatInFlight = false
        if sessionOpen {
            sessionOpen = false
            sessionLostToCrash = true
        }
        // Whatever was loading isn't any more — the UI must not keep
        // saying "Warming up" for a dead process.
        onModelLoading?(false)
        resumeBegin(.failure(DictationEngineError.crashed))
        resumeEnd(.failure(DictationEngineError.crashed))
        resumeFormat(.failure(DictationEngineError.crashed))
        process = nil
        stdin = nil
        onPartial = nil
        onModelLoading = nil
        consumeTask = nil
    }

    private func killProcess() {
        // Invalidate the dying process's reader immediately — it stays alive
        // until EOF, and its late frames/termination must not clobber the
        // sidecar the next request spawns.
        processGeneration += 1
        formatInFlight = false
        process?.terminate()
        process = nil
        stdin = nil
    }

    private func send(_ request: EngineRequest) {
        stdin?.send(request.encoded())
    }

    private func resumeBegin(_ result: Result<Void, Error>) {
        beginTimeout?.cancel(); beginTimeout = nil
        guard let continuation = pendingBegin else { return }
        pendingBegin = nil
        continuation.resume(with: result)
    }

    private func resumeEnd(_ result: Result<String, Error>) {
        endTimeout?.cancel(); endTimeout = nil
        guard let continuation = pendingEnd else { return }
        pendingEnd = nil
        continuation.resume(with: result)
    }

    private func resumeFormat(_ result: Result<String, Error>) {
        formatTimeout?.cancel(); formatTimeout = nil
        guard let continuation = pendingFormat else { return }
        pendingFormat = nil
        continuation.resume(with: result)
    }

    enum HelperError: Error, CustomStringConvertible {
        case timeout
        case cancelled
        case engine(String)
        var description: String {
            switch self {
            case .timeout: return "The transcription engine stopped responding."
            case .cancelled: return "Cancelled."
            case .engine(let m): return m
            }
        }
    }
}

/// Writes request frames to one sidecar's stdin on its own serial queue, in
/// order, so a full pipe never blocks the engine actor. SIGPIPE is disabled on
/// the descriptor: writing to a dead sidecar fails with EPIPE (ignored — the
/// termination path reports the crash) instead of killing the app.
private final class RequestWriter: @unchecked Sendable {
    private let handle: FileHandle
    private let queue = DispatchQueue(label: "com.privovoice.engine.writer")

    init(_ handle: FileHandle) {
        self.handle = handle
        _ = fcntl(handle.fileDescriptor, F_SETNOSIGPIPE, 1)
    }

    func send(_ data: Data) {
        queue.async { [handle] in try? handle.write(contentsOf: data) }
    }
}

/// Owns the blocking read loop off the actor. `@unchecked Sendable` so the
/// non-Sendable `FileHandle` can be read on its own thread; only this object
/// touches it.
private final class ResponseReader: @unchecked Sendable {
    private let handle: FileHandle
    private let onFrame: @Sendable (EngineResponse) -> Void
    private let onEOF: @Sendable () -> Void

    init(handle: FileHandle,
         onFrame: @escaping @Sendable (EngineResponse) -> Void,
         onEOF: @escaping @Sendable () -> Void) {
        self.handle = handle
        self.onFrame = onFrame
        self.onEOF = onEOF
    }

    func start() {
        let thread = Thread { [self] in
            while let frame = FrameReader.read(from: handle) {
                if let response = EngineResponse.decode(frame) { onFrame(response) }
            }
            onEOF()
        }
        thread.stackSize = 1 << 20
        thread.start()
    }
}
