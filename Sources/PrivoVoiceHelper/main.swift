// The PrivoVoice engine sidecar — the resident process that loads the Core AI model
// and transcribes, isolated from the UI. It also hosts the optional transcript
// formatter LLM, kept resident with a prefilled prompt cache between requests.
// Reads framed `EngineRequest`s from stdin, drives an `InProcessDictationEngine`,
// and writes `EngineResponse`s to stdout. If it crashes or hangs, the UI process
// survives and respawns it.

import Foundation
import MLX
import PrivoVoiceKit
import PrivoVoiceIPC
import VoixfulEngine

/// Thread-safe framed writer to a file handle (partials arrive off the engine's
/// reader task, concurrent with the request processor).
final class FrameWriter: @unchecked Sendable {
    private let handle: FileHandle
    private let lock = NSLock()
    init(_ handle: FileHandle) { self.handle = handle }
    func send(_ response: EngineResponse) {
        let data = response.encoded()
        lock.lock(); defer { lock.unlock() }
        try? handle.write(contentsOf: data)
    }
}

@main
struct EngineHelper {
    static func main() async {
        // A dead parent pipe would otherwise SIGPIPE us mid-write; ignore it and
        // rely on EOF/`.quit` to exit.
        signal(SIGPIPE, SIG_IGN)

        let out = FrameWriter(.standardOutput)
        let engine = InProcessDictationEngine()

        // Blocking stdin reads on a dedicated thread → an async request stream.
        let (requests, continuation) = AsyncStream<EngineRequest>.makeStream(bufferingPolicy: .unbounded)
        let reader = Thread {
            let stdin = FileHandle.standardInput
            while let frame = FrameReader.read(from: stdin) {
                if let request = EngineRequest.decode(frame) {
                    continuation.yield(request)
                }
            }
            continuation.finish()   // parent closed the pipe
        }
        reader.stackSize = 1 << 20
        reader.start()

        // Serializes formatter warm/unload work: each hop awaits the previous
        // one, so the two reach the engine in request order while still
        // running OFF the serial request loop below (a `.begin` arriving
        // mid-load must not wedge behind ~2 s of model loading). Without the
        // chain, an off-loop warm and an on/off-loop unload are unordered at
        // the engine actor — a later unload could complete before an earlier
        // warm and leave ~1 GB resident that the app believes is gone.
        var residencyTask: Task<Void, Never>?

        // Process requests strictly in order.
        for await request in requests {
            switch request {
            case .ping:
                out.send(.pong)

            case let .begin(modelPath, backend, locale, sampleRate, channels):
                guard let resolved = ModelBackend(rawValue: backend) else {
                    out.send(.error("unknown backend '\(backend)'"))
                    continue
                }
                do {
                    try await engine.begin(
                        modelURL: URL(fileURLWithPath: modelPath),
                        backend: resolved,
                        locale: Locale(identifier: locale),
                        format: AudioStreamFormat(sampleRate: sampleRate, channels: channels),
                        onPartial: { text in out.send(.partial(text)) },
                        onModelLoading: { loading in out.send(.modelLoading(loading)) })
                    out.send(.ready)
                } catch {
                    out.send(.error("\(error)"))
                }

            case let .audio(samples):
                await engine.feed(samples)

            case .end:
                do {
                    let text = try await engine.end()
                    out.send(.final(text))
                } catch {
                    out.send(.error("\(error)"))
                }

            case .cancel:
                await engine.cancel()

            case let .format(text, modelPath, removesFillers, formatsLists, appliesCorrections):
                // The engine keeps the formatter LLM resident across requests,
                // so only the first format pays the model load. Serial loop:
                // a slow format blocks later requests — acceptable for v1.
                do {
                    let cleaned = try await engine.format(
                        text: text, modelPath: modelPath,
                        options: FormatterOptions(
                            removesFillers: removesFillers,
                            formatsLists: formatsLists,
                            appliesCorrections: appliesCorrections))
                    out.send(.formatted(cleaned))
                } catch {
                    out.send(.error("\(error)"))
                }

            case let .warmFormatter(modelPath, removesFillers, formatsLists, appliesCorrections):
                // Best-effort formatter warm-up (model load + kernel/prompt
                // cache priming, anchored for the caller's real options). Runs
                // off the serial request loop — but chained on `residencyTask`
                // so it stays ordered against unloads; the formatter itself
                // serializes against concurrent `.format`s. `.warmed` is
                // informational — the app fires-and-forgets, probes can await it.
                residencyTask = Task { [previous = residencyTask] in
                    await previous?.value
                    await engine.warmFormatter(
                        modelPath: modelPath,
                        options: FormatterOptions(
                            removesFillers: removesFillers,
                            formatsLists: formatsLists,
                            appliesCorrections: appliesCorrections))
                    out.send(.warmed)
                }

            case .unloadFormatter:
                // Fire-and-forget counterpart of `.warmFormatter`: drop the
                // resident formatter model (~1 GB), chained on `residencyTask`
                // so it can never overtake an earlier warm-up (and vice
                // versa). No response by design; the stderr line makes "did
                // the memory really go?" checkable from the parent's console
                // (stderr is inherited for debugging).
                residencyTask = Task { [previous = residencyTask] in
                    await previous?.value
                    await engine.unloadFormatter()
                    let s = Memory.snapshot()
                    let note = "[helper] formatter unloaded — MLX active \(s.activeMemory >> 20) MB, "
                        + "cache \(s.cacheMemory >> 20) MB\n"
                    FileHandle.standardError.write(Data(note.utf8))
                }

            case .quit:
                exit(0)
            }
        }

        // stdin hit EOF — the UI process is gone.
        exit(0)
    }
}
