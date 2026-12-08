// The spoken language to dictate in, and how each model treats it.
//
// Most models ignore the language they're given: they're English-only, or they
// work out the language themselves (Parakeet v3, Granite, Qwen3-ASR). Two kinds
// of model are told which language to expect, and transcribe noticeably better
// for it:
//   • Nemotron 3.5 Multilingual — the language is a prompt to its encoder.
//   • Cohere Transcribe 2 — the language is a token in its decoder prompt.
// Both can also be asked to detect the language (`Locale.autoDetect`).
//
// The user's choice is ONE app-wide setting (`AppSettings.localeIdentifier`:
// "auto" or a BCP-47 tag). It is resolved against the model in use every time a
// transcriber is built, so the setting never has to be rewritten when the user
// switches models: if the model can't honor it (auto on a model without
// detection, or a language the model doesn't list), the model's default
// language is used instead — and switching back restores the original choice.

import Foundation
import VoixfulSpeech
import VoixfulEngine

/// A spoken-language choice: detect it, or expect one specific language.
public enum DictationLanguage: Hashable, Sendable, Identifiable {
    case autoDetect
    case language(LanguageTag)

    /// Parse a stored setting: "auto" (or the BCP-47 "und" / "mul" aliases)
    /// means auto-detect; anything else is read as a locale's language code.
    public init(settingValue: String) {
        let locale = Locale(identifier: settingValue)
        if locale.isAutoDetect {
            self = .autoDetect
        } else {
            let code = locale.language.languageCode?.identifier.lowercased() ?? settingValue.lowercased()
            self = .language(LanguageTag(code))
        }
    }

    /// The value persisted in `AppSettings.localeIdentifier`.
    public var settingValue: String {
        switch self {
        case .autoDetect: return Locale.autoDetect.identifier
        case .language(let tag): return Self.bcp47Tag(for: tag.code)
        }
    }

    public var id: String { settingValue }

    /// The ISO-639 code, or `nil` for auto-detect.
    public var languageCode: String? {
        switch self {
        case .autoDetect: return nil
        case .language(let tag): return tag.code
        }
    }

    /// The label a language picker shows.
    public var displayName: String {
        switch self {
        case .autoDetect: return "Auto-detect"
        case .language(let tag): return tag.displayName
        }
    }

    /// The locale handed to the transcriber.
    public var locale: Locale { Locale(identifier: settingValue) }

    /// One short line shown next to the Auto-detect option.
    public static let autoDetectHelp =
        "Auto-detect works best when you stay in one language for a while. "
        + "Quick switches and very short phrases can be misheard."

    /// A full `<lang>-<REGION>` tag for an ISO-639 code. Nemotron 3.5 only
    /// accepts the exact tags of its `Language` table (`de-DE`, `ar-AR`, …), so
    /// that table is the source; Cohere Transcribe 2 reads just the language
    /// code, so any of these work for it too.
    static func bcp47Tag(for code: String) -> String {
        if let preferred = preferredTags[code] { return preferred }
        if let match = Language.allCases.first(where: { $0.rawValue.hasPrefix(code + "-") }) {
            return match.rawValue
        }
        return code
    }

    /// Codes whose first `Language` entry isn't the most common variant.
    private static let preferredTags = ["es": "es-ES"]
}

extension ModelSpec {
    /// Whether this model is told which language to expect, so the user should
    /// pick one. `false` for models that ignore it (English-only, or detecting
    /// the language on their own).
    public var acceptsLanguageChoice: Bool {
        switch backend {
        case .cohere2:
            return true
        case .nemotron:
            // The English checkpoint has no language prompt; Nemotron 3.5 does.
            return languages.count > 1
        case .parakeet, .cohere, .granite, .turboctc, .canary, .whisper, .qwen3, .granite5:
            return false
        }
    }

    /// Whether the model can be asked to detect the language itself.
    public var supportsAutoDetect: Bool { acceptsLanguageChoice }

    /// What a language picker offers for this model: Auto-detect (when
    /// supported) followed by each language, sorted by name. Empty for models
    /// that don't take a language.
    public var languageChoices: [DictationLanguage] {
        guard acceptsLanguageChoice else { return [] }
        let specific = languages
            .sorted { $0.displayName < $1.displayName }
            .map(DictationLanguage.language)
        return (supportsAutoDetect ? [.autoDetect] : []) + specific
    }

    /// The specific language used when the setting doesn't fit this model: the
    /// system language if the model has it, else English, else its first one.
    public func defaultLanguage(
        systemLanguageCode: String? = Locale.current.language.languageCode?.identifier
    ) -> DictationLanguage {
        let codes = languages.map(\.code)
        for candidate in [systemLanguageCode?.lowercased(), "en"].compactMap({ $0 })
        where codes.contains(candidate) {
            return .language(LanguageTag(candidate))
        }
        return .language(languages.first ?? LanguageTag("en"))
    }

    /// The language this model will actually use for a stored setting: the
    /// setting itself when the model supports it, otherwise `defaultLanguage`.
    public func effectiveLanguage(
        forSetting value: String,
        systemLanguageCode: String? = Locale.current.language.languageCode?.identifier
    ) -> DictationLanguage {
        let fallback = defaultLanguage(systemLanguageCode: systemLanguageCode)
        guard acceptsLanguageChoice else { return fallback }
        let wanted = DictationLanguage(settingValue: value)
        return languageChoices.contains(wanted) ? wanted : fallback
    }

    /// The locale to build this model's transcriber with for a stored setting.
    /// Only a model that supports detection ever gets `Locale.autoDetect`.
    public func transcriberLocale(
        forSetting value: String,
        systemLanguageCode: String? = Locale.current.language.languageCode?.identifier
    ) -> Locale {
        effectiveLanguage(forSetting: value, systemLanguageCode: systemLanguageCode).locale
    }
}
