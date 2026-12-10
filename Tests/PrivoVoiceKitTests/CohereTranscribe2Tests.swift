// Cohere Transcribe 2 (Nano and 2.0): the two catalog rows and the factory's
// cohere2 case. No model asset needed — the factory builds the transcriber
// without loading weights (that happens in `prepare()`).

import XCTest
import Foundation
import VoixfulSpeech
import VoixfulEngine
import VoixfulFullContext
import VoixfulCohereTranscribe2
@testable import PrivoVoiceKit

final class CohereTranscribe2CatalogTests: XCTestCase {
    private let ids = ["cohere-transcribe-2.0-nano", "cohere-transcribe-2.0"]

    func testBothRowsAreInTheCatalog() throws {
        let nano = try XCTUnwrap(ModelCatalog.spec(id: "cohere-transcribe-2.0-nano"))
        XCTAssertEqual(nano.displayName, "Cohere Transcribe 2 Nano")
        XCTAssertEqual(nano.backend, .cohere2)
        XCTAssertEqual(nano.assetName, "cohere-transcribe-2.0-nano-v2.aimodel")
        XCTAssertEqual(nano.approxSizeMB, 610)
        XCTAssertEqual(nano.download, .huggingFace(
            repo: "AustinJiangH/voixful-cohere-transcribe-2.0-nano", revision: "main"))

        let full = try XCTUnwrap(ModelCatalog.spec(id: "cohere-transcribe-2.0"))
        XCTAssertEqual(full.displayName, "Cohere Transcribe 2")
        XCTAssertEqual(full.backend, .cohere2)
        XCTAssertEqual(full.assetName, "cohere-transcribe-2.0-v2.aimodel")
        XCTAssertEqual(full.approxSizeMB, 2438)
        XCTAssertEqual(full.download, .huggingFace(
            repo: "AustinJiangH/voixful-cohere-transcribe-2.0", revision: "main"))
    }

    /// The app lists exactly the engine's 14 prompt languages — no more (a
    /// language the model can't be prompted with would silently fall back to
    /// auto-detect), no fewer.
    func testLanguagesMatchTheEngine() throws {
        for id in ids {
            let spec = try XCTUnwrap(ModelCatalog.spec(id: id))
            XCTAssertEqual(Set(spec.languages.map(\.code)), Set(Cohere2Engine.languages), id)
            XCTAssertEqual(spec.languages.count, 14, id)
        }
    }

    /// Full-context with live refresh (like Qwen3 / Granite 5), with the
    /// engine's 35 s single-pass window, and ratings bucketed from models.json
    /// the same way as the existing rows (score 9 → excellent, 7 → good).
    func testCapabilitiesAndRatings() throws {
        let nano = try XCTUnwrap(ModelCatalog.spec(id: "cohere-transcribe-2.0-nano"))
        let full = try XCTUnwrap(ModelCatalog.spec(id: "cohere-transcribe-2.0"))
        for spec in [nano, full] {
            XCTAssertFalse(spec.streaming, spec.id)
            XCTAssertEqual(spec.maxAudioSeconds, 35, spec.id)
            XCTAssertEqual(spec.singlePassWindowSeconds, 35, spec.id)
            XCTAssertEqual(spec.speed, .good, spec.id)
            XCTAssertEqual(spec.weightsLicense, "Apache-2.0", spec.id)
            XCTAssertNotNil(ModelCatalog.registryEntry(id: spec.id),
                            "\(spec.id) must be in the engine registry (models.json)")
        }
        XCTAssertEqual(nano.accuracy, .good)
        XCTAssertEqual(full.accuracy, .excellent)
    }

    /// The downloader fetches every file at the repo root into
    /// `<modelsDirectory>/<assetName>`, so the install URL must be the
    /// `.aimodel` directory the engine loads.
    @MainActor
    func testInstallLocationIsTheAimodelDirectory() throws {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "privovoice-cohere2-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = AppSettings(storeURL: root.appending(path: "settings.json"))
        settings.modelsDirectory = root.appending(path: "Models", directoryHint: .isDirectory)
        let store = ModelStore(settings: settings)
        for id in ids {
            let spec = try XCTUnwrap(ModelCatalog.spec(id: id))
            let url = store.installURL(for: spec)
            XCTAssertEqual(url.lastPathComponent, spec.assetName)
            XCTAssertEqual(url.deletingLastPathComponent().standardizedFileURL,
                           settings.modelsDirectory.standardizedFileURL)
            XCTAssertFalse(store.isInstalled(spec))
        }
    }
}

final class CohereTranscribe2FactoryTests: XCTestCase {
    /// A path that can't be inspected, so the factory falls back to the
    /// catalog's declared backend (the same path as an unreadable asset).
    private let missingAsset = URL(fileURLWithPath: "/nonexistent/cohere-transcribe-2.0-nano-v2.aimodel")

    func testCohere2BuildsALiveFullContextTranscriber() throws {
        let transcriber = try TranscriberFactory.makeLive(
            modelURL: missingAsset, backend: .cohere2, locale: Locale(identifier: "de-DE"))
        XCTAssertTrue(transcriber is LiveFullContextTranscriber<Cohere2Engine>)
        XCTAssertEqual(transcriber.moduleIdentifier, "com.voixful.transcriber.cohere2.live")
        XCTAssertEqual(transcriber.locale.identifier, "de-DE")
    }

    func testAutoDetectLocaleReachesTheTranscriber() throws {
        let transcriber = try TranscriberFactory.makeLive(
            modelURL: missingAsset, backend: .cohere2, locale: .autoDetect)
        XCTAssertTrue(transcriber.locale.isAutoDetect)
    }

    /// Every catalog model carries a valid upstream release day, not in the future.
    func testEveryModelHasReleaseDate() throws {
        for spec in ModelCatalog.all {
            let date = try XCTUnwrap(spec.releaseDateValue, "\(spec.id): missing or malformed releaseDate")
            XCTAssertLessThan(date, Date(), "\(spec.id): releaseDate is in the future")
            XCTAssertNotNil(spec.releaseMonthText)
        }
        XCTAssertEqual(ModelCatalog.all.first { $0.id == "cohere-transcribe-2.0" }?.releaseDate, "2026-12-04")
    }
}
