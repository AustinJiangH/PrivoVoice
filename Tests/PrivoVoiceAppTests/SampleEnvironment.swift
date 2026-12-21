// A side-effect-free `AppEnvironment` with sample data for offscreen snapshots.
//
// Everything lives under a fresh scratch folder (removed when the calling test ends): settings, usage totals,
// dictation log, the models folder (with two fake "installed" models) and the
// formatter folder. No sidecar is spawned, no model is warmed, nothing is
// downloaded, and the app's real settings/models folders are never touched.

import Foundation
import XCTest
@testable import PrivoVoiceApp
import PrivoVoiceKit
import VoixfulEngine

/// Engine stand-in: never loads a model.
struct StubDictationEngine: DictationEngine {
    func begin(modelURL: URL, backend: ModelBackend, locale: Locale, format: AudioStreamFormat,
               onPartial: @escaping @Sendable (String) -> Void) async throws {}
    func feed(_ samples: [Float]) async {}
    func end() async throws -> String { "" }
    func cancel() async {}
}

/// Telemetry stand-in: never sends.
struct SilentReporter: TelemetryReporting {
    func send(_ event: TelemetryEvent) {}
}

@MainActor
enum SampleEnvironment {
    /// The model shown as "in use", and the models that look installed.
    static let selectedModelID = "cohere-transcribe-2.0"
    static let installedModelIDs = ["cohere-transcribe-2.0", "parakeet-tdt-0.6b-v2"]
    /// The fake Core AI cache's bundle id and "running" macOS build.
    static let sampleBundleID = "com.privovoice.app"
    static let sampleOSBuild = "26C62"

    /// - Parameters:
    ///   - testCase: the calling test; the sample folder is removed when it ends.
    ///   - withUsage: seed ~2 weeks of dictations (else an empty Dashboard).
    ///   - onboarding: leave onboarding incomplete so `RootView` shows it.
    ///   - selectedModel: the model in use (must be one of `installedModelIDs`).
    static func make(
        for testCase: XCTestCase,
        selection: SidebarItem,
        withUsage: Bool = true,
        onboarding: Bool = false,
        selectedModel: String = selectedModelID
    ) throws -> AppEnvironment {
        let root = testCase.scratchDirectory("snapshots")
        let models = root.appending(path: "Models", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: models, withIntermediateDirectories: true)

        let settings = AppSettings(storeURL: root.appending(path: "settings.json"))
        settings.modelsDirectory = models
        settings.selectedModelID = selectedModel
        settings.hasCompletedOnboarding = !onboarding
        settings.localeIdentifier = "en-US"

        // Fake installs: the store only checks that `<models>/<assetName>` exists.
        for id in installedModelIDs {
            guard let spec = ModelCatalog.spec(id: id) else { continue }
            let dir = models.appending(path: spec.assetName, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data(count: 4096).write(to: dir.appending(path: "weights.bin"))
        }

        let store = ModelStore(settings: settings)
        let downloader = ModelDownloader(store: store, settings: settings)
        let appState = AppState.preview(phase: .idle, level: 0)
        appState.setHotkeyActive(true)
        appState.setPasteAuthorized(false)

        let stats = UsageStats(storeURL: root.appending(path: "usage.json"))
        let log = DictationLog(storeURL: root.appending(path: "dictations.json"))
        if withUsage { seedUsage(stats: stats, log: log) }
        let telemetry = Telemetry(settings: settings, stats: stats, log: log, reporter: SilentReporter())

        let formatter = FormatterStore(rootDirectory: root.appending(path: "Formatters", directoryHint: .isDirectory))
        let dictation = DictationController(
            appState: appState, settings: settings, store: store,
            engine: StubDictationEngine(), telemetry: telemetry)

        // A fake Core AI cache: this macOS build plus one older build.
        let cacheRoot = root.appending(path: "coreai-cache", directoryHint: .isDirectory)
        for (build, entries) in [(sampleOSBuild, 4), ("26B5040b", 2)] {
            for entry in 0..<entries {
                let dir = cacheRoot.appending(path: "\(build)/\(sampleBundleID)/entry\(entry)/variant",
                                              directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try Data(count: 8192 * (entry + 1)).write(to: dir.appending(path: "model.bin"))
            }
        }
        // App data for the Storage page in its own folder, so the sample
        // models and cache aren't counted twice.
        let support = root.appending(path: "Support", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        try Data(count: 48_000).write(to: support.appending(path: "dictations.json"))
        try Data(count: 2_000).write(to: support.appending(path: "settings.json"))
        let storageLocations = StorageLocations(
            modelsDirectory: models,
            formatterRoot: root.appending(path: "Formatters", directoryHint: .isDirectory),
            coreAICacheRoot: cacheRoot,
            bundleIdentifier: sampleBundleID,
            currentOSBuild: sampleOSBuild,
            supportDirectory: support)

        return AppEnvironment(
            settings: settings, store: store, downloader: downloader, appState: appState,
            dictation: dictation, telemetry: telemetry, formatter: formatter,
            storageLocations: storageLocations, selection: selection)
    }

    /// Deterministic sample history: a few dictations a day for two weeks,
    /// spread over working hours, across two models.
    private static func seedUsage(stats: UsageStats, log: DictationLog) {
        var rng = SplitMix(seed: 42)
        let now = Date()
        for day in 0..<14 {
            let count = 2 + Int(rng.next() % 6)
            for _ in 0..<count {
                let hour = 8 + Int(rng.next() % 11)
                let seconds = 8 + Double(rng.next() % 70)
                let words = Int(seconds * 2.4)
                let date = Calendar.current.date(
                    byAdding: .day, value: -day,
                    to: Calendar.current.date(bySettingHour: hour, minute: 15, second: 0, of: now) ?? now) ?? now
                let model = rng.next() % 3 == 0 ? "parakeet-tdt-0.6b-v2" : selectedModelID
                stats.record(seconds: seconds, words: words)
                log.record(seconds: seconds, words: words, modelID: model, date: date)
            }
        }
    }
}

/// Tiny deterministic PRNG so sample data is identical on every run.
struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
