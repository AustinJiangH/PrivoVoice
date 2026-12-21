// The session survives an engine process that dies while loading the model
// (the macOS 27.3 MPSGraph abort): no stuck "Warming up", a bounded number of
// backed-off reloads, then a visible "Model failed to load" that stops the
// respawning until the user tries again. Driven by a fake engine that crashes
// on demand — no helper process, no model.

import XCTest
import Foundation
import VoixfulEngine
@testable import PrivoVoiceKit

/// An engine whose process "crashes" (`DictationEngineError.crashed`) while
/// loading: at `begin`, or at `end` after reporting that the model is loading
/// — exactly what the sidecar does when the model runtime aborts mid-load.
actor CrashingEngine: DictationEngine {
    enum Stage { case begin, end }

    /// Where the next crashes happen.
    var stage: Stage = .end
    /// How many of the coming calls crash (`Int.max` = always).
    var crashesLeft = Int.max
    private(set) var beginCount = 0
    private(set) var endCount = 0
    private(set) var cancelCount = 0

    func configure(stage: Stage, crashes: Int) {
        self.stage = stage
        crashesLeft = crashes
    }

    private func crashNow(at stage: Stage) -> Bool {
        guard self.stage == stage, crashesLeft > 0 else { return false }
        if crashesLeft != .max { crashesLeft -= 1 }
        return true
    }

    func begin(modelURL: URL, backend: ModelBackend, locale: Locale, format: AudioStreamFormat,
               onPartial: @escaping @Sendable (String) -> Void,
               onModelLoading: @escaping @Sendable (Bool) -> Void) async throws {
        beginCount += 1
        onModelLoading(true)   // the model starts loading…
        if crashNow(at: .begin) { throw DictationEngineError.crashed }
    }

    func begin(modelURL: URL, backend: ModelBackend, locale: Locale,
               format: AudioStreamFormat, onPartial: @escaping @Sendable (String) -> Void) async throws {
        try await begin(modelURL: modelURL, backend: backend, locale: locale, format: format,
                        onPartial: onPartial, onModelLoading: { _ in })
    }

    func feed(_ samples: [Float]) {}

    func end() async throws -> String {
        endCount += 1
        if crashNow(at: .end) { throw DictationEngineError.crashed }   // …and dies
        return "Hello."
    }

    func cancel() { cancelCount += 1 }
}

@MainActor
final class CrashRecoveryTests: XCTestCase {

    private func makeController(engine: CrashingEngine, box: CaptureBox,
                                retryDelays: [Double] = [0.02, 0.05]) throws
        -> (DictationController, AppState, ModelSpec) {
        let tmp = scratchDirectory("crash")
        let settings = AppSettings(storeURL: tmp.appending(path: "settings.json"))
        settings.modelsDirectory = tmp.appending(path: "models")
        let store = ModelStore(settings: settings)
        let spec = try XCTUnwrap(ModelCatalog.spec(id: "cohere-transcribe-2.0") ?? ModelCatalog.all.first)
        let asset = store.installURL(for: spec)
        try FileManager.default.createDirectory(at: asset, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: asset.appending(path: "marker"))
        settings.selectedModelID = spec.id
        store.refresh()
        let appState = AppState()
        let controller = DictationController(
            appState: appState, settings: settings, store: store,
            engine: engine, makeCapture: box.factory())
        controller.crashRetryDelays = retryDelays
        return (controller, appState, spec)
    }

    private func waitUntil(_ condition: @escaping () async -> Bool, timeout: TimeInterval = 5,
                           file: StaticString = #filePath, line: UInt = #line) async {
        let deadline = Date().addingTimeInterval(timeout)
        while await !condition() {
            if Date() > deadline { XCTFail("timed out waiting for condition", file: file, line: line); return }
            try? await Task.sleep(nanoseconds: 3_000_000)
        }
    }

    /// One push-to-talk press: open the mic, speak a little, release.
    private func dictate(_ controller: DictationController, box: CaptureBox) async {
        let before = box.all.count
        controller.start()
        await waitUntil { box.all.count > before && box.all[before].didStart }
        box.all[before].yield(frames: 480)
        controller.stop()
    }

    // The helper dies while the released utterance waits on the model: the
    // "Warming up" / "Transcribing" state clears, the press fails with a clear
    // notice, and the model is reloaded in the background once.
    func testCrashWhileTranscribingClearsStateAndReloads() async throws {
        let engine = CrashingEngine()
        await engine.configure(stage: .end, crashes: 1)
        let box = CaptureBox()
        let (controller, appState, _) = try makeController(engine: engine, box: box)

        await dictate(controller, box: box)
        XCTAssertEqual(appState.phase, .transcribing)
        await waitUntil { appState.phase == .idle }
        XCTAssertFalse(appState.isModelWarming, "never stuck on Warming up")
        XCTAssertEqual(appState.notice, "Model crashed")
        XCTAssertNotNil(appState.lastError)
        XCTAssertEqual(appState.lastTranscript, "")
        XCTAssertNil(appState.modelLoadFailure)

        // The backed-off reload loads the model fine this time.
        await waitUntil { await engine.beginCount == 2 }
        await waitUntil { !appState.isRecoveringModel }
        XCTAssertNil(appState.modelLoadFailure)

        // …and the next press transcribes normally.
        await dictate(controller, box: box)
        await waitUntil { appState.phase == .idle }
        XCTAssertEqual(appState.lastTranscript, "Hello.")
    }

    // A crash at begin (the sidecar died before acknowledging) also ends the
    // press cleanly, and the hotkey works again right away.
    func testCrashAtBeginFailsThePressGracefully() async throws {
        let engine = CrashingEngine()
        await engine.configure(stage: .begin, crashes: 1)
        let box = CaptureBox()
        let (controller, appState, _) = try makeController(engine: engine, box: box,
                                                           retryDelays: [5, 5])
        await dictate(controller, box: box)
        await waitUntil { appState.phase == .idle }
        XCTAssertFalse(appState.isModelWarming)
        XCTAssertEqual(appState.notice, "Model crashed")
        XCTAssertTrue(appState.isRecoveringModel, "a reload is scheduled")

        // The next press starts a session (and its begin respawns the engine).
        controller.start()
        XCTAssertTrue(controller.isRunning)
        await waitUntil { await engine.beginCount == 2 }
        controller.stop()
        await waitUntil { appState.phase == .idle }
        XCTAssertEqual(appState.lastTranscript, "Hello.")
        XCTAssertFalse(appState.isRecoveringModel, "a good transcription ends the recovery")
    }

    // A model that crashes every time: two backed-off reloads, then the app
    // gives up — "Model failed to load", and nothing respawns the engine.
    func testRepeatedCrashesStopRespawningAndShowFailure() async throws {
        let engine = CrashingEngine()
        await engine.configure(stage: .end, crashes: .max)
        let box = CaptureBox()
        let (controller, appState, spec) = try makeController(engine: engine, box: box)

        controller.warmUpModel()
        await waitUntil { appState.modelLoadFailure != nil }
        XCTAssertEqual(appState.modelLoadFailure?.modelID, spec.id)
        XCTAssertFalse(appState.isRecoveringModel)
        let begins = await engine.beginCount
        XCTAssertEqual(begins, 3, "the first load plus two retries")

        // No more automatic attempts, not even from a later warm-up trigger.
        controller.warmUpModel()
        try await Task.sleep(nanoseconds: 200_000_000)
        let later = await engine.beginCount
        XCTAssertEqual(later, 3)

        // The hotkey still works: a press reports the failure and stays idle.
        controller.start()
        XCTAssertFalse(controller.isRunning)
        XCTAssertEqual(appState.phase, .idle)
        XCTAssertEqual(appState.notice, "Model failed to load")
        XCTAssertEqual(appState.lastError, appState.modelLoadFailure?.message)
        XCTAssertTrue(box.all.isEmpty, "the mic never opened")
        let afterPress = await engine.beginCount
        XCTAssertEqual(afterPress, 3)
    }

    // Crashes during real presses count toward the same limit.
    func testCrashesDuringPressesCountTowardTheLimit() async throws {
        let engine = CrashingEngine()
        await engine.configure(stage: .end, crashes: .max)
        let box = CaptureBox()
        let (controller, appState, _) = try makeController(engine: engine, box: box,
                                                           retryDelays: [5, 5])
        for _ in 0..<3 {
            await dictate(controller, box: box)
            await waitUntil { appState.phase == .idle }
            XCTAssertFalse(appState.isModelWarming)
        }
        XCTAssertNotNil(appState.modelLoadFailure)
        XCTAssertEqual(appState.notice, "Model failed to load")
    }

    // "Try again" clears the failure and reloads the model.
    func testTryAgainClearsFailureAndReloads() async throws {
        let engine = CrashingEngine()
        await engine.configure(stage: .end, crashes: .max)
        let box = CaptureBox()
        let (controller, appState, _) = try makeController(engine: engine, box: box)
        controller.warmUpModel()
        await waitUntil { appState.modelLoadFailure != nil }

        await engine.configure(stage: .end, crashes: 0)   // e.g. a fixed build
        controller.retryModelLoad()
        XCTAssertNil(appState.modelLoadFailure)
        XCTAssertTrue(appState.isRecoveringModel)
        await waitUntil { await engine.beginCount == 4 }
        await waitUntil { !appState.isRecoveringModel }
        XCTAssertNil(appState.modelLoadFailure)

        await dictate(controller, box: box)
        await waitUntil { appState.phase == .idle }
        XCTAssertEqual(appState.lastTranscript, "Hello.")
    }

    // A model that loads fine after a crash resets the streak: a later single
    // crash starts counting from one again instead of tipping into failure.
    func testSuccessResetsTheCrashStreak() async throws {
        let engine = CrashingEngine()
        await engine.configure(stage: .end, crashes: 2)
        let box = CaptureBox()
        let (controller, appState, _) = try makeController(engine: engine, box: box)
        controller.warmUpModel()   // crash, retry → crash, retry → ok
        await waitUntil { await engine.beginCount == 3 }
        await waitUntil { !appState.isRecoveringModel }
        XCTAssertNil(appState.modelLoadFailure)

        await engine.configure(stage: .end, crashes: 1)
        await dictate(controller, box: box)
        await waitUntil { appState.phase == .idle }
        XCTAssertEqual(appState.notice, "Model crashed")
        XCTAssertNil(appState.modelLoadFailure, "one crash after a good load is not a failure")
        await waitUntil { !appState.isRecoveringModel }
    }
}
