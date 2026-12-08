// Opt-in smoke test that runs a REAL speech model through the app's dictation
// path — the catalog spec's language resolution → `InProcessDictationEngine`
// (the code the sidecar runs) → `TranscriberFactory` → live transcriber — on
// recorded clips, once in each clip's own language and once in Auto-detect.
// Skipped unless both env vars are set, so plain `swift test` never loads a
// model:
//   PRIVOVOICE_SMOKE_MODEL   path to an installed .aimodel directory
//   PRIVOVOICE_SMOKE_AUDIO   directory of .wav clips named `<lang>_<region>-…`
//                            (e.g. `de_de-1756__row_000453.wav`; the FLEURS
//                            naming the Cohere Transcribe 2 test clips use)
// Optional:
//   PRIVOVOICE_SMOKE_MODEL_ID   catalog id (default: the row whose assetName
//                               matches the model directory's name)
//   PRIVOVOICE_SMOKE_FILTER     only clips whose file name contains this
//   PRIVOVOICE_SMOKE_REALTIME=1 feed audio at real-time pace, like a mic
//                               (default: as fast as the engine takes it)
//   PRIVOVOICE_SMOKE_MODEL=/path/cohere-transcribe-2.0-nano-palette8.aimodel \
//   PRIVOVOICE_SMOKE_AUDIO=/path/tests/audio swift test --filter TranscriberSmoke
// Output quality is judged by a human from the printed transcripts; the
// assertions stay loose (every clip transcribes to something).

import XCTest
import Foundation
import AVFoundation
import VoixfulSpeech
@testable import PrivoVoiceKit

final class TranscriberSmokeTests: XCTestCase {
    private struct Clip { let url: URL; let languageCode: String }

    func testRealModelInEachLanguageAndAutoDetect() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let modelPath = env["PRIVOVOICE_SMOKE_MODEL"], let audioPath = env["PRIVOVOICE_SMOKE_AUDIO"] else {
            throw XCTSkip("Set PRIVOVOICE_SMOKE_MODEL and PRIVOVOICE_SMOKE_AUDIO to run the real-model smoke test.")
        }
        let modelURL = URL(fileURLWithPath: modelPath, isDirectory: true)
        let spec = try XCTUnwrap(
            env["PRIVOVOICE_SMOKE_MODEL_ID"].flatMap(ModelCatalog.spec(id:))
                ?? ModelCatalog.all.first { $0.assetName == modelURL.lastPathComponent },
            "no catalog row for \(modelURL.lastPathComponent); set PRIVOVOICE_SMOKE_MODEL_ID")

        let clips = try FileManager.default
            .contentsOfDirectory(at: URL(fileURLWithPath: audioPath), includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "wav" }
            .filter { url in env["PRIVOVOICE_SMOKE_FILTER"].map { url.lastPathComponent.contains($0) } ?? true }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map { url -> Clip in
                var code = String(url.lastPathComponent.prefix { $0 != "_" && $0 != "-" })
                if code == "cmn" { code = "zh" }   // FLEURS Mandarin
                return Clip(url: url, languageCode: code)
            }
        XCTAssertFalse(clips.isEmpty, "no .wav clips in \(audioPath)")

        let realtime = env["PRIVOVOICE_SMOKE_REALTIME"] == "1"
        let engine = InProcessDictationEngine()
        Self.log("[smoke] model \(spec.id), \(clips.count) clips")
        for clip in clips {
            let (samples, sampleRate) = try Self.readMono(clip.url)
            let specific = DictationLanguage.language(LanguageTag(clip.languageCode)).settingValue
            for setting in [specific, DictationLanguage.autoDetect.settingValue] {
                let locale = spec.transcriberLocale(forSetting: setting)
                let t0 = Date()
                try await engine.begin(
                    modelURL: modelURL, backend: spec.backend, locale: locale,
                    format: AudioStreamFormat(sampleRate: sampleRate, channels: 1),
                    onPartial: { _ in })
                // Feed in 100 ms buffers, as the mic would.
                let step = max(1, Int(sampleRate / 10))
                for start in stride(from: 0, to: samples.count, by: step) {
                    await engine.feed(Array(samples[start..<min(start + step, samples.count)]))
                    if realtime { try await Task.sleep(nanoseconds: 100_000_000) }
                }
                let text = try await engine.end()
                let seconds = Date().timeIntervalSince(t0)
                Self.log("[smoke] \(clip.url.lastPathComponent) locale=\(locale.identifier) "
                      + "(\(String(format: "%.2f", seconds)) s): \(text)")
                XCTAssertFalse(text.isEmpty, "\(clip.url.lastPathComponent) @ \(locale.identifier) was empty")
            }
        }
    }

    /// Unbuffered, one line at a time, so results don't interleave with
    /// XCTest's own output.
    private static func log(_ line: String) {
        FileHandle.standardError.write(Data((line + "\n").utf8))
    }

    /// Decode a clip to mono Float samples at its own sample rate.
    private static func readMono(_ url: URL) throws -> ([Float], Double) {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        try file.read(into: buffer)
        let n = Int(buffer.frameLength), channels = Int(format.channelCount)
        guard let data = buffer.floatChannelData else { throw CocoaError(.fileReadCorruptFile) }
        var mono = [Float](repeating: 0, count: n)
        for i in 0..<n {
            var sum: Float = 0
            for c in 0..<channels { sum += data[c][i] }
            mono[i] = sum / Float(channels)
        }
        return (mono, format.sampleRate)
    }
}
