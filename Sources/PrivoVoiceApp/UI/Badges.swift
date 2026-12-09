// Small, quiet indicators for the model rows: the rank / recommendation, the
// speed and accuracy meters, and the muted metadata line.

import SwiftUI
import PrivoVoiceKit

/// Marks a model's rank within a use-case section: #1 reads "Recommended"
/// (a small accent badge), alternates show their rank as muted text (#2, #3, …).
struct RankBadge: View {
    let rank: Int

    private var isTop: Bool { rank == 1 }

    var body: some View {
        Group {
            if isTop {
                Chip(text: "Recommended", tone: .accent)
            } else {
                Text("#\(rank)")
                    .font(Typeface.metric)
                    .foregroundStyle(Theme.textMuted)
            }
        }
        .help(isTop ? "Recommended for this use case" : "Also good — alternate #\(rank)")
    }
}

/// A labelled 1–3 rating as three small dots (Speed ●●○).
struct RatingBadge: View {
    let label: String
    let rating: Rating

    var body: some View {
        DotMeter(label: label, value: rating.rawValue, detail: rating.label)
    }
}

/// One line of muted facts joined by middle dots ("English · 370 MB · …"),
/// wrapping between facts when the row is narrow.
struct MetaLine: View {
    struct Fact: Identifiable {
        let id: String
        let view: AnyView
        init(_ id: String, @ViewBuilder _ view: () -> some View) {
            self.id = id
            self.view = AnyView(view())
        }
        init(_ text: String, help: String? = nil) {
            self.id = text
            self.view = AnyView(Text(text).help(help ?? ""))
        }
    }

    let facts: [Fact]

    var body: some View {
        FlowLayout(spacing: 0, lineSpacing: 3) {
            ForEach(Array(facts.enumerated()), id: \.element.id) { index, fact in
                // The separator trails its fact, so a wrapped line never
                // starts with a dot.
                HStack(spacing: 0) {
                    fact.view
                    if index < facts.count - 1 {
                        Text(" · ").foregroundStyle(Theme.iconIdle).accessibilityHidden(true)
                            .padding(.trailing, 2)
                    }
                }
            }
        }
        .font(Typeface.caption.monospacedDigit())
        .foregroundStyle(Theme.textMuted)
    }
}
