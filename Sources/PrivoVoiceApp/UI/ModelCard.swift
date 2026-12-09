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

    private var isSelected: Bool { env.settings.selectedModelID == spec.id }
    private var installState: InstallState { env.downloader.state(for: spec) }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.md) {
            header
            Text(spec.summary)
                .font(Typeface.callout)
                .foregroundStyle(Theme.textMuted)
            badges
            languageChips
            Hairline()
            actionRow
            languageRow
        }
        .card(stroke: isSelected ? Theme.accent : Theme.border,
              lineWidth: isSelected ? 1.5 : Theme.hairline)
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: Theme.Space.sm) {
            Text(spec.displayName)
                .font(Typeface.cardTitle)
                .foregroundStyle(Theme.text)
            if let rank {
                RankBadge(rank: rank)
            }
            if isSelected {
                Label("In use", systemImage: "checkmark.circle.fill")
                    .labelStyle(TightLabelStyle())
                    .font(Typeface.chip)
                    .foregroundStyle(Theme.accentText)
            }
            Spacer()
            Text(spec.parameters)
                .font(Typeface.mono)
                .foregroundStyle(Theme.textMuted)
        }
    }

    // MARK: Badges

    private var badges: some View {
        // Wrapping row of capability badges.
        FlowLayout(spacing: 6) {
            if spec.streaming {
                CapabilityBadge(icon: "dot.radiowaves.left.and.right", text: "Streaming", tone: .accent)
            } else {
                CapabilityBadge(icon: "arrow.triangle.2.circlepath", text: "Re-transcribe")
            }
            RatingBadge(label: "Speed", rating: spec.speed)
            RatingBadge(label: "Accuracy", rating: spec.accuracy)
            CapabilityBadge(
                icon: spec.maxAudioSeconds == nil ? "infinity" : "timer",
                text: spec.audioLimitText)
                .help(spec.audioLimitHelp)
                .accessibilityElement(children: .combine)
                .accessibilityHint(spec.audioLimitHelp)
            CapabilityBadge(
                icon: "globe",
                text: spec.languages.count == 1 ? spec.languages[0].displayName : "\(spec.languages.count) languages")
            CapabilityBadge(icon: "internaldrive", text: sizeText)
            if let wer = spec.werLeaderboard {
                CapabilityBadge(icon: "chart.bar", text: "WER \(String(format: "%.2f", wer))")
            }
            CapabilityBadge(icon: "doc.text", text: spec.weightsLicense)
        }
    }

    private var sizeText: String {
        if let installed = env.store.formattedSize(for: spec) { return installed }
        return "≈ \(spec.approxSizeMB) MB"
    }

    @ViewBuilder private var languageChips: some View {
        if spec.languages.count > 1 {
            FlowLayout(spacing: 4) {
                ForEach(spec.languages.prefix(12)) { lang in
                    Text(lang.code.uppercased())
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(Theme.fillSecondary,
                                    in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .foregroundStyle(Theme.textOnFill)
                }
                if spec.languages.count > 12 {
                    Text("+\(spec.languages.count - 12)")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Theme.textMuted)
                }
            }
        }
    }

    // MARK: Actions

    @ViewBuilder private var actionRow: some View {
        HStack(spacing: 10) {
            switch installState {
            case .installed:
                Button {
                    env.settings.selectedModelID = spec.id
                } label: {
                    Label(isSelected ? "Selected" : "Use this model",
                          systemImage: isSelected ? "checkmark.circle.fill" : "circle")
                }
                .buttonStyle(.themed(.primary))
                .disabled(isSelected)

                Spacer()

                Button(role: .destructive) {
                    confirmingDelete = true
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.icon(.ghost, side: 30))
                .help("Delete this model from disk")
                .accessibilityLabel("Delete this model from disk")
                .confirmationDialog(
                    "Delete \(spec.displayName)?",
                    isPresented: $confirmingDelete, titleVisibility: .visible
                ) {
                    Button("Delete", role: .destructive, action: delete)
                } message: {
                    Text("Removes the downloaded asset. You can re-download it later.")
                }

            case let .downloading(fraction):
                if fraction < 0 {
                    ProgressView().controlSize(.small)
                    Text("Downloading…").font(Typeface.caption).foregroundStyle(Theme.textMuted)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Downloading… \(Int(fraction * 100))%")
                            .font(Typeface.metric)
                            .foregroundStyle(Theme.textMuted)
                        ThemedProgressBar(value: fraction)
                            .accessibilityLabel("Downloading")
                    }
                    .frame(maxWidth: 220)
                }
                Spacer()
                Button("Cancel") { env.downloader.cancel(spec) }
                    .buttonStyle(.themed(.secondary))

            case .installing:
                ProgressView().controlSize(.small)
                Text("Installing…").font(Typeface.caption).foregroundStyle(Theme.textMuted)
                Spacer()

            case let .failed(message):
                VStack(alignment: .leading, spacing: 2) {
                    Label("Failed", systemImage: "exclamationmark.triangle")
                        .font(Typeface.caption.weight(.medium)).foregroundStyle(Tone.danger.ink)
                    Text(message).font(.caption2).foregroundStyle(Theme.textMuted).lineLimit(2)
                }
                Spacer()
                Button("Retry") { env.downloader.download(spec) }
                    .buttonStyle(.themed(.primary))
                importButton

            case .notInstalled:
                Button {
                    env.downloader.download(spec)
                } label: {
                    Label("Download", systemImage: "arrow.down.circle")
                }
                .buttonStyle(.themed(.primary))
                .disabled(spec.download == nil)
                importButton
                Spacer()
            }
        }
    }

    /// The spoken-language picker, on the card of the model in use when it
    /// takes a language; the Auto-detect caveat shows while that's chosen.
    @ViewBuilder private var languageRow: some View {
        if isSelected, installState == .installed, spec.acceptsLanguageChoice {
            VStack(alignment: .leading, spacing: 4) {
                LanguagePicker(spec: spec)
                    .fixedSize()
                if spec.effectiveLanguage(forSetting: env.settings.localeIdentifier) == .autoDetect {
                    AutoDetectHelp()
                }
            }
        }
    }

    private var importButton: some View {
        Button("Import…", action: importLocal)
            .buttonStyle(.themed(.secondary))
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
