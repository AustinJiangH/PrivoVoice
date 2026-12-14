// Headless smoke coverage for the reusable core — no model asset, no GUI.
// Exercises catalog integrity, settings round-trip, key-combo encoding, and the
// model store's path logic.

import XCTest
import Foundation
import VoixfulEngine
@testable import PrivoVoiceKit

final class CatalogTests: XCTestCase {
    func testCatalogIsNonEmptyAndIDsAreUnique() {
        let all = ModelCatalog.all
        XCTAssertFalse(all.isEmpty)
        XCTAssertEqual(Set(all.map(\.id)).count, all.count, "model ids must be unique")
    }

    func testAssetNamesAreUniqueAimodelDirectories() {
        for spec in ModelCatalog.all {
            XCTAssertTrue(spec.assetName.hasSuffix(".aimodel"), "\(spec.id) asset must be an .aimodel")
        }
        let names = ModelCatalog.all.map(\.assetName)
        XCTAssertEqual(Set(names).count, names.count, "asset names must be unique")
    }

    func testEverySpecHasAtLeastOneLanguage() {
        for spec in ModelCatalog.all {
            XCTAssertFalse(spec.languages.isEmpty, "\(spec.id) has no languages")
        }
    }

    func testLookupBySpecID() {
        let first = ModelCatalog.all[0]
        XCTAssertEqual(ModelCatalog.spec(id: first.id)?.id, first.id)
        XCTAssertNil(ModelCatalog.spec(id: "does-not-exist"))
    }

    func testAccuracyRatingIsMonotonicWithWER() {
        // A model with a better (lower) leaderboard WER must not carry a lower
        // accuracy pip than a worse one — the pips are defined as bucketed WER.
        let rated = ModelCatalog.all.compactMap { spec -> (wer: Double, rating: Rating)? in
            spec.werLeaderboard.map { (wer: $0, rating: spec.accuracy) }
        }
        for a in rated {
            for b in rated where b.wer < a.wer {
                XCTAssertGreaterThanOrEqual(
                    b.rating, a.rating,
                    "model with WER \(b.wer) should rate ≥ one with WER \(a.wer)")
            }
        }
    }

    func testOnlyNemotronStreams() {
        for spec in ModelCatalog.all {
            XCTAssertEqual(spec.streaming, spec.backend == .nemotron,
                           "\(spec.id): only the Nemotron backend streams natively")
        }
    }

    func testMaxAudioSecondsMatchesStreaming() {
        // Streaming models are unbounded (nil); every non-streaming model must
        // declare a positive single-pass limit so the HUD lens has a target.
        for spec in ModelCatalog.all {
            if spec.streaming {
                XCTAssertNil(spec.maxAudioSeconds, "\(spec.id): streaming ⇒ unbounded (nil)")
            } else {
                XCTAssertNotNil(spec.maxAudioSeconds, "\(spec.id): needs a single-pass limit")
                XCTAssertGreaterThan(spec.maxAudioSeconds ?? 0, 0, "\(spec.id): limit must be positive")
            }
        }
    }

    func testAllLanguagesAreSortedAndDeduped() {
        let langs = ModelCatalog.allLanguages
        XCTAssertEqual(Set(langs).count, langs.count)
        XCTAssertEqual(langs, langs.sorted { $0.displayName < $1.displayName })
    }
}

final class KeyComboTests: XCTestCase {
    func testDefaultComboIsFnHold() {
        // Default is hold-`fn` (modifier-only) — types nothing, and is a valid
        // global shortcut.
        XCTAssertTrue(KeyCombo.defaultCombo.isModifierOnly)
        XCTAssertTrue(KeyCombo.defaultCombo.modifiers.contains(.function))
        XCTAssertFalse(KeyCombo.defaultCombo.isEmpty)
        XCTAssertTrue(KeyCombo.defaultCombo.isValidGlobalShortcut)
    }

    func testEmptyCombo() {
        XCTAssertTrue(KeyCombo(keyCode: nil, modifiers: []).isEmpty)
    }

    func testValidGlobalShortcutRule() {
        // Valid: key+modifier, function key, fn alone, fn+key, multi-modifier.
        XCTAssertTrue(KeyCombo(keyCode: 49, keyLabel: "Space", modifiers: [.option]).isValidGlobalShortcut)
        XCTAssertTrue(KeyCombo(keyCode: 96, keyLabel: "F5", modifiers: []).isValidGlobalShortcut)
        XCTAssertTrue(KeyCombo(keyCode: nil, modifiers: [.function]).isValidGlobalShortcut)
        XCTAssertTrue(KeyCombo(keyCode: 49, keyLabel: "Space", modifiers: [.function]).isValidGlobalShortcut)
        XCTAssertTrue(KeyCombo(keyCode: nil, modifiers: [.control, .option]).isValidGlobalShortcut)
        // Invalid: bare printable key (tap would swallow it everywhere), and a
        // lone common modifier (fires on every press while typing).
        XCTAssertFalse(KeyCombo(keyCode: 49, keyLabel: "Space", modifiers: []).isValidGlobalShortcut)
        XCTAssertFalse(KeyCombo(keyCode: nil, modifiers: [.shift]).isValidGlobalShortcut)
        XCTAssertFalse(KeyCombo(keyCode: nil, modifiers: []).isValidGlobalShortcut)
    }

    func testCodableRoundTrip() throws {
        let combo = KeyCombo(keyCode: 96, keyLabel: "F5", modifiers: [.command, .option])
        let data = try JSONEncoder().encode(combo)
        let back = try JSONDecoder().decode(KeyCombo.self, from: data)
        XCTAssertEqual(combo, back)
        XCTAssertTrue(back.displayString.contains("F5"))
    }

    func testModifierDisplayOrder() {
        let mods: KeyModifiers = [.command, .control, .shift, .option]
        // ⌃⌥⇧⌘ canonical order
        XCTAssertEqual(mods.displayString, "⌃⌥⇧⌘")
    }
}

final class SettingsTests: XCTestCase {
    private func tempStore() -> URL {
        scratchFile("settings.json", prefix: "settings")
    }

    /// A settings file written by 0.6.0 or earlier names the old default folder;
    /// it follows the default to `~/.cache/voixful/models`. A folder the user
    /// chose is kept.
    @MainActor
    func testOldDefaultModelsFolderFollowsNewDefault() {
        let store = tempStore()
        let a = AppSettings(storeURL: store)
        a.modelsDirectory = AppSettings.legacyDefaultModelsDirectory
        a.saveNow()
        XCTAssertEqual(AppSettings(storeURL: store).modelsDirectory, AppSettings.defaultModelsDirectory)

        let chosen = scratchDirectory("chosen")
        a.modelsDirectory = chosen
        a.saveNow()
        XCTAssertEqual(AppSettings(storeURL: store).modelsDirectory, chosen)

        a.modelsDirectory = AppSettings.defaultModelsDirectory
        a.saveNow()
        XCTAssertEqual(AppSettings(storeURL: store).modelsDirectory, AppSettings.defaultModelsDirectory)
    }

    /// A settings.json from a version that still had the "Add a space before
    /// each dictation" toggle loads without error and keeps every other value.
    @MainActor
    func testLegacyAutoSpacingKeyIsIgnored() throws {
        let store = tempStore()
        try FileManager.default.createDirectory(
            at: store.deletingLastPathComponent(), withIntermediateDirectories: true)
        let legacy = """
            {
              "autoCopy" : false,
              "autoSpacing" : false,
              "hasCompletedOnboarding" : true,
              "localeIdentifier" : "fr-FR",
              "selectedModelID" : "granite-speech-4.1-2b-nar",
              "showLiveTranscription" : false,
              "telemetryEnabled" : true,
              "transcriptPosition" : "bottom"
            }
            """
        try Data(legacy.utf8).write(to: store)

        let s = AppSettings(storeURL: store)
        XCTAssertFalse(s.autoCopy)
        XCTAssertTrue(s.hasCompletedOnboarding)
        XCTAssertEqual(s.localeIdentifier, "fr-FR")
        XCTAssertEqual(s.selectedModelID, "granite-speech-4.1-2b-nar")
        XCTAssertFalse(s.showLiveTranscription)
        XCTAssertTrue(s.telemetryEnabled)
        XCTAssertEqual(s.transcriptPosition, .bottom)

        // Saving again drops the obsolete key and keeps the rest.
        s.saveNow()
        let rewritten = try String(contentsOf: store, encoding: .utf8)
        XCTAssertFalse(rewritten.contains("autoSpacing"))
        XCTAssertEqual(AppSettings(storeURL: store).localeIdentifier, "fr-FR")
    }

    @MainActor
    func testDefaultsWhenNoFile() {
        let s = AppSettings(storeURL: tempStore())
        XCTAssertTrue(s.autoCopy)
        XCTAssertNil(s.selectedModelID)
        XCTAssertEqual(s.localeIdentifier, "en-US")
        XCTAssertTrue(s.modelsDirectory.path.hasSuffix(".cache/voixful/models"))
        XCTAssertTrue(s.showLiveTranscription, "live transcription defaults on")
    }

    @MainActor
    func testShowLiveTranscriptionRoundTrips() {
        let url = tempStore()
        let a = AppSettings(storeURL: url)
        a.showLiveTranscription = false
        a.saveNow()
        XCTAssertFalse(AppSettings(storeURL: url).showLiveTranscription)
    }

    @MainActor
    func testPersistenceRoundTrip() {
        let url = tempStore()
        let a = AppSettings(storeURL: url)
        a.selectedModelID = "granite-speech-4.1-2b-nar"
        a.autoCopy = false
        a.saveNow()

        let b = AppSettings(storeURL: url)
        XCTAssertEqual(b.selectedModelID, "granite-speech-4.1-2b-nar")
        XCTAssertFalse(b.autoCopy)
    }
}

final class ModelStoreTests: XCTestCase {
    @MainActor
    func testInstallURLUsesModelsDirectory() {
        let s = AppSettings(storeURL: scratchFile("settings.json", prefix: "settings"))
        let dir = scratchDirectory("models")
        s.modelsDirectory = dir
        let store = ModelStore(settings: s)
        let spec = ModelCatalog.all[0]
        XCTAssertEqual(store.installURL(for: spec), dir.appending(path: spec.assetName, directoryHint: .isDirectory))
        XCTAssertFalse(store.isInstalled(spec))
    }

    @MainActor
    func testDetectsInstalledDirectory() throws {
        let dir = scratchDirectory("models")
        let s = AppSettings(storeURL: scratchFile("settings.json", prefix: "settings"))
        s.modelsDirectory = dir
        let store = ModelStore(settings: s)
        let spec = ModelCatalog.all[0]

        // Fabricate a non-empty .aimodel directory.
        let asset = dir.appending(path: spec.assetName, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: asset, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: asset.appending(path: "marker"))
        store.refresh()
        XCTAssertTrue(store.isInstalled(spec))
        XCTAssertNotNil(store.formattedSize(for: spec))

        try store.delete(spec)
        XCTAssertFalse(store.isInstalled(spec))
    }

    /// Every catalog row that ships a new build names the 0.5 asset it
    /// replaces, so an existing install is recognized as outdated.
    func testPalette4BuildsAreListedAsLegacy() throws {
        for spec in ModelCatalog.all where spec.backend != .cohere2 {
            XCTAssertTrue(spec.assetName.hasSuffix("-v2.aimodel"), spec.id)
            XCTAssertEqual(spec.legacyAssetNames, ["\(spec.id)-palette4.aimodel"], spec.id)
        }
        let nemotron = try XCTUnwrap(ModelCatalog.spec(id: "nemotron-speech-streaming-en-0.6b"))
        XCTAssertEqual(nemotron.assetName, "nemotron-speech-streaming-en-0.6b-v2.aimodel")
        XCTAssertEqual(nemotron.approxSizeMB, 858)
    }

    /// A palette4 build left by 0.5 is not "installed" (the engine can't load
    /// it) but is reported as needing an update; installing the new build or
    /// deleting the model removes it.
    @MainActor
    func testLegacyBuildIsOutdatedNotInstalled() throws {
        let fm = FileManager.default
        let dir = scratchDirectory("models")
        let s = AppSettings(storeURL: scratchFile("settings.json", prefix: "settings"))
        s.modelsDirectory = dir
        let store = ModelStore(settings: s)
        let spec = try XCTUnwrap(ModelCatalog.spec(id: "canary-qwen-2.5b"))

        let legacy = dir.appending(path: "canary-qwen-2.5b-palette4.aimodel", directoryHint: .isDirectory)
        try fm.createDirectory(at: legacy, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: legacy.appending(path: "main.mlirb"))
        store.refresh()
        XCTAssertFalse(store.isInstalled(spec))
        XCTAssertTrue(store.needsUpdate(spec))
        XCTAssertNil(store.formattedSize(for: spec))

        // The new build arrives: installed, no longer outdated, old one removed.
        let asset = store.installURL(for: spec)
        try fm.createDirectory(at: asset, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: asset.appending(path: "main.mlirb"))
        store.refresh()
        XCTAssertTrue(store.isInstalled(spec))
        XCTAssertFalse(store.needsUpdate(spec))
        store.removeLegacyAssets(for: spec)
        XCTAssertFalse(fm.fileExists(atPath: legacy.path))
        XCTAssertTrue(store.isInstalled(spec))

        // Deleting an outdated model removes the legacy build too.
        try fm.removeItem(at: asset)
        try fm.createDirectory(at: legacy, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: legacy.appending(path: "main.mlirb"))
        store.refresh()
        XCTAssertTrue(store.needsUpdate(spec))
        try store.delete(spec)
        XCTAssertFalse(fm.fileExists(atPath: legacy.path))
        XCTAssertFalse(store.needsUpdate(spec))
    }
}
