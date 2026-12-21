// State-machine tests for DictationController, driven by a mock capture + mock
// engine (no real mic, no model). These guard the bugs the pre-merge review
// found: session overlap on re-press, and dropped tail audio on release.

import XCTest
import Foundation
import AVFoundation
import VoixfulSpeech
import VoixfulEngine
@testable import PrivoVoiceKit

// MARK: - Mocks

/// A synthetic capture with an eager unbounded stream, so a test can `yield`
/// buffers at any time (they buffer until the controller's forwarder drains).
final class MockCapture: AudioCapturing, @unchecked Sendable {
    let format: AVAudioFormat?
    private let stream: AsyncStream<AnalyzerInput>
    private let continuation: AsyncStream<AnalyzerInput>.Continuation
    private(set) var didStart = false
    private(set) var didStop = false

    init(format: AVAudioFormat? = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)) {
        self.format = format
        (self.stream, self.continuation) =
            AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .unbounded)
    }
    func inputFormat() -> AVAudioFormat? { format }
    func makeStream() -> AsyncStream<AnalyzerInput> { stream }
    func start() throws { didStart = true }
    func stop() { didStop = true; continuation.finish() }
    func yield(frames: Int, value: Float = 0.5) {
        continuation.yield(AnalyzerInput(buffer: Self.buffer(frames: frames, value: value)))
    }
    static func buffer(frames: Int, value: Float) -> AVAudioPCMBuffer {
        let fmt = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
        let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(frames))!
        buf.frameLength = AVAudioFrameCount(frames)
        let ch = buf.floatChannelData![0]
        for i in 0..<frames { ch[i] = value }
        return buf
    }
}

/// Records begin/feed/end/cancel calls for assertions.
actor MockEngine: DictationEngine {
    private(set) var beginCount = 0
    private(set) var fedBatches = 0
    private(set) var fedSamples = 0
    private(set) var endCount = 0
    private(set) var cancelCount = 0
    /// The locale of the most recent `begin`.
    private(set) var lastLocale: Locale?
    var finalText = "Hello."
    var throwOnBegin: Error?
    var throwOnEnd: Error?
    /// Simulates a slow `begin` (a busy sidecar / warming engine).
    var beginDelayNanos: UInt64 = 0
    private var onPartial: (@Sendable (String) -> Void)?
    /// When set, `begin` reports this loading state (like the real engines).
    var reportsLoading: Bool?
    private var onModelLoading: (@Sendable (Bool) -> Void)?

    func begin(modelURL: URL, backend: ModelBackend, locale: Locale, format: AudioStreamFormat,
               onPartial: @escaping @Sendable (String) -> Void,
               onModelLoading: @escaping @Sendable (Bool) -> Void) async throws {
        self.onModelLoading = onModelLoading
        try await begin(modelURL: modelURL, backend: backend, locale: locale, format: format,
                        onPartial: onPartial)
        if let reportsLoading { onModelLoading(reportsLoading) }
    }
    func emitModelLoading(_ loading: Bool) { onModelLoading?(loading) }
    func setReportsLoading(_ v: Bool?) { reportsLoading = v }

    func begin(modelURL: URL, backend: ModelBackend, locale: Locale,
               format: AudioStreamFormat, onPartial: @escaping @Sendable (String) -> Void) async throws {
        beginCount += 1
        events.append("begin")
        lastLocale = locale
        self.onPartial = onPartial
        if beginDelayNanos > 0 { try? await Task.sleep(nanoseconds: beginDelayNanos) }
        if let throwOnBegin { throw throwOnBegin }
    }
    func feed(_ samples: [Float]) { fedBatches += 1; fedSamples += samples.count }
    func end() async throws -> String {
        endCount += 1
        if let throwOnEnd { throw throwOnEnd }
        return finalText
    }
    func cancel() { cancelCount += 1 }
    /// `unloadSpeechModel` calls, in order with begins (`events`).
    private(set) var unloadCount = 0
    private(set) var events: [String] = []
    func unloadSpeechModel() async { unloadCount += 1; events.append("unload") }
    func note(_ event: String) { events.append(event) }
    func emitPartial(_ t: String) { onPartial?(t) }
    struct Boom: Error {}
}

/// Hands out fresh MockCaptures and remembers them.
final class CaptureBox: @unchecked Sendable {
    private let lock = NSLock()
    private var made: [MockCapture] = []
    var all: [MockCapture] { lock.lock(); defer { lock.unlock() }; return made }
    func factory() -> @Sendable () -> any AudioCapturing {
        { let c = MockCapture(); self.lock.lock(); self.made.append(c); self.lock.unlock(); return c }
    }
}

// MARK: - Tests

final class DictationControllerTests: XCTestCase {

    @MainActor
    private func makeController(
        engine: MockEngine, makeCapture: @escaping @Sendable () -> any AudioCapturing,
        installed: Bool = true, modelID: String? = nil, localeIdentifier: String? = nil
    ) throws -> (DictationController, AppState) {
        let tmp = scratchDirectory("controller")
        let settings = AppSettings(storeURL: tmp.appending(path: "settings.json"))
        settings.modelsDirectory = tmp.appending(path: "models")
        let store = ModelStore(settings: settings)
        if let localeIdentifier { settings.localeIdentifier = localeIdentifier }
        if installed {
            let spec = try XCTUnwrap(modelID.map { ModelCatalog.spec(id: $0) } ?? ModelCatalog.all[0])
            let asset = store.installURL(for: spec)
            try FileManager.default.createDirectory(at: asset, withIntermediateDirectories: true)
            try Data("x".utf8).write(to: asset.appending(path: "marker"))
            settings.selectedModelID = spec.id
            store.refresh()
        }
        let appState = AppState()
        let controller = DictationController(
            appState: appState, settings: settings, store: store,
            engine: engine, makeCapture: makeCapture)
        return (controller, appState)
    }

    /// Poll an async condition on the main actor until true or timeout.
    @MainActor
    private func waitUntil(_ condition: @escaping () async -> Bool,
                           timeout: TimeInterval = 5,
                           file: StaticString = #filePath, line: UInt = #line) async {
        let deadline = Date().addingTimeInterval(timeout)
        while await !condition() {
            if Date() > deadline { XCTFail("timed out waiting for condition", file: file, line: line); return }
            try? await Task.sleep(nanoseconds: 3_000_000)
        }
    }

    // Warm-up runs one silent utterance, once per model, and marks it warm.
    @MainActor
    func testWarmUpLoadsModelOnceAndMarksItWarm() async throws {
        let engine = MockEngine()
        let box = CaptureBox()
        let (controller, appState) = try makeController(engine: engine, makeCapture: box.factory())
        controller.warmUpModel()
        await waitUntil { await engine.endCount == 1 }
        let fed = await engine.fedSamples
        XCTAssertGreaterThan(fed, 0, "warm-up feeds silence so the model actually loads")
        try? await Task.sleep(nanoseconds: 20_000_000)
        controller.warmUpModel()   // already warm → no second warm-up
        try? await Task.sleep(nanoseconds: 30_000_000)
        let begins = await engine.beginCount
        XCTAssertEqual(begins, 1)
        controller.start()
        XCTAssertFalse(appState.isModelWarming, "a warm model doesn't show the warming status")
        controller.cancel()
    }

    // "Warming up" follows the engine's own loading signal, not the session's
    // first guess or the transcriber's status partial: a resident model the
    // app never warmed itself (e.g. warmed in an earlier session of the
    // sidecar) shows no warming; a real reload does.
    @MainActor
    func testWarmingLabelFollowsEngineLoadingSignal() async throws {
        let engine = MockEngine()
        await engine.setReportsLoading(false)
        let box = CaptureBox()
        let (controller, appState) = try makeController(engine: engine, makeCapture: box.factory())
        controller.start()
        XCTAssertTrue(appState.isModelWarming, "cold guess before the engine answers")
        await waitUntil { await engine.beginCount == 1 }
        await waitUntil { !appState.isModelWarming }
        // The live transcriber's notice is status, not a loading signal.
        await engine.emitPartial("[ preparing Model — first pass can take a while ]")
        try? await Task.sleep(nanoseconds: 20_000_000)
        XCTAssertFalse(appState.isModelWarming)
        // A real (re)load reported by the engine shows the label.
        await engine.emitModelLoading(true)
        await waitUntil { appState.isModelWarming }
        await engine.emitModelLoading(false)
        await waitUntil { !appState.isModelWarming }
        controller.cancel()
    }

    // A press during warm-up waits for it (one utterance at a time) and still
    // delivers its own transcript.
    @MainActor
    func testStartDuringWarmUpBeginsAfterIt() async throws {
        let engine = MockEngine()
        let box = CaptureBox()
        let (controller, appState) = try makeController(engine: engine, makeCapture: box.factory())
        controller.warmUpModel()
        controller.start()
        XCTAssertTrue(appState.isModelWarming)
        await waitUntil { await engine.beginCount == 2 }
        controller.stop()
        await waitUntil { appState.phase == .idle }
        XCTAssertEqual(appState.lastTranscript, "Hello.")
        let ends = await engine.endCount
        XCTAssertEqual(ends, 2)
        XCTAssertFalse(appState.isModelWarming)
    }

    // The language setting is resolved against the model in use before it
    // reaches the engine: auto only for a model that can detect.
    @MainActor
    func testAutoLanguageReachesEngineForCohere() async throws {
        let engine = MockEngine()
        let box = CaptureBox()
        let (controller, appState) = try makeController(
            engine: engine, makeCapture: box.factory(),
            modelID: "cohere-transcribe-2.0-nano", localeIdentifier: "auto")
        controller.warmUpModel()
        await waitUntil { await engine.endCount == 1 }
        let warmLocale = await engine.lastLocale
        XCTAssertEqual(warmLocale?.isAutoDetect, true)

        controller.start()
        await waitUntil { await engine.beginCount == 2 }
        let startLocale = await engine.lastLocale
        XCTAssertEqual(startLocale?.isAutoDetect, true)
        controller.stop()
        await waitUntil { appState.phase == .idle }
    }

    @MainActor
    func testSpecificLanguageReachesEngineForCohere() async throws {
        let engine = MockEngine()
        let (controller, _) = try makeController(
            engine: engine, makeCapture: { MockCapture() },
            modelID: "cohere-transcribe-2.0", localeIdentifier: "ko-KR")
        controller.warmUpModel()
        await waitUntil { await engine.endCount == 1 }
        let locale = await engine.lastLocale
        XCTAssertEqual(locale?.identifier, "ko-KR")
    }

    @MainActor
    func testAutoLanguageFallsBackForModelWithoutDetection() async throws {
        let engine = MockEngine()
        let (controller, _) = try makeController(
            engine: engine, makeCapture: { MockCapture() },
            modelID: "nemotron-speech-streaming-en-0.6b", localeIdentifier: "auto")
        controller.warmUpModel()
        await waitUntil { await engine.endCount == 1 }
        let locale = await engine.lastLocale
        XCTAssertEqual(locale?.identifier, "en-US", "an English-only model gets English, not auto")
    }

    // T1.6 — model gating (no mic needed; returns before capture).
    @MainActor
    func testStartRequiresInstalledModel() throws {
        let engine = MockEngine()
        let (controller, appState) = try makeController(
            engine: engine, makeCapture: { MockCapture() }, installed: false)
        XCTAssertFalse(controller.canStart)
        controller.start()
        XCTAssertFalse(controller.isRunning)
        XCTAssertNotNil(appState.lastError)
    }

    // T1.1 — re-press while active does NOT start a second session.
    @MainActor
    func testSecondStartWhileActiveIsIgnored() async throws {
        let engine = MockEngine()
        let box = CaptureBox()
        let (controller, _) = try makeController(engine: engine, makeCapture: box.factory())
        controller.start()
        XCTAssertTrue(controller.isRunning)
        await waitUntil { await engine.beginCount == 1 }
        controller.start()   // guarded by `active != nil`
        // Give any erroneous second begin a chance, then assert still one.
        try? await Task.sleep(nanoseconds: 30_000_000)
        let begins = await engine.beginCount
        XCTAssertEqual(begins, 1)
        XCTAssertEqual(box.all.count, 1, "no second capture should be created")
    }

    // T1.2 — every buffered sample is forwarded before end() (no tail drop).
    @MainActor
    func testTailAudioIsNotDropped() async throws {
        let engine = MockEngine()
        let box = CaptureBox()
        let (controller, appState) = try makeController(engine: engine, makeCapture: box.factory())
        controller.start()
        // Wait until the mic has "opened" (matches reality: no audio before start).
        await waitUntil { box.all.first?.didStart == true }
        let capture = box.all[0]
        capture.yield(frames: 100)
        capture.yield(frames: 100)
        capture.yield(frames: 100)
        controller.stop()   // finishes the stream; the 3 buffered buffers still drain
        await waitUntil { appState.phase == .idle }
        let batches = await engine.fedBatches
        let ends = await engine.endCount
        XCTAssertEqual(batches, 3, "all buffered audio must reach feed() before end()")
        XCTAssertEqual(ends, 1)
    }

    // T1.3 — final transcript is trimmed + delivered; empty preserves prior.
    @MainActor
    func testFinalTranscriptDeliveredAndTrimmed() async throws {
        let engine = MockEngine()
        await engine.setFinal("  Hello, world.  ")
        let box = CaptureBox()
        let (controller, appState) = try makeController(engine: engine, makeCapture: box.factory())
        var delivered: String?
        controller.onFinalTranscript = { delivered = $0 }
        controller.start()
        controller.stop()
        await waitUntil { appState.phase == .idle }
        // The bare, trimmed transcript is delivered and stored: any separating
        // space is decided later, at insertion time, by the app layer.
        XCTAssertEqual(delivered, "Hello, world.")
        XCTAssertEqual(appState.lastTranscript, "Hello, world.")
    }

    @MainActor
    func testEmptyTranscriptPreservesPrevious() async throws {
        let engine = MockEngine()
        await engine.setFinal("   ")   // whitespace only
        let box = CaptureBox()
        let (controller, appState) = try makeController(engine: engine, makeCapture: box.factory())
        var deliveredCount = 0
        controller.onFinalTranscript = { _ in deliveredCount += 1 }
        controller.start()
        controller.stop()
        await waitUntil { appState.phase == .idle }
        XCTAssertEqual(deliveredCount, 0, "no-speech tap must not deliver")
        XCTAssertEqual(appState.lastTranscript, "")
    }

    // T1.1b — re-press during the finalize window is ignored (no overlap on the
    // resident engine).
    @MainActor
    func testStartDuringFinalizeIsIgnored() async throws {
        let engine = MockEngine()
        let box = CaptureBox()
        let (controller, appState) = try makeController(engine: engine, makeCapture: box.factory())
        controller.start()
        await waitUntil { await engine.beginCount == 1 }
        controller.stop()                 // sets finalizing = true synchronously
        controller.start()                // must be ignored while finalizing
        let begins = await engine.beginCount
        XCTAssertEqual(begins, 1)
        await waitUntil { appState.phase == .idle }
    }

    // T1.4 — cancel uses cancel() (not end()) and re-allows start.
    @MainActor
    func testCancelDoesNotFinalize() async throws {
        let engine = MockEngine()
        let box = CaptureBox()
        let (controller, _) = try makeController(engine: engine, makeCapture: box.factory())
        controller.start()
        await waitUntil { await engine.beginCount == 1 }
        controller.cancel()
        await waitUntil { await engine.cancelCount == 1 }
        let ends = await engine.endCount
        XCTAssertEqual(ends, 0, "cancel must not finalize")
        XCTAssertFalse(controller.isRunning)
    }

    // T1.5 — mono downmix + peak (pure, no controller lifecycle).
    func testMonoSamplesDownmixAndPeak() {
        let fmt = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: 4)!
        buf.frameLength = 4
        let l = buf.floatChannelData![0], r = buf.floatChannelData![1]
        // frame 0: (0.2, 0.4)->0.3 ; frame 1: (-0.6,-0.6)->-0.6 ; 2: (1,1)->1 ; 3: (0,0)->0
        l[0] = 0.2; r[0] = 0.4
        l[1] = -0.6; r[1] = -0.6
        l[2] = 1.0; r[2] = 1.0
        l[3] = 0.0; r[3] = 0.0
        let (samples, peak) = DictationController.monoSamples(buf)
        XCTAssertEqual(samples.count, 4)
        XCTAssertEqual(samples[0], 0.3, accuracy: 1e-6)
        XCTAssertEqual(samples[1], -0.6, accuracy: 1e-6)
        XCTAssertEqual(peak, 1.0, accuracy: 1e-6)   // max |avg|, clamped to 1
    }

    func testMonoSamplesEmptyBuffer() {
        let fmt = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
        let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: 1)!
        buf.frameLength = 0
        let (samples, peak) = DictationController.monoSamples(buf)
        XCTAssertTrue(samples.isEmpty)
        XCTAssertEqual(peak, 0)
    }
}

extension MockEngine {
    func setFinal(_ t: String) { finalText = t }
    func setBeginDelay(_ n: UInt64) { beginDelayNanos = n }
    func setThrowOnEnd(_ e: Error?) { throwOnEnd = e }
}

// MARK: - Dead / silent microphone

final class MicFailureTests: XCTestCase {

    @MainActor
    private func makeController(engine: MockEngine, box: CaptureBox) throws
        -> (DictationController, AppState) {
        let tmp = scratchDirectory("mic")
        let settings = AppSettings(storeURL: tmp.appending(path: "settings.json"))
        settings.modelsDirectory = tmp.appending(path: "models")
        let store = ModelStore(settings: settings)
        let spec = ModelCatalog.all[0]
        let asset = store.installURL(for: spec)
        try FileManager.default.createDirectory(at: asset, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: asset.appending(path: "marker"))
        settings.selectedModelID = spec.id
        store.refresh()
        let appState = AppState()
        let controller = DictationController(
            appState: appState, settings: settings, store: store,
            engine: engine, makeCapture: box.factory())
        controller.formatterModelPath = { nil }
        return (controller, appState)
    }

    @MainActor
    private func waitUntil(_ condition: @escaping () async -> Bool, timeout: TimeInterval = 5,
                           file: StaticString = #filePath, line: UInt = #line) async {
        let deadline = Date().addingTimeInterval(timeout)
        while await !condition() {
            if Date() > deadline { XCTFail("timed out waiting for condition", file: file, line: line); return }
            try? await Task.sleep(nanoseconds: 3_000_000)
        }
    }

    // The mic opens before the engine acknowledges `begin`: speech during a
    // slow begin is metered live and still reaches the engine.
    @MainActor
    func testAudioDuringSlowBeginIsMeteredAndKept() async throws {
        let engine = MockEngine()
        await engine.setBeginDelay(300_000_000)
        let box = CaptureBox()
        let (controller, appState) = try makeController(engine: engine, box: box)
        controller.start()
        await waitUntil { box.all.first?.didStart == true }
        box.all[0].yield(frames: 100)
        box.all[0].yield(frames: 100)
        await waitUntil { appState.level > 0 }
        let fedEarly = await engine.fedBatches
        XCTAssertEqual(fedEarly, 0, "nothing is fed before the engine is ready")
        controller.stop()
        await waitUntil { appState.phase == .idle }
        let fed = await engine.fedSamples
        XCTAssertEqual(fed, 200)
        XCTAssertEqual(appState.lastTranscript, "Hello.")
        XCTAssertNil(appState.notice)
    }

    @MainActor
    func testSilentMicIsReported() async throws {
        let engine = MockEngine()
        await engine.setFinal("")
        let box = CaptureBox()
        let (controller, appState) = try makeController(engine: engine, box: box)
        controller.silentMicMinSeconds = 0
        controller.start()
        await waitUntil { box.all.first?.didStart == true }
        box.all[0].yield(frames: 100, value: 0)
        controller.stop()
        await waitUntil { appState.phase == .idle }
        XCTAssertEqual(appState.notice, "Mic is silent")
        XCTAssertNotNil(appState.lastError)
    }

    @MainActor
    func testNoBuffersIsReported() async throws {
        let engine = MockEngine()
        await engine.setFinal("")
        let box = CaptureBox()
        let (controller, appState) = try makeController(engine: engine, box: box)
        controller.silentMicMinSeconds = 0
        controller.start()
        await waitUntil { box.all.first?.didStart == true }
        controller.stop()
        await waitUntil { appState.phase == .idle }
        XCTAssertEqual(appState.notice, "No mic audio")
    }

    // A quick no-speech tap is normal — no error.
    @MainActor
    func testShortSilentTapIsNotReported() async throws {
        let engine = MockEngine()
        await engine.setFinal("")
        let box = CaptureBox()
        let (controller, appState) = try makeController(engine: engine, box: box)
        controller.start()
        controller.stop()
        await waitUntil { appState.phase == .idle }
        XCTAssertNil(appState.notice)
        XCTAssertNil(appState.lastError)
    }

    @MainActor
    func testEngineFailureIsReported() async throws {
        let engine = MockEngine()
        await engine.setThrowOnEnd(MockEngine.Boom())
        let box = CaptureBox()
        let (controller, appState) = try makeController(engine: engine, box: box)
        controller.start()
        await waitUntil { box.all.first?.didStart == true }
        box.all[0].yield(frames: 100)
        controller.stop()
        await waitUntil { appState.phase == .idle }
        XCTAssertEqual(appState.notice, "Engine failed")
        XCTAssertNotNil(appState.lastError)
    }

    func testDiagnoseIgnoresRealAudio() {
        XCTAssertNil(DictationController.diagnose(
            heldSeconds: 5, minSeconds: 1, buffers: 40, peak: 0.002, endError: nil))
    }
}

// MARK: - Reload around a cache clear

extension DictationControllerTests {
    // Clearing the model cache: unload first, then the work, then the
    // selected model is warmed again, with "Warming up" shown throughout.
    @MainActor
    func testReloadModelUnloadsRunsWorkThenRewarms() async throws {
        let engine = MockEngine()
        let box = CaptureBox()
        let (controller, appState) = try makeController(engine: engine, makeCapture: box.factory())
        controller.warmUpModel()
        await waitUntil { await engine.endCount == 1 }
        try? await Task.sleep(nanoseconds: 20_000_000)

        await engine.setBeginDelay(50_000_000)
        let reload = Task { @MainActor in
            try await controller.reloadModel { [engine] in
                // Runs off the main thread, between unload and re-warm.
                let done = DispatchSemaphore(value: 0)
                Task { await engine.note("work"); done.signal() }
                done.wait()
            }
        }
        await waitUntil { await engine.events.contains("work") }
        XCTAssertTrue(appState.isModelWarming, "warming shows while the model is prepared again")
        XCTAssertTrue(controller.isReloadingModel)
        let done = try await reload.value
        XCTAssertTrue(done)
        let events = await engine.events
        XCTAssertEqual(events, ["begin", "unload", "work", "begin"])
        XCTAssertFalse(appState.isModelWarming)
        XCTAssertFalse(controller.isReloadingModel)

        // The re-warm marked the model warm again: no further warm-up.
        controller.warmUpModel()
        try? await Task.sleep(nanoseconds: 30_000_000)
        let begins = await engine.beginCount
        XCTAssertEqual(begins, 2)
    }

    // The work's error is reported, but the model is still warmed again.
    @MainActor
    func testReloadModelRethrowsWorkErrorAfterRewarming() async throws {
        let engine = MockEngine()
        let box = CaptureBox()
        let (controller, appState) = try makeController(engine: engine, makeCapture: box.factory())
        do {
            try await controller.reloadModel { throw MockEngine.Boom() }
            XCTFail("expected the work's error")
        } catch is MockEngine.Boom {}
        let events = await engine.events
        XCTAssertEqual(events, ["unload", "begin"])
        XCTAssertFalse(appState.isModelWarming)
    }

    // Never while dictating: the session holds the model.
    @MainActor
    func testReloadModelRefusedWhileDictating() async throws {
        let engine = MockEngine()
        let box = CaptureBox()
        let (controller, _) = try makeController(engine: engine, makeCapture: box.factory())
        controller.start()
        let ran = try await controller.reloadModel { XCTFail("work must not run mid-dictation") }
        XCTAssertFalse(ran)
        let unloads = await engine.unloadCount
        XCTAssertEqual(unloads, 0)
        controller.cancel()
    }

    // No model installed: the work still runs, nothing is warmed.
    @MainActor
    func testReloadModelWithoutModelOnlyRunsWork() async throws {
        let engine = MockEngine()
        let box = CaptureBox()
        let (controller, appState) = try makeController(
            engine: engine, makeCapture: box.factory(), installed: false)
        let flag = LockedFlag()
        let ran = try await controller.reloadModel { flag.set() }
        XCTAssertTrue(ran)
        XCTAssertTrue(flag.value)
        let begins = await engine.beginCount
        XCTAssertEqual(begins, 0)
        XCTAssertFalse(appState.isModelWarming)
    }
}

final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false
    var value: Bool { lock.lock(); defer { lock.unlock() }; return flag }
    func set() { lock.lock(); flag = true; lock.unlock() }
}
