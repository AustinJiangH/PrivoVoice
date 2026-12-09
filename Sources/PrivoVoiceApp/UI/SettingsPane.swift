// The Settings pane: hotkeys (keyboard + mouse), dictation options, models
// location, version.

import SwiftUI
import AppKit
import PrivoVoiceKit

struct SettingsPane: View {
    @Environment(AppEnvironment.self) private var env

    /// Shown when the formatting toggle is switched on without the model
    /// installed — the ~1 GB download needs explicit consent first.
    @State private var confirmFormatterDownload = false

    var body: some View {
        @Bindable var settings = env.settings

        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xxl) {
                PageHeader("Settings")

                hotkeysSection

                SettingsGroup("Dictation") {
                    languageRows

                    SettingsToggle("Copy transcript to clipboard automatically", isOn: $settings.autoCopy)

                    SettingsToggle(
                        "Add a space before each dictation",
                        detail: "Prepends a single space to each transcript so back-to-back "
                            + "dictations don't run together (some models omit boundary spaces).",
                        isOn: $settings.autoSpacing)

                    SettingsToggle("Show live transcription while dictating", isOn: $settings.showLiveTranscription)
                    SettingsRow("Transcript position") {
                        Picker("Transcript position", selection: $settings.transcriptPosition) {
                            Text("Top of screen").tag(TranscriptPosition.top)
                            Text("Bottom of screen").tag(TranscriptPosition.bottom)
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                    .disabled(!settings.showLiveTranscription)
                    SettingsRow("Transcript glass") {
                        Picker("Transcript glass", selection: $settings.transcriptGlass) {
                            Text("Clear, white text").tag(TranscriptGlass.clear)
                            Text("Adaptive, follows system").tag(TranscriptGlass.adaptive)
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                    .disabled(!settings.showLiveTranscription)
                    SettingsNote("The recording status (level meter and timer) always shows in the notch. "
                                 + "The live transcript appears in a separate glass panel under the menu bar "
                                 + "or above the Dock; when off, your words are still pasted when you finish. "
                                 + "Adaptive glass follows System Settings → Appearance and switches its text "
                                 + "between black and white to suit what's behind it.")
                }

                SettingsGroup("Models") {
                    SettingsRow("Storage location") {
                        HStack(spacing: Theme.Space.sm) {
                            Text(settings.modelsDirectory.path)
                                .font(Typeface.callout)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .foregroundStyle(Theme.textMuted)
                                .textSelection(.enabled)
                                .frame(maxWidth: 260, alignment: .trailing)
                            Button("Change…", action: chooseModelsDirectory)
                                .buttonStyle(.themed(.secondary, size: .small))
                            Button {
                                NSWorkspace.shared.activateFileViewerSelecting([settings.modelsDirectory])
                            } label: {
                                Image(systemName: "folder")
                            }
                            .buttonStyle(.icon(.secondary, side: 24))
                            .help("Reveal in Finder")
                            .accessibilityLabel("Reveal in Finder")
                        }
                    }
                    if settings.modelsDirectory != AppSettings.defaultModelsDirectory {
                        SettingsBlock {
                            Button("Reset to default location") {
                                settings.modelsDirectory = AppSettings.defaultModelsDirectory
                                env.store.refresh()
                            }
                            .buttonStyle(.themed(.secondary, size: .small))
                        }
                    }

                    SettingsRow(
                        "Hugging Face token",
                        detail: "Only needed to download gated or private model repos. "
                            + "Overridden by the HF_TOKEN environment variable if set."
                    ) {
                        SecureField("hf_… (optional)", text: Binding(
                            get: { settings.huggingFaceToken ?? "" },
                            set: { settings.huggingFaceToken = $0.isEmpty ? nil : $0 }))
                        .textFieldStyle(.plain)
                        .font(Typeface.body)
                        .padding(.horizontal, 10)
                        .frame(width: 240, height: 28)
                        .filledInput()
                        .accessibilityLabel("Hugging Face token")
                    }
                }

                advancedSection

                SettingsGroup("About") {
                    SettingsRow("Version") {
                        Text("\(AppInfo.displayName) \(AppInfo.versionDescription)")
                            .font(Typeface.callout)
                            .foregroundStyle(Theme.textMuted)
                            .textSelection(.enabled)
                    }
                    if let err = env.appState.lastError {
                        SettingsBlock {
                            WarningCallout(message: err)
                        }
                    }
                }
            }
            .frame(maxWidth: Theme.readableWidth, alignment: .leading)
            .padding(.horizontal, Theme.Space.page)
            .padding(.top, Theme.Space.sm)
            .padding(.bottom, Theme.Space.page)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Settings")
        .alert("Download formatting model?", isPresented: $confirmFormatterDownload) {
            Button("Download") { env.formatter.download() }
            Button("Cancel", role: .cancel) { env.settings.formatFinalTranscript = false }
        } message: {
            Text("PrivoVoice will download \(env.formatter.displayName) "
                 + "(\(env.formatter.approxSizeDescription)) from Hugging Face "
                 + "to your Mac.")
        }
    }

    /// The spoken language for the model in use: a picker when the model takes
    /// one (with the Auto-detect caveat when it can detect), otherwise a note
    /// on how the model handles language. Nothing until a model is selected.
    @ViewBuilder
    private var languageRows: some View {
        if let spec = env.settings.selectedModelID.flatMap(ModelCatalog.spec(id:)) {
            if spec.acceptsLanguageChoice {
                SettingsRow("Language",
                            detail: spec.supportsAutoDetect ? DictationLanguage.autoDetectHelp : nil) {
                    LanguagePicker(spec: spec)
                        .labelsHidden()
                        .fixedSize()
                }
            } else {
                SettingsRow("Language") {
                    Text(spec.languages.count == 1
                         ? "\(spec.languages[0].displayName) only"
                         : "Detected automatically")
                        .font(Typeface.callout)
                        .foregroundStyle(Theme.textMuted)
                }
            }
        }
    }

    /// Keyboard + mouse triggers: push-to-talk (hold) and toggle (press to
    /// start, press again to stop). Every binding is optional; the two
    /// keyboard chords (and the two mouse buttons) must not collide.
    @ViewBuilder
    private var hotkeysSection: some View {
        @Bindable var settings = env.settings
        SettingsGroup("Hotkeys") {
            SettingsRow("Push-to-talk") {
                VStack(alignment: .trailing, spacing: 6) {
                    ShortcutRecorderView(combo: $settings.hotkey,
                                         conflict: $settings.toggleHotkey,
                                         conflictName: "Toggle recording")
                    HStack(spacing: 6) {
                        Text("Presets:").font(.caption2).foregroundStyle(Theme.textMuted)
                        presetButton("fn", KeyCombo(keyCode: nil, modifiers: [.function]))
                        presetButton("⌥Space", KeyCombo(keyCode: 49, keyLabel: "Space", modifiers: [.option]))
                        presetButton("F5", KeyCombo(keyCode: 96, keyLabel: "F5", modifiers: []))
                    }
                }
            }
            SettingsRow("Toggle recording") {
                ShortcutRecorderView(combo: $settings.toggleHotkey,
                                     conflict: $settings.hotkey,
                                     conflictName: "Push-to-talk")
            }
            SettingsNote("Push-to-talk: hold to record, release to transcribe and paste. Toggle "
                         + "recording: press once to start, press again to stop. Use either or both "
                         + "— they can't share a key. Any key or chord works, including `fn`+Space, "
                         + "and the trigger is consumed so it doesn't type.")

            SettingsRow("Mouse push-to-talk") {
                MouseChordRecorderView(chord: $settings.mousePushToTalkButton,
                                       conflict: $settings.mouseToggleButton,
                                       conflictName: "Mouse toggle recording")
            }
            SettingsRow("Mouse toggle recording") {
                MouseChordRecorderView(chord: $settings.mouseToggleButton,
                                       conflict: $settings.mousePushToTalkButton,
                                       conflictName: "Mouse push-to-talk")
            }
            SettingsNote("Optional. Bind a mouse button or a chord of buttons pressed together "
                         + "(e.g. Back + Middle) — click to record, then press them with the pointer "
                         + "over this window. In a chord each button alone keeps its usual action; a "
                         + "single bound button stops doing it.")

            SettingsRow("Hotkeys") {
                if !settings.hasAnyTrigger {
                    statusRow(ok: false, okText: "", badText: "None set")
                } else {
                    statusRow(ok: env.appState.hotkeyActive,
                              okText: "Active", badText: "Inactive")
                }
            }
            SettingsRow("Accessibility") {
                HStack(spacing: Theme.Space.sm) {
                    statusRow(ok: env.appState.pasteAuthorized,
                              okText: "Granted", badText: "Not granted")
                    if !env.appState.pasteAuthorized {
                        Button("Open Accessibility") { openPrivacy("Privacy_Accessibility") }
                            .buttonStyle(.themed(.secondary, size: .small))
                    }
                }
            }
            SettingsNote("Accessibility powers the hotkeys (keyboard and mouse) and pasting. "
                         + "No Input Monitoring is needed.")
        }
    }

    /// The transcript-formatting section: master toggle, capability sub-toggles,
    /// and the cleanup-model management row.
    @ViewBuilder
    private var advancedSection: some View {
        @Bindable var settings = env.settings
        SettingsGroup("Advanced") {
            SettingsToggle(
                "Format & correct transcripts",
                detail: "Runs each finished dictation through a small on-device language "
                    + "model that fixes punctuation, capitalization, and obvious "
                    + "mis-hearings. Transcripts take noticeably longer to deliver "
                    + "while this is on. Applies once the model below finishes "
                    + "downloading — until then you get the raw transcript.",
                isOn: $settings.formatFinalTranscript)
                .onChange(of: settings.formatFinalTranscript) { _, enabled in
                    // Turning it on without the model installed asks before
                    // downloading; Cancel reverts the toggle. Once confirmed
                    // the toggle stays on and the core falls back to raw
                    // transcripts until the model is ready. No prompt while a
                    // download is already in flight (or the model is installed).
                    guard enabled else { return }
                    switch env.formatter.phase {
                    case .notInstalled, .failed: confirmFormatterDownload = true
                    case .downloading, .installed: break
                    }
                }

            // Capability sub-toggles — children of the master switch above.
            Group {
                SettingsToggle("Remove filler words",
                               detail: "Drops \u{201C}um\u{201D}, \u{201C}uh\u{201D}, \u{201C}ah\u{201D}, and stutters.",
                               isOn: $settings.formatterRemovesFillers)
                SettingsToggle("Format spoken lists",
                               detail: "Turns \u{201C}first… second… third…\u{201D} into a list.",
                               isOn: $settings.formatterFormatsLists)
                SettingsToggle("Apply verbal corrections",
                               detail: "\u{201C}Monday — no wait, Tuesday\u{201D} keeps only Tuesday.",
                               isOn: $settings.formatterAppliesCorrections)
            }
            .padding(.leading, 20)
            .disabled(!settings.formatFinalTranscript)

            // Honesty check: the toggle is on but there's no model to format
            // with and no download running — say so, with a Download action
            // right in the callout.
            if settings.formatFinalTranscript {
                switch env.formatter.phase {
                case .notInstalled, .failed:
                    SettingsBlock {
                        WarningCallout(
                            message: "Formatting is on but the model isn't installed — "
                                + "transcripts are delivered unformatted.",
                            actionTitle: "Download",
                            action: { env.formatter.download() })
                    }
                case .downloading, .installed:
                    EmptyView()
                }
            }

            formatterModelRow
        }
    }

    /// The cleanup-model management row, driven by `env.formatter`.
    @ViewBuilder
    private var formatterModelRow: some View {
        let store = env.formatter
        SettingsRow(store.displayName) {
            switch store.phase {
            case .notInstalled:
                HStack(spacing: Theme.Space.sm) {
                    Text(store.approxSizeDescription)
                        .font(Typeface.callout)
                        .foregroundStyle(Theme.textMuted)
                    Button("Download") { store.download() }
                        .buttonStyle(.themed(.primary, size: .small))
                }

            case .downloading(let fraction):
                HStack(spacing: Theme.Space.sm) {
                    ThemedProgressBar(value: min(max(fraction, 0), 1))
                        .frame(width: 140)
                        .accessibilityLabel("Downloading")
                    Text("\(Int(min(max(fraction, 0), 1) * 100))%")
                        .font(Typeface.metric)
                        .foregroundStyle(Theme.textMuted)
                }

            case .installed:
                HStack(spacing: Theme.Space.sm) {
                    statusRow(ok: true, okText: "Installed", badText: "")
                    Button("Remove") { store.remove() }
                        .buttonStyle(.themed(.secondary, size: .small))
                }

            case .failed(let message):
                HStack(spacing: Theme.Space.sm) {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .font(Typeface.caption)
                        .foregroundStyle(Tone.warning.ink)
                        .lineLimit(2)
                    Button("Retry") { store.download() }
                        .buttonStyle(.themed(.secondary, size: .small))
                }
            }
        }
    }

    private func presetButton(_ title: String, _ combo: KeyCombo) -> some View {
        Button(title) { env.settings.hotkey = combo }
            .buttonStyle(.themed(.secondary, size: .small))
            .disabled(combo.conflicts(with: env.settings.toggleHotkey))
    }

    private func statusRow(ok: Bool, okText: String, badText: String) -> some View {
        HStack(spacing: 6) {
            StatusDot(color: ok ? Theme.success : Theme.warning)
            Text(ok ? okText : badText)
                .font(Typeface.callout)
                .foregroundStyle(Theme.text)
        }
        .accessibilityElement(children: .combine)
    }

    private func openPrivacy(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }

    private func chooseModelsDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        panel.directoryURL = env.settings.modelsDirectory
        if panel.runModal() == .OK, let url = panel.url {
            env.settings.modelsDirectory = url
            env.store.refresh()
        }
    }
}
