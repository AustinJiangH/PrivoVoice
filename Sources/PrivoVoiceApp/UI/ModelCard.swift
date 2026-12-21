// One model in the Models pane: identity, capabilities, and install actions
// (download / import / delete / select).

import SwiftUI
import AppKit
import PrivoVoiceKit

struct ModelCard: View {
    let spec: ModelSpec
    /// Optional rank within a use-case section (1 = recommended). `nil` hides the
    /// rank badge — the default, so existing usages and previews are unaffected.
    var rank: Int? = nil
    @Environment(AppEnvironment.self) private var env

    @State private var confirmingDelete = false
    @State private var showsLanguages = false

    private var isSelected: Bool { env.settings.selectedModelID == spec.id }
    private var installState: InstallState { env.downloader.state(for: spec) }
    /// Installed by an earlier release in a build this version can't load.
    private var needsUpdate: Bool {
        installState == .notInstalled && env.store.needsUpdate(spec)
    }

    /// A row inside its section's card (the section draws the border and the
    /// hairlines between rows): identity and facts on the left, the install
    /// action on the right.
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: Theme.Space.lg) {
                VStack(alignment: .leading, spacing: 6) {
                    header
                    Text(spec.summary)
                        .font(Typeface.callout)
                        .foregroundStyle(Theme.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: Theme.Space.lg) {
                        RatingBadge(label: "Speed", rating: spec.speed)
                        RatingBadge(label: "Accuracy", rating: spec.accuracy)
                    }
                    .padding(.top, 2)
                    facts
                    if showsLanguages {
                        languageList
                            .transition(.opacity)
                    }
                    updateNote
                    failureNote
                    loadFailureNote
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                actions
                    .frame(minHeight: 28)
            }
            languageRow
        }
        .padding(.horizontal, Theme.Space.lg)
        .padding(.vertical, 14)
        .animation(Theme.Motion.base, value: showsLanguages)
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: Theme.Space.sm) {
            Text(spec.displayName)
                .font(Typeface.rowTitle)
                .foregroundStyle(Theme.text)
            if spec.streaming {
                Chip(text: "Streaming", systemImage: "dot.radiowaves.left.and.right", tone: .accent)
                    .help("Words appear while you speak")
            }
            if let rank {
                RankBadge(rank: rank)
            }
        }
    }

    // MARK: Facts

    /// Everything the card knows about the model, as one muted line.
    private var facts: some View {
        var items: [MetaLine.Fact] = []
        if spec.languages.count == 1 {
            items.append(MetaLine.Fact(spec.languages[0].displayName))
        } else {
            items.append(MetaLine.Fact("languages") {
                Button {
                    showsLanguages.toggle()
                } label: {
                    HStack(spacing: 2) {
                        Text("\(spec.languages.count) languages")
                        Image(systemName: showsLanguages ? "chevron.up" : "chevron.down")
                            .font(.system(size: 8, weight: .semibold))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(spec.languages.map(\.displayName).joined(separator: ", "))
                .accessibilityLabel("\(spec.languages.count) languages")
                .accessibilityHint(showsLanguages ? "Hides the list" : "Shows the list")
            })
        }
        items.append(MetaLine.Fact(sizeText))
        items.append(MetaLine.Fact("limit") {
            Text(spec.audioLimitText)
                .help(spec.audioLimitHelp)
                .accessibilityHint(spec.audioLimitHelp)
        })
        if !spec.streaming {
            items.append(MetaLine.Fact("Re-transcribe"))
        }
        if let wer = spec.werLeaderboard {
            items.append(MetaLine.Fact("WER \(String(format: "%.2f", wer))",
                                       help: "Word error rate on the Open ASR Leaderboard (lower is better)"))
        }
        items.append(MetaLine.Fact("\(spec.parameters) params"))
        if let released = spec.releaseMonthText {
            items.append(MetaLine.Fact("Released \(released)",
                                       help: "When the original model was first published"))
        }
        items.append(MetaLine.Fact(spec.weightsLicense, help: "Licence of the model weights"))
        return MetaLine(facts: items)
    }

    private var languageList: some View {
        Text(spec.languages.map { "\($0.displayName) (\($0.code.uppercased()))" }.joined(separator: ", "))
            .font(Typeface.caption)
            .foregroundStyle(Theme.textMuted)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
    }

    private var sizeText: String {
        if let installed = env.store.formattedSize(for: spec) { return installed }
        return "≈ \(spec.approxSizeMB) MB"
    }

    @ViewBuilder private var updateNote: some View {
        if needsUpdate {
            Label("A new, faster build replaces the one you have installed, which this "
                  + "version can no longer use. Update to keep using this model.",
                  systemImage: "arrow.triangle.2.circlepath")
                .font(Typeface.caption)
                .foregroundStyle(Theme.textMuted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        }
    }

    @ViewBuilder private var failureNote: some View {
        if case let .failed(message) = installState {
            Label(message, systemImage: "exclamationmark.triangle")
                .font(Typeface.caption)
                .foregroundStyle(Tone.danger.ink)
                .lineLimit(2)
                .padding(.top, 2)
        }
    }

    /// The model in use crashed the speech engine too often; the app stopped
    /// reloading it until the user says so.
    private var loadFailure: ModelLoadFailure? {
        guard isSelected, let failure = env.appState.modelLoadFailure,
              failure.modelID == spec.id else { return nil }
        return failure
    }

    @ViewBuilder private var loadFailureNote: some View {
        if let loadFailure {
            Callout(message: loadFailure.message, tone: .danger,
                    systemImage: "exclamationmark.octagon.fill",
                    actionTitle: "Try again",
                    action: { env.dictation.retryModelLoad() })
                .padding(.top, 4)
                .accessibilityLabel("Model failed to load. \(loadFailure.message)")
        } else if isSelected, installState == .installed, env.appState.isRecoveringModel {
            Label("The speech engine stopped — reloading the model…",
                  systemImage: "arrow.clockwise")
                .font(Typeface.caption)
                .foregroundStyle(Theme.textMuted)
                .padding(.top, 2)
        }
    }

    // MARK: Actions

    @ViewBuilder private var actions: some View {
        HStack(spacing: Theme.Space.sm) {
            switch installState {
            case .installed:
                if isSelected {
                    Label("In use", systemImage: "checkmark.circle.fill")
                        .labelStyle(TightLabelStyle())
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Theme.accentText)
                        .padding(.horizontal, 4)
                        .accessibilityLabel("In use")
                } else {
                    Button("Use this model") {
                        env.settings.selectedModelID = spec.id
                    }
                    .buttonStyle(.themed(.secondary, size: .small))
                }

                deleteButton

            case let .downloading(fraction):
                if fraction < 0 {
                    ProgressView().controlSize(.small)
                    Text("Downloading…").font(Typeface.caption).foregroundStyle(Theme.textMuted)
                } else {
                    VStack(alignment: .trailing, spacing: 5) {
                        Text("Downloading… \(Int(fraction * 100))%")
                            .font(Typeface.metric)
                            .foregroundStyle(Theme.textMuted)
                        ThemedProgressBar(value: fraction)
                            .frame(width: 120)
                            .accessibilityLabel("Downloading")
                    }
                }
                Button("Cancel") { env.downloader.cancel(spec) }
                    .buttonStyle(.themed(.secondary, size: .small))

            case .installing:
                ProgressView().controlSize(.small)
                Text("Installing…").font(Typeface.caption).foregroundStyle(Theme.textMuted)

            case .failed:
                importButton
                Button("Retry") { env.downloader.download(spec) }
                    .buttonStyle(.themed(.secondary, size: .small))

            case .notInstalled:
                importButton
                if needsUpdate {
                    deleteButton
                }
                Button {
                    env.downloader.download(spec)
                } label: {
                    Label(needsUpdate ? "Update" : "Download", systemImage: "arrow.down")
                }
                // Soft, not green: a page of models would otherwise be a column
                // of accent buttons; green stays for meaning (meters, "In use").
                .buttonStyle(.themed(.secondary, size: .small))
                .disabled(spec.download == nil)
            }
        }
        .fixedSize()
    }

    /// The spoken-language picker, on the card of the model in use when it
    /// takes a language; the Auto-detect caveat shows while that's chosen.
    @ViewBuilder private var languageRow: some View {
        if isSelected, installState == .installed, spec.acceptsLanguageChoice {
            VStack(alignment: .leading, spacing: 4) {
                LanguagePicker(spec: spec)
                    .fixedSize()
                    .font(Typeface.callout)
                if spec.effectiveLanguage(forSetting: env.settings.localeIdentifier) == .autoDetect {
                    AutoDetectHelp()
                }
            }
        }
    }

    private var deleteButton: some View {
        Button(role: .destructive) {
            confirmingDelete = true
        } label: {
            Image(systemName: "trash")
                .font(.system(size: 12, weight: .regular))
        }
        .buttonStyle(.icon(.ghost, side: 26))
        .help(needsUpdate ? "Delete the old build from disk" : "Delete this model from disk")
        .accessibilityLabel(needsUpdate ? "Delete the old build from disk" : "Delete this model from disk")
        .confirmationDialog(
            "Delete \(spec.displayName)?",
            isPresented: $confirmingDelete, titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive, action: delete)
        } message: {
            Text("Removes the downloaded asset. You can re-download it later.")
        }
    }

    private var importButton: some View {
        Button("Import…", action: importLocal)
            .buttonStyle(.themed(.ghost, size: .small))
            .help("Install from a local .aimodel directory")
    }

    private func importLocal() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Import"
        panel.message = "Choose the \(spec.assetName) directory (or any converted .aimodel for this model)."
        if panel.runModal() == .OK, let url = panel.url {
            env.downloader.importLocal(spec, from: url)
        }
    }

    private func delete() {
        try? env.store.delete(spec)
        if isSelected { env.settings.selectedModelID = nil }
    }
}
