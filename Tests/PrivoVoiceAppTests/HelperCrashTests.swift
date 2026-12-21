// The sidecar engine against helpers that die: a tiny shell script stands in
// for PrivoVoiceHelper (no model, no Core AI), killed with SIGKILL so no
// crash report is written. Each test's script lives in its scratch folder.

import XCTest
import Foundation
@testable import PrivoVoiceApp
import PrivoVoiceKit
import VoixfulEngine

final class HelperCrashTests: XCTestCase {

    /// An executable `/bin/sh` script in a fresh scratch folder.
    private func helperScript(_ body: String) throws -> URL {
        let dir = scratchDirectory("helper")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appending(path: "FakeHelper")
        try ("#!/bin/sh\n" + body + "\n").write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }

    private func begin(_ engine: HelperProcessDictationEngine) async throws {
        try await engine.begin(
            modelURL: URL(fileURLWithPath: "/nonexistent.aimodel"), backend: .cohere,
            locale: Locale(identifier: "en-US"),
            format: AudioStreamFormat(sampleRate: 16_000, channels: 1),
            onPartial: { _ in })
    }

    private func assertCrashed(_ work: () async throws -> Void,
                               file: StaticString = #filePath, line: UInt = #line) async {
        do {
            try await work()
            XCTFail("expected a crash", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? DictationEngineError, .crashed, "\(error)", file: file, line: line)
        }
    }

    // The helper dies while the app waits for its answer: `begin` fails with
    // `.crashed` promptly (not after the 20 s hang timeout), and the next
    // request respawns it.
    func testHelperDyingDuringBeginFailsWithCrashed() async throws {
        let engine = HelperProcessDictationEngine(helperURL: try helperScript("sleep 0.2; kill -9 $$"))
        let started = Date()
        await assertCrashed { try await self.begin(engine) }
        XCTAssertLessThan(Date().timeIntervalSince(started), 5)
        // Respawned for the next request, and fails the same way.
        await assertCrashed { try await self.begin(engine) }
    }

    // Something else still holds the helper's stdout (here a child it leaves
    // behind), so the reader never sees EOF: the process exit still fails the
    // pending request instead of leaving the UI waiting.
    func testExitIsNoticedEvenWithoutEOF() async throws {
        let engine = HelperProcessDictationEngine(
            helperURL: try helperScript("sleep 3 & sleep 0.2; kill -9 $$"))
        let started = Date()
        await assertCrashed { try await self.begin(engine) }
        XCTAssertLessThan(Date().timeIntervalSince(started), 2.5,
                          "noticed from the exit, not from EOF after the orphan ends")
    }

    // Writing to a helper that stopped reading (stdin closed) neither blocks
    // nor kills the app — SIGPIPE is off for the pipe and writes run off the
    // actor — and the helper's death still fails the pending request.
    func testWritingToAHelperThatClosedItsInputIsHarmless() async throws {
        let engine = HelperProcessDictationEngine(
            helperURL: try helperScript("exec 0<&-; sleep 0.5; kill -9 $$"))
        let feeder = Task {
            for _ in 0..<40 {
                await engine.feed([Float](repeating: 0, count: 48_000))
                try? await Task.sleep(nanoseconds: 5_000_000)
            }
        }
        await assertCrashed { try await self.begin(engine) }
        await feeder.value
        // No session was open: `end` has nothing to report.
        let text = try await engine.end()
        XCTAssertEqual(text, "")
    }
}
