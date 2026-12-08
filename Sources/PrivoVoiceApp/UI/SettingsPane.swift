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

        Form {
            hotkeysSection

            Section("Dictation") {
                languageRows

                Toggle("Copy transcript to clipboard automatically", isOn: $settings.autoCopy)

                Toggle("Add a space before each dictation", isOn: $settings.autoSpacing)
                Text("Prepends a single space to each transcript so back-to-back "
                     + "dictations don't run together (some models omit boundary spaces).")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("Show live transcription while dictating", isOn: $settings.showLiveTranscription)
                Picker("Transcript position", selection: $settings.transcriptPosition) {
                    Text("Top of screen").tag(TranscriptPosition.top)
                    Text("Bottom of screen").tag(TranscriptPosition.bottom)
                }
                .disabled(!settings.showLiveTranscription)
                Picker("Transcript glass", selection: $settings.transcriptGlass) {
                    Text("Clear, white text").tag(TranscriptGlass.clear)
                    Text("Adaptive, follows system").tag(TranscriptGlass.adaptive)
                }
                .disabled(!settings.showLiveTranscription)
                Text("The recording status (level meter and timer) always shows in the notch. "
                     + "The live transcript appears in a separate glass panel under the menu bar "
                     + "or above the Dock; when off, your words are still pasted when you finish. "
                     + "Adaptive glass follows System Settings → Appearance and switches its text "
                     + "between black and white to suit what's behind it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Models") {
                LabeledContent("Storage location") {
                    HStack {
                        Text(settings.modelsDirectory.path)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                        Button("Change…", action: chooseModelsDirectory)
                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([settings.modelsDirectory])
                        } label: {
                            Image(systemName: "folder")
                        }
                        .help("Reveal in Finder")
                    }
                }
                if settings.modelsDirectory != AppSettings.defaultModelsDirectory {
                    Button("Reset to default location") {
                        settings.modelsDirectory = AppSettings.defaultModelsDirectory
                        env.store.refresh()
                    }
                }

                LabeledContent("Hugging Face token") {
                    SecureField("hf_… (optional)", text: Binding(
                        get: { settings.huggingFaceToken ?? "" },
                        set: { settings.huggingFaceToken = $0.isEmpty ? nil : $0 }))
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 220)
                }
                Text("Only needed to download gated or private model repos. "
                     + "Overridden by the HF_TOKEN environment variable if set.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            advancedSection

            Section {
                LabeledContent("Version", value: "\(AppInfo.displayName) \(AppInfo.versionDescription)")
                if let err = env.appState.lastError {
                    WarningCallout(message: err)
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)   // let the panel tint show through
        .navigationTitle("Settings")
        .alert("Download formatting model?", isPresented: $confirmFormatterDownload) {
            Button("Download") { FormatterStore.shared.download() }
            Button("Cancel", role: .cancel) { env.settings.formatFinalTranscript = false }
        } message: {
            Text("PrivoVoice will download \(FormatterStore.shared.displayName) "
                 + "(\(FormatterStore.shared.approxSizeDescription)) from Hugging Face "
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
                LanguagePicker(spec: spec)
                if spec.supportsAutoDetect {
                    AutoDetectHelp()
                }
            } else {
                LabeledContent("Language") {
                    Text(spec.languages.count == 1
                         ? "\(spec.languages[0].displayName) only"
                         : "Detected automatically")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    /// Keyboard + mouse triggers: push-to-talk (hold) and toggle (press to
    /// start, press again to stop). Every binding is optional; the two
    /// keyboard chords (and the two mouse buttons) must not collide. Split out of `body` to keep the Form expression type-checkable.
    @ViewBuilder
    private var hotkeysSection: some View {
        @Bindable var settings = env.settings
        Section("Hotkeys") {
            LabeledContent("Push-to-talk") {
                VStack(alignment: .trailing, spacing: 6) {
                    ShortcutRecorderView(combo: $settings.hotkey,
                                         conflict: $settings.toggleHotkey,
                                         conflictName: "Toggle recording")
                    HStack(spacing: 6) {
                        Text("Presets:").font(.caption2).foregroundStyle(.secondary)
                        presetButton("fn", KeyCombo(keyCode: nil, modifiers: [.function]))
                        presetButton("⌥Space", KeyCombo(keyCode: 49, keyLabel: "Space", modifiers: [.option]))
                        presetButton("F5", KeyCombo(keyCode: 96, keyLabel: "F5", modifiers: []))
                    }
                }
            }
            LabeledContent("Toggle recording") {
                ShortcutRecorderView(combo: $settings.toggleHotkey,
                                     conflict: $settings.hotkey,
                                     conflictName: "Push-to-talk")
            }
            Text("Push-to-talk: hold to record, release to transcribe and paste. Toggle "
                 + "recording: press once to start, press again to stop. Use either or both "
                 + "— they can't share a key. Any key or chord works, including `fn`+Space, "
                 + "and the trigger is consumed so it doesn't type.")
                .font(.caption)
                .foregroundStyle(.secondary)

            LabeledContent("Mouse push-to-talk") {
                MouseChordRecorderView(chord: $settings.mousePushToTalkButton,
                                       conflict: $settings.mouseToggleButton,
                                       conflictName: "Mouse toggle recording")
            }
            LabeledContent("Mouse toggle recording") {
                MouseChordRecorderView(chord: $settings.mouseToggleButton,
                                       conflict: $settings.mousePushToTalkButton,
                                       conflictName: "Mouse push-to-talk")
            }
            Text("Optional. Bind a mouse button or a chord of buttons pressed together "
                 + "(e.g. Back + Middle) — click to record, then press them with the pointer "
                 + "over this window. In a chord each button alone keeps its usual action; a "
                 + "single bound button stops doing it.")
                .font(.caption)
                .foregroundStyle(.secondary)

            LabeledContent("Hotkeys") {
                if !settings.hasAnyTrigger {
                    statusRow(ok: false, okText: "", badText: "None set")
                } else {
                    statusRow(ok: env.appState.hotkeyActive,
                              okText: "Active", badText: "Inactive")
                }
            }
            LabeledContent("Accessibility") {
                HStack(spacing: 6) {
                    statusRow(ok: env.appState.pasteAuthorized,
                              okText: "Granted", badText: "Not granted")
                    if !env.appState.pasteAuthorized {
                        Button("Open Accessibility") { openPrivacy("Privacy_Accessibility") }
                    }
                }
            }
            Text("Accessibility powers the hotkeys (keyboard and mouse) and pasting. "
                 + "No Input Monitoring is needed.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// The transcript-formatting section: master toggle, capability sub-toggles,
    /// and the cleanup-model management row. Split out of `body` to keep the Form
    /// expression type-checkable.
    @ViewBuilder
    private var advancedSection: some View {
        @Bindable var settings = env.settings
        Section("Advanced") {
            Toggle("Format & correct transcripts", isOn: $settings.formatFinalTranscript)
                .onChange(of: settings.formatFinalTranscript) { _, enabled in
                    // Turning it on without the model installed asks before
                    // downloading; Cancel reverts the toggle. Once confirmed
                    // the toggle stays on and the core falls back to raw
                    // transcripts until the model is ready. No prompt while a
                    // download is already in flight (or the model is installed).
                    guard enabled else { return }
                    switch FormatterStore.shared.phase {
                    case .notInstalled, .failed: confirmFormatterDownload = true
                    case .downloading, .installed: break
                    }
                }
            Text("Runs each finished dictation through a small on-device language "
                 + "model that fixes punctuation, capitalization, and obvious "
                 + "mis-hearings. Transcripts take noticeably longer to deliver "
                 + "while this is on. Applies once the model below finishes "
                 + "downloading — until then you get the raw transcript.")
                .font(.caption)
                .foregroundStyle(.secondary)

            // Capability sub-toggles — children of the master switch above.
            Group {
                Toggle("Remove filler words", isOn: $settings.formatterRemovesFillers)
                Text("Drops \u{201C}um\u{201D}, \u{201C}uh\u{201D}, \u{201C}ah\u{201D}, and stutters.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("Format spoken lists", isOn: $settings.formatterFormatsLists)
                Text("Turns \u{201C}first… second… third…\u{201D} into a list.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("Apply verbal corrections", isOn: $settings.formatterAppliesCorrections)
                Text("\u{201C}Monday — no wait, Tuesday\u{201D} keeps only Tuesday.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.leading, 20)
            .disabled(!settings.formatFinalTranscript)

            // Honesty check: the toggle is on but there's no model to format
            // with and no download running — say so, with a Download action
            // right in the callout.
            if settings.formatFinalTranscript {
                switch FormatterStore.shared.phase {
                case .notInstalled, .failed:
                    WarningCallout(
                        message: "Formatting is on but the model isn't installed — "
                            + "transcripts are delivered unformatted.",
                        actionTitle: "Download",
                        action: { FormatterStore.shared.download() })
                case .downloading, .installed:
                    EmptyView()
                }
            }

            formatterModelRow
        }
    }

    /// The cleanup-model management row, driven by `FormatterStore.shared`.
    @ViewBuilder
    private var formatterModelRow: some View {
        let store = FormatterStore.shared
        LabeledContent(store.displayName) {
            switch store.phase {
            case .notInstalled:
                HStack(spacing: 8) {
                    Text(store.approxSizeDescription)
                        .foregroundStyle(.secondary)
                    Button("Download") { store.download() }
                }

            case .downloading(let fraction):
                HStack(spacing: 8) {
                    ProgressView(value: min(max(fraction, 0), 1))
                        .frame(width: 140)
                    Text("\(Int(min(max(fraction, 0), 1) * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

            case .installed:
                HStack(spacing: 8) {
                    statusRow(ok: true, okText: "Installed", badText: "")
                    Button("Remove") { store.remove() }
                        .controlSize(.small)
                }

            case .failed(let message):
                HStack(spacing: 8) {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(AppTheme.warningText)
                        .lineLimit(2)
                    Button("Retry") { store.download() }
                }
            }
        }
    }

    private func presetButton(_ title: String, _ combo: KeyCombo) -> some View {
        Button(title) { env.settings.hotkey = combo }
            .buttonStyle(.borderless)
            .font(.caption2)
            .disabled(combo.conflicts(with: env.settings.toggleHotkey))
    }

    private func statusRow(ok: Bool, okText: String, badText: String) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(ok ? AppTheme.positive : AppTheme.warning)
                .frame(width: 8, height: 8)
            Text(ok ? okText : badText)
        }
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
