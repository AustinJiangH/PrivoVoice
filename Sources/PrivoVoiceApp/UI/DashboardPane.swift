// The Dashboard: how much you've dictated, made tangible.
//
// Leads with two hero totals (time + words), keeps the beloved playful
// equivalence ("≈ 1.3× the movie Titanic 🚢") so the raw hours mean something,
// then charts your usage over time, then the opt-in telemetry control with full
// disclosure. Everything shown is computed LOCALLY from `UsageStats` /
// `DictationLog` — nothing leaves the Mac unless you turn telemetry on.

import SwiftUI
import PrivoVoiceKit

struct DashboardPane: View {
    @Environment(AppEnvironment.self) private var env

    private var stats: UsageStats { env.telemetry.stats }
    private var log: DictationLog { env.telemetry.log }

    /// Mean audio length per dictation (0 when nothing has been recorded).
    private var avgSeconds: Double {
        stats.totalSessions > 0 ? stats.totalSeconds / Double(stats.totalSessions) : 0
    }
    /// Mean word count per dictation (0 when nothing has been recorded).
    private var avgWords: Int {
        stats.totalSessions > 0 ? Int((Double(stats.totalWords) / Double(stats.totalSessions)).rounded()) : 0
    }

    /// Days shown in the "Usage by day" chart.
    private static let chartDays = 14

    var body: some View {
        @Bindable var settings = env.settings

        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.lg) {
                PageHeader("Dashboard")
                    .padding(.bottom, Theme.Space.xs)

                // The playful equivalences — a beloved feature, and the delightful
                // centerpiece of the page: what you've dictated, made tangible,
                // BEFORE any raw numbers.
                equivalenceHero

                // Then the hard numbers: the two totals, 50/50, as the anchor of
                // the stats block below the playful hero.
                HStack(spacing: Theme.Space.md) {
                    BigStatCard(
                        icon: "clock", tint: Theme.chart1,
                        value: Self.durationText(stats.totalSeconds),
                        label: "Dictated")
                    BigStatCard(
                        icon: "text.word.spacing", tint: Theme.chart3,
                        value: Self.countText(stats.totalWords),
                        label: stats.totalWords == 1 ? "Word" : "Words")
                }

                // Supporting hard numbers — the ones the two hero cards don't
                // already show, so nothing is repeated: total dictations, and the
                // average length + words per dictation.
                HStack(spacing: Theme.Space.md) {
                    StatCard(icon: "waveform", tint: Theme.chart4,
                             value: Self.countText(stats.totalSessions),
                             label: stats.totalSessions == 1 ? "Dictation" : "Dictations")
                    StatCard(icon: "gauge.with.needle", tint: Theme.chart2,
                             value: Self.durationText(avgSeconds),
                             label: "Avg length")
                    StatCard(icon: "text.word.spacing", tint: Theme.chart5,
                             value: Self.countText(avgWords),
                             label: "Avg words")
                }

                // Charts, driven by the local per-dictation history.
                chartsSection

                telemetrySection(isOn: $settings.telemetryEnabled)

                if stats.totalSessions > 0 || !log.records.isEmpty {
                    Button("Reset statistics", role: .destructive) {
                        stats.reset()
                        log.reset()
                    }
                    .buttonStyle(.themed(.destructive, size: .small))
                    .padding(.top, 2)
                }
            }
            .padding(.horizontal, Theme.Space.page)
            .padding(.top, Theme.Space.sm)
            .padding(.bottom, Theme.Space.page)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Dashboard")
    }

    // MARK: Hero equivalence

    @ViewBuilder
    private var equivalenceHero: some View {
        let equivalent = UsageEquivalents.forDuration(seconds: stats.totalSeconds)
        let words = UsageEquivalents.forWords(stats.totalWords)
        VStack(alignment: .leading, spacing: Theme.Space.md) {
            if let e = equivalent {
                Text(e.emoji)
                    .font(.system(size: 56))
                VStack(alignment: .leading, spacing: 6) {
                    Text("You've dictated")
                        .font(.title3.weight(.medium))
                        .foregroundStyle(Theme.textMuted)
                    Text(e.phrase)   // already includes the anchor name
                        .font(Typeface.display)
                        .foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("— that's \(Self.durationText(stats.totalSeconds)) of speech turned into text, entirely on your Mac.")
                        .font(Typeface.callout)
                        .foregroundStyle(Theme.textMuted)
                        .padding(.top, 2)
                }

                // The words equivalence, folded into the hero as its playful
                // companion line (only when we have a comparison to draw).
                if let w = words {
                    HStack(spacing: 10) {
                        Text(w.emoji)
                            .font(.system(size: 22))
                        Text(Self.wordsLine(phrase: w.phrase))
                    }
                    .font(Typeface.body)
                    .foregroundStyle(Theme.textOnFill)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.fillSecondary,
                                in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
                }
            } else {
                Text("🎙️").font(.system(size: 56))
                Text("Nothing dictated yet")
                    .font(Typeface.display)
                    .foregroundStyle(Theme.text)
                Text("Hold your push-to-talk shortcut and speak. Your totals — and a fun comparison — show up here.")
                    .font(Typeface.callout)
                    .foregroundStyle(Theme.textMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.xxl, radius: Theme.Radius.xl)
    }

    // MARK: Charts

    private var chartsSection: some View {
        VStack(alignment: .leading, spacing: Theme.Space.md) {
            UsageByDayChart(buckets: log.dailyTotals(days: Self.chartDays))
            HStack(alignment: .top, spacing: Theme.Space.md) {
                WhenYouDictateChart(buckets: log.hourlyDistribution())
                ByModelChart(buckets: log.modelTotals())
            }
        }
    }

    // MARK: Telemetry opt-in

    private func telemetrySection(isOn: Binding<Bool>) -> some View {
        SettingsGroup {
            SettingsRow("Share anonymous usage stats") {
                Toggle("Share anonymous usage stats", isOn: isOn)
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .controlSize(.small)
            }
            SettingsBlock(isNote: true) {
                // LocalizedStringKey so the **bold** markdown renders (a
                // concatenated String is shown verbatim).
                Text(LocalizedStringKey("PrivoVoice is private by default — this is **off**, and nothing is ever sent unless you turn it on. "
                     + "When enabled, only anonymous **counts** (words, seconds, dictations) and **device info** "
                     + "(OS version, app version, model) leave your Mac. Your transcripts and audio never do. "
                     + "Turn it off any time, and it stays off — the Dashboard above keeps working either way."))
                    .font(Typeface.caption)
                    .foregroundStyle(Theme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// The words-equivalence companion line with the phrase in bold, built as
    /// an `AttributedString` so only the phrase carries the emphasis.
    static func wordsLine(phrase: String) -> AttributedString {
        var line = AttributedString("That's ")
        var accented = AttributedString(phrase)
        accented.foregroundColor = Theme.text
        accented.font = Typeface.body.weight(.semibold)
        line += accented
        line += AttributedString(" worth of words.")
        return line
    }

    // MARK: Formatting

    /// "3h 14m" / "12m 30s" / "45s" / "0s".
    static func durationText(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        if h > 0 { return "\(h)h \(m)m" }
        if m > 0 { return "\(m)m \(s)s" }
        return "\(s)s"
    }

    /// Grouped integer, e.g. "12,480".
    static func countText(_ n: Int) -> String {
        n.formatted(.number.grouping(.automatic))
    }
}

/// A large hero metric tile — half the width, the visual anchor of the
/// Dashboard's numbers.
private struct BigStatCard: View {
    let icon: String
    let tint: Color
    let value: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.md) {
            IconTile(systemImage: icon, tint: tint, background: tint.opacity(0.12), side: 34)
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(value)
                    .font(Typeface.statLarge)
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                Text(label)
                    .font(Typeface.callout)
                    .foregroundStyle(Theme.textMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.xl)
        .accessibilityElement(children: .combine)
    }
}

/// A single number tile in the stat row.
private struct StatCard: View {
    let icon: String
    let tint: Color
    let value: String
    let label: String

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.md) {
            IconTile(systemImage: icon, tint: tint, background: tint.opacity(0.12), side: 30)
            VStack(alignment: .leading, spacing: 0) {
                Text(value)
                    .font(Typeface.statSmall)
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(label)
                    .font(Typeface.caption)
                    .foregroundStyle(Theme.textMuted)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Space.lg)
        .accessibilityElement(children: .combine)
    }
}
