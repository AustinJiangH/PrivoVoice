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
            VStack(alignment: .leading, spacing: 28) {
                PageHeader("Dashboard")

                // The playful equivalence — the page's calm hero: what you've
                // dictated, made tangible, BEFORE any raw numbers.
                equivalenceHero

                // Then the hard numbers: the two totals, then the supporting
                // ones (total dictations, average length + words per dictation).
                VStack(spacing: Theme.Space.md) {
                    HStack(spacing: Theme.Space.md) {
                        StatCard(icon: "clock", value: Self.durationText(stats.totalSeconds),
                                 label: "Dictated", large: true)
                        StatCard(icon: "text.alignleft", value: Self.countText(stats.totalWords),
                                 label: stats.totalWords == 1 ? "Word" : "Words", large: true)
                    }
                    HStack(spacing: Theme.Space.md) {
                        StatCard(icon: "waveform", value: Self.countText(stats.totalSessions),
                                 label: stats.totalSessions == 1 ? "Dictation" : "Dictations")
                        StatCard(icon: "timer", value: Self.durationText(avgSeconds),
                                 label: "Avg length")
                        StatCard(icon: "text.word.spacing", value: Self.countText(avgWords),
                                 label: "Avg words")
                    }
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
                }
            }
            .pageColumn()
        }
        .navigationTitle("Dashboard")
    }

    // MARK: Hero equivalence

    /// A calm hero in Unsloth's manner: the comparison's glyph beside a large,
    /// regular-weight headline, with the supporting lines muted underneath.
    @ViewBuilder
    private var equivalenceHero: some View {
        let equivalent = UsageEquivalents.forDuration(seconds: stats.totalSeconds)
        let words = UsageEquivalents.forWords(stats.totalWords)
        VStack(alignment: .leading, spacing: 10) {
            if let e = equivalent {
                Text("You've dictated")
                    .font(Typeface.callout)
                    .foregroundStyle(Theme.textMuted)
                HStack(alignment: .center, spacing: 12) {
                    Text(e.emoji)
                        .font(.system(size: 30))
                        .accessibilityHidden(true)
                    Text(e.phrase)   // already includes the anchor name
                        .font(Typeface.display(30))
                        .foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("That's \(Self.durationText(stats.totalSeconds)) of speech turned into text, entirely on your Mac.")
                    .font(Typeface.body)
                    .foregroundStyle(Theme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
                // The words equivalence, as the hero's companion line (only
                // when there's a comparison to draw).
                if let w = words {
                    HStack(spacing: 6) {
                        Text(w.emoji)
                            .font(.system(size: 13))
                            .accessibilityHidden(true)
                        Text(Self.wordsLine(phrase: w.phrase))
                            .font(Typeface.body)
                            .foregroundStyle(Theme.textMuted)
                    }
                }
            } else {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: "mic")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(Theme.iconIdle)
                        .accessibilityHidden(true)
                    Text("Nothing dictated yet")
                        .font(Typeface.display(30))
                        .foregroundStyle(Theme.text)
                }
                Text("Hold your push-to-talk shortcut and speak. Your totals — and a fun comparison — show up here.")
                    .font(Typeface.body)
                    .foregroundStyle(Theme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Theme.Space.sm)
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
        VStack(alignment: .leading, spacing: 10) {
            SettingsGroup {
                SettingsRow("Share anonymous usage stats") {
                    Toggle("Share anonymous usage stats", isOn: isOn)
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .controlSize(.small)
                }
            }
            // LocalizedStringKey so the **bold** markdown renders (a
            // concatenated String is shown verbatim).
            Text(LocalizedStringKey("PrivoVoice is private by default — this is **off**, and nothing is ever sent unless you turn it on. "
                 + "When enabled, only anonymous **counts** (words, seconds, dictations) and **device info** "
                 + "(OS version, app version, model) leave your Mac. Your transcripts and audio never do. "
                 + "Turn it off any time, and it stays off — the Dashboard above keeps working either way."))
                .font(Typeface.caption)
                .foregroundStyle(Theme.textMuted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 2)
        }
    }

    /// The words-equivalence companion line with the phrase in bold, built as
    /// an `AttributedString` so only the phrase carries the emphasis.
    static func wordsLine(phrase: String) -> AttributedString {
        var line = AttributedString("That's ")
        var accented = AttributedString(phrase)
        accented.foregroundColor = Theme.text
        accented.font = Typeface.body.weight(.medium)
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

/// A quiet number tile: a thin glyph in a soft disc, the muted label, and the
/// value in medium-weight tabular digits.
private struct StatCard: View {
    let icon: String
    let value: String
    let label: String
    var large = false

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.md) {
            IconDisc(systemImage: icon, tint: Theme.textMuted, side: large ? 34 : 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(Typeface.caption)
                    .foregroundStyle(Theme.textMuted)
                Text(value)
                    .font(large ? Typeface.statLarge : Typeface.statSmall)
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: large ? Theme.Space.xl : Theme.Space.lg)
        .accessibilityElement(children: .combine)
    }
}
