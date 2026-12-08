// Small reusable capability indicators for the model cards.

import SwiftUI
import PrivoVoiceKit

/// A chip with an icon + label, neutral unless a tone carries meaning.
struct CapabilityBadge: View {
    let icon: String
    let text: String
    var tone: Tone = .neutral

    var body: some View {
        Chip(text: text, systemImage: icon, tone: tone)
    }
}

/// Marks a model's rank within a use-case section: #1 reads "Recommended"
/// (accent), alternates show their numeric rank (#2, #3, …).
struct RankBadge: View {
    let rank: Int

    private var isTop: Bool { rank == 1 }

    var body: some View {
        Group {
            if isTop {
                Chip(text: "Recommended", systemImage: "star.fill", tone: .accent)
            } else {
                Chip(text: "#\(rank)")
            }
        }
        .help(isTop ? "Recommended for this use case" : "Also good — alternate #\(rank)")
    }
}

/// A labelled 1–3 rating shown as filled/empty pips (e.g. Speed ●●○).
struct RatingBadge: View {
    let label: String
    let rating: Rating

    var body: some View {
        HStack(spacing: 5) {
            Text(label)
                .font(Typeface.chip)
                .foregroundStyle(Theme.textOnFill)
            HStack(spacing: 2) {
                ForEach(1...3, id: \.self) { i in
                    Circle()
                        .fill(i <= rating.rawValue ? Theme.accent : Theme.text.opacity(0.12))
                        .frame(width: 6, height: 6)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Theme.fillSecondary, in: Capsule(style: .continuous))
        .help("\(label): \(rating.label)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(rating.label)")
    }
}
