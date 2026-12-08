// The spoken-language picker for a model that takes a language (Nemotron 3.5
// Multilingual, Cohere Transcribe 2). Shown in Settings and on the selected
// model's card. Reads and writes the one app-wide setting; the picker shows the
// language the model will actually use, which falls back to the model's
// default when the setting doesn't fit it (see `DictationLanguage`).

import SwiftUI
import PrivoVoiceKit

struct LanguagePicker: View {
    let spec: ModelSpec

    @Environment(AppEnvironment.self) private var env

    var body: some View {
        Picker("Language", selection: Binding(
            get: { spec.effectiveLanguage(forSetting: env.settings.localeIdentifier) },
            set: { env.settings.localeIdentifier = $0.settingValue })
        ) {
            ForEach(spec.languageChoices) { choice in
                Text(choice.displayName).tag(choice)
                if choice == .autoDetect { Divider() }
            }
        }
    }
}

/// The one-line caveat that sits next to the Auto-detect option.
struct AutoDetectHelp: View {
    var body: some View {
        Text(DictationLanguage.autoDetectHelp)
            .font(Typeface.caption)
            .foregroundStyle(Theme.textMuted)
            .fixedSize(horizontal: false, vertical: true)
    }
}
