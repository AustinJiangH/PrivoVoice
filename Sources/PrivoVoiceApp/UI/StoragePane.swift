// The Storage page: how much disk PrivoVoice uses and what for — downloaded
// speech models, the formatting model, Core AI's model cache (this macOS
// build, and older builds left by macOS updates), and the app's own data —
// with a total. The cache can be cleared here (the model is unloaded first
// and prepared again after); models and the formatter are removed where they
// are managed (Models page, Settings), so this page links there instead.
// Sizes are measured off the main thread by `StorageModel`.

import SwiftUI
import PrivoVoiceKit

struct StoragePane: View {
    @Environment(AppEnvironment.self) private var env
    @State private var confirmClear = false

    var body: some View {
        let storage = env.storage
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                PageHeader("Storage", subtitle: "What \(AppInfo.name) keeps on this Mac.") {
                    HStack(spacing: Theme.Space.sm) {
                        if storage.isScanning {
                            ProgressView().controlSize(.small)
                        }
                        Button {
                            storage.refresh()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .buttonStyle(.icon(.ghost, side: 30))
                        .help("Measure again")
                        .accessibilityLabel("Refresh")
                    }
                }

                if let error = storage.lastError {
                    Callout(message: error, tone: .danger)
                }

                if let report = storage.report {
                    totalCard(report)
                    speechModels(report)
                    formatter(report)
                    modelCache(report)
                    appData(report)
                } else {
                    ProgressView("Measuring…")
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                }
            }
            .pageColumn()
        }
        .navigationTitle("Storage")
        .onAppear { storage.refresh() }
        .alert("Clear the model cache?", isPresented: $confirmClear) {
            Button("Clear Cache", role: .destructive) { storage.clearModelCache() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(AppInfo.name) will unload the speech model, delete every compiled copy "
                 + "in the cache\(cacheSizeSuffix), and prepare the model in use again. "
                 + "Loading a model the next time takes longer — roughly 10–30 seconds "
                 + "while it is prepared again.")
        }
    }

    private var cacheSizeSuffix: String {
        guard let bytes = env.storage.report?.cacheBytes, bytes > 0 else { return "" }
        return " (\(Self.format(bytes)))"
    }

    // MARK: Sections

    private func totalCard(_ report: StorageReport) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xxs) {
            Text(Self.format(report.totalBytes))
                .font(Typeface.statLarge)
                .foregroundStyle(Theme.text)
            Text("in total: models, model cache and your dictation history")
                .font(Typeface.caption)
                .foregroundStyle(Theme.textMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func speechModels(_ report: StorageReport) -> some View {
        SettingsGroup("Speech models",
                      footer: "Downloaded from Hugging Face into \(env.settings.modelsDirectory.path).") {
            if report.speechModels.isEmpty {
                SettingsBlock {
                    Text("No speech models downloaded.")
                        .font(Typeface.callout)
                        .foregroundStyle(Theme.textMuted)
                }
            }
            // The model in use first, as on the Models page.
            ForEach(report.speechModels.sorted { lhs, rhs in
                (lhs.modelID == env.settings.selectedModelID && !lhs.isLegacyBuild)
                    && !(rhs.modelID == env.settings.selectedModelID && !rhs.isLegacyBuild)
            }) { model in
                SettingsRow(model.displayName, detail: detail(for: model)) {
                    sizeText(model.item.bytes)
                }
            }
            SettingsBlock {
                Button("Manage on the Models page") { env.route.select(.models) }
                    .buttonStyle(.themed(.secondary, size: .small))
            }
        }
    }

    private func detail(for model: StorageModelItem) -> String {
        if model.isLegacyBuild {
            return "A build from an earlier version that this one can't use — update or delete it on the Models page."
        }
        return model.modelID == env.settings.selectedModelID
            ? "The speech model in use."
            : "Downloaded, not in use."
    }

    @ViewBuilder
    private func formatter(_ report: StorageReport) -> some View {
        SettingsGroup("Formatting model") {
            SettingsRow(env.formatter.displayName,
                        detail: "The small on-device language model that formats and corrects "
                            + "transcripts, when that's turned on in Settings.") {
                if let item = report.formatter, item.bytes > 0 {
                    sizeText(item.bytes)
                } else {
                    Text("Not downloaded")
                        .font(Typeface.callout)
                        .foregroundStyle(Theme.textMuted)
                }
            }
            if report.formatter.map({ $0.bytes > 0 }) == true {
                SettingsBlock {
                    Button("Manage in Settings") { env.route.select(.settings) }
                        .buttonStyle(.themed(.secondary, size: .small))
                }
            }
        }
    }

    @ViewBuilder
    private func modelCache(_ report: StorageReport) -> some View {
        let storage = env.storage
        SettingsGroup("Model cache",
                      footer: "Core AI keeps compiled copies of your downloaded models here, prepared "
                          + "for this Mac, so they load in seconds. It can also hold old copies left "
                          + "over from app or macOS updates. Clearing the cache deletes all of them; "
                          + "the model in use is then prepared again (about 10–30 seconds), so only "
                          + "what's in use is kept.") {
            SettingsRow(currentCacheTitle, detail: entriesDetail(report.currentCache?.entryCount ?? 0)) {
                sizeText(report.currentCache?.item.bytes ?? 0)
            }
            if !report.staleCaches.isEmpty {
                SettingsRow("Older macOS versions", detail: staleDetail(report)) {
                    HStack(spacing: Theme.Space.sm) {
                        sizeText(report.staleCacheBytes)
                        Button("Remove") { storage.removeOldCaches() }
                            .buttonStyle(.themed(.secondary, size: .small))
                            .disabled(storage.activity != .idle)
                            .help("Delete the cache left by older macOS versions")
                    }
                }
            }
            SettingsBlock {
                HStack(spacing: Theme.Space.md) {
                    Button("Clear Model Cache…") { confirmClear = true }
                        .buttonStyle(.themed(.destructive, size: .small))
                        .disabled(storage.activity != .idle || env.appState.phase != .idle
                                  || report.allCaches.isEmpty)
                    cacheStatus
                    Spacer(minLength: 0)
                }
            }
        }
    }

    /// What the cache action is doing right now.
    @ViewBuilder private var cacheStatus: some View {
        let storage = env.storage
        if storage.activity != .idle || env.appState.isModelWarming {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(storage.activity == .removingOldCaches ? "Removing…"
                     : env.appState.isModelWarming ? "Warming up model…" : "Clearing…")
                    .font(Typeface.callout)
                    .foregroundStyle(Theme.textMuted)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var currentCacheTitle: String {
        env.storage.currentOSBuild.map { "This macOS (build \($0))" } ?? "This macOS"
    }

    private func entriesDetail(_ count: Int) -> String {
        count == 0 ? "Nothing compiled yet."
            : count == 1 ? "1 compiled entry." : "\(count) compiled entries."
    }

    private func staleDetail(_ report: StorageReport) -> String {
        let builds = report.staleCaches.map(\.osBuild).joined(separator: ", ")
        let count = report.staleCacheEntryCount
        return "Compiled for macOS build \(builds), which this Mac no longer runs — "
            + "\(count == 1 ? "1 entry" : "\(count) entries"), never used again. Safe to remove."
    }

    @ViewBuilder
    private func appData(_ report: StorageReport) -> some View {
        SettingsGroup("Your data") {
            SettingsRow("Dictation history and settings",
                        detail: "Your dictation log (when, how long and how many words — "
                            + "never what you said), usage totals and settings.") {
                sizeText(report.appData?.bytes ?? 0)
            }
        }
    }

    // MARK: Helpers

    private func sizeText(_ bytes: Int64) -> some View {
        Text(Self.format(bytes))
            .font(Typeface.callout.monospacedDigit())
            .foregroundStyle(Theme.textMuted)
    }

    static func format(_ bytes: Int64) -> String {
        bytes == 0 ? "Zero KB" : ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
