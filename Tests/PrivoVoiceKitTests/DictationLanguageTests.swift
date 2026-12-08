// The spoken-language setting: which models take a language, when Auto-detect
// is offered, what locale reaches the transcriber, and how a setting that
// doesn't fit the model in use falls back. Pure logic — no model asset.

import XCTest
import Foundation
import VoixfulSpeech
import VoixfulEngine
@testable import PrivoVoiceKit

final class DictationLanguageTests: XCTestCase {
    private func spec(_ id: String) throws -> ModelSpec { try XCTUnwrap(ModelCatalog.spec(id: id)) }

    private var cohereNano: ModelSpec { get throws { try spec("cohere-transcribe-2.0-nano") } }
    private var cohere2: ModelSpec { get throws { try spec("cohere-transcribe-2.0") } }
    private var nemotron35: ModelSpec { get throws { try spec("nemotron-3.5-asr-streaming-0.6b") } }
    private var nemotronEN: ModelSpec { get throws { try spec("nemotron-speech-streaming-en-0.6b") } }
    private var parakeetV3: ModelSpec { get throws { try spec("parakeet-tdt-0.6b-v3") } }
    private var qwen3: ModelSpec { get throws { try spec("qwen3-asr-1.7b") } }

    // MARK: Parsing / persistence

    func testSettingValueRoundTrip() {
        XCTAssertEqual(DictationLanguage(settingValue: "auto"), .autoDetect)
        XCTAssertEqual(DictationLanguage(settingValue: "und"), .autoDetect)
        XCTAssertEqual(DictationLanguage(settingValue: "mul"), .autoDetect)
        XCTAssertEqual(DictationLanguage.autoDetect.settingValue, "auto")

        XCTAssertEqual(DictationLanguage(settingValue: "en-US"), .language(LanguageTag("en")))
        XCTAssertEqual(DictationLanguage(settingValue: "de-DE"), .language(LanguageTag("de")))
        XCTAssertEqual(DictationLanguage(settingValue: "ja"), .language(LanguageTag("ja")))
        XCTAssertEqual(DictationLanguage.language(LanguageTag("de")).settingValue, "de-DE")
    }

    func testAutoDetectHasNoLanguageCode() {
        XCTAssertNil(DictationLanguage.autoDetect.languageCode)
        XCTAssertEqual(DictationLanguage(settingValue: "fr-FR").languageCode, "fr")
    }

    /// Every language a picker can offer must map to a tag the Nemotron 3.5
    /// transcriber accepts (it throws on tags outside its `Language` table).
    func testNemotronLanguagesMapToTagsTheEngineAccepts() throws {
        for tag in try nemotron35.languages {
            let value = DictationLanguage.language(tag).settingValue
            XCTAssertNotNil(Language(rawValue: value), "\(tag.code) → \(value) is not a Nemotron locale")
            XCTAssertNotNil(Language.resolve(bcp47: value))
        }
        XCTAssertNotNil(Language.resolve(bcp47: Locale.autoDetect.identifier(.bcp47)),
                        "auto must reach Nemotron as a tag it resolves")
    }

    /// Every Cohere Transcribe 2 language selects its own prompt token — none
    /// silently falls back to auto-detect.
    func testCohereLanguagesAreSupportedByTheEngine() throws {
        for tag in try cohereNano.languages {
            let locale = DictationLanguage.language(tag).locale
            XCTAssertTrue(Cohere2Engine.isSupported(locale), tag.code)
            XCTAssertEqual(Cohere2Engine.promptLanguage(for: locale), tag.code)
        }
        XCTAssertNil(Cohere2Engine.promptLanguage(for: DictationLanguage.autoDetect.locale))
    }

    // MARK: Which models take a language

    func testOnlyPromptableModelsOfferAChoice() throws {
        XCTAssertTrue(try cohereNano.acceptsLanguageChoice)
        XCTAssertTrue(try cohere2.acceptsLanguageChoice)
        XCTAssertTrue(try nemotron35.acceptsLanguageChoice)
        XCTAssertFalse(try nemotronEN.acceptsLanguageChoice)
        XCTAssertFalse(try parakeetV3.acceptsLanguageChoice)
        XCTAssertFalse(try qwen3.acceptsLanguageChoice)

        let choosers = ModelCatalog.all.filter(\.acceptsLanguageChoice).map(\.id)
        XCTAssertEqual(Set(choosers), [
            "cohere-transcribe-2.0-nano", "cohere-transcribe-2.0", "nemotron-3.5-asr-streaming-0.6b",
        ])
    }

    func testAutoDetectIsOfferedFirstOnlyWhereSupported() throws {
        for spec in ModelCatalog.all {
            let choices = spec.languageChoices
            if spec.supportsAutoDetect {
                XCTAssertEqual(choices.first, .autoDetect, spec.id)
                XCTAssertEqual(choices.count, spec.languages.count + 1, spec.id)
            } else {
                XCTAssertFalse(choices.contains(.autoDetect), spec.id)
            }
        }
        XCTAssertEqual(try cohereNano.languageChoices.count, 15)
    }

    // MARK: Locale reaching the transcriber

    func testAutoReachesTheTranscriberOnlyForModelsThatSupportIt() throws {
        XCTAssertTrue(try cohereNano.transcriberLocale(forSetting: "auto").isAutoDetect)
        XCTAssertTrue(try nemotron35.transcriberLocale(forSetting: "auto").isAutoDetect)
        for spec in try [nemotronEN, parakeetV3, qwen3] {
            XCTAssertFalse(spec.transcriberLocale(forSetting: "auto", systemLanguageCode: "en").isAutoDetect,
                           spec.id)
        }
    }

    func testSpecificLanguageReachesTheTranscriber() throws {
        XCTAssertEqual(try cohereNano.transcriberLocale(forSetting: "ja-JP").identifier, "ja-JP")
        XCTAssertEqual(try cohere2.transcriberLocale(forSetting: "de-DE").identifier, "de-DE")
        XCTAssertEqual(try nemotron35.transcriberLocale(forSetting: "ar-AR").identifier, "ar-AR")
    }

    /// The default setting reaches every model as before: en-US.
    func testDefaultSettingIsUnchangedForEveryEnglishCapableModel() {
        for spec in ModelCatalog.all where spec.languages.contains(LanguageTag("en")) {
            XCTAssertEqual(spec.transcriberLocale(forSetting: "en-US", systemLanguageCode: "en").identifier,
                           "en-US", spec.id)
        }
    }

    // MARK: Switching models

    /// Auto on Cohere, then a model without detection: it gets a specific
    /// language (system language when the model has it, else English), and
    /// the stored setting survives so switching back restores auto.
    func testAutoFallsBackOnAModelWithoutDetection() throws {
        let setting = "auto"
        XCTAssertEqual(try nemotronEN.effectiveLanguage(forSetting: setting, systemLanguageCode: "de"),
                       .language(LanguageTag("en")))
        XCTAssertEqual(try nemotronEN.transcriberLocale(forSetting: setting, systemLanguageCode: "de").identifier,
                       "en-US")
        XCTAssertEqual(try parakeetV3.effectiveLanguage(forSetting: setting, systemLanguageCode: "de"),
                       .language(LanguageTag("de")))
        XCTAssertEqual(try cohereNano.effectiveLanguage(forSetting: setting, systemLanguageCode: "de"),
                       .autoDetect)
    }

    /// A language the new model doesn't list (Russian on Cohere) falls back to
    /// the model's default instead of silently becoming auto-detect.
    func testUnsupportedLanguageFallsBackToTheModelDefault() throws {
        XCTAssertEqual(try cohere2.effectiveLanguage(forSetting: "ru-RU", systemLanguageCode: "fr"),
                       .language(LanguageTag("fr")))
        XCTAssertEqual(try cohere2.effectiveLanguage(forSetting: "ru-RU", systemLanguageCode: "ru"),
                       .language(LanguageTag("en")))
        XCTAssertFalse(try cohere2.transcriberLocale(forSetting: "ru-RU", systemLanguageCode: "ru").isAutoDetect)
        // Greek is a Cohere language but not one the app lists for Nemotron 3.5.
        XCTAssertEqual(try nemotron35.effectiveLanguage(forSetting: "el-GR", systemLanguageCode: "en"),
                       .language(LanguageTag("en")))
    }

    func testDefaultLanguageWithoutEnglishUsesFirstListed() {
        let spec = ModelSpec(
            id: "x", displayName: "X", backend: .cohere2, upstreamRepo: "x/x",
            assetName: "x.aimodel", parameters: "1 B", approxSizeMB: 1,
            languages: [LanguageTag("ja"), LanguageTag("ko")], streaming: false,
            speed: .good, accuracy: .good, weightsLicense: "MIT", werLeaderboard: nil,
            maxAudioSeconds: 30, summary: "", download: nil)
        XCTAssertEqual(spec.defaultLanguage(systemLanguageCode: "de"), .language(LanguageTag("ja")))
        XCTAssertEqual(spec.defaultLanguage(systemLanguageCode: "ko"), .language(LanguageTag("ko")))
    }

    // MARK: Settings

    @MainActor
    func testAutoSettingPersists() {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "privovoice-lang-\(UUID().uuidString)/settings.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let a = AppSettings(storeURL: url)
        XCTAssertEqual(a.localeIdentifier, "en-US", "a specific language stays the default")
        a.localeIdentifier = DictationLanguage.autoDetect.settingValue
        a.saveNow()
        let b = AppSettings(storeURL: url)
        XCTAssertEqual(DictationLanguage(settingValue: b.localeIdentifier), .autoDetect)
    }
}
