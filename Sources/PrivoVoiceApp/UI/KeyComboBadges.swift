// Renders a `KeyCombo` as per-key "key cap" badges joined by a dimmed "+".
//
// E.g. Control+M → [⌃] + [M]; ⌥Space → [⌥] + [Space]; the default `fn` → [fn]
// (a single badge, no plus). An empty combo renders a subtle "Not set" badge.
// Sized for inline use (caption-ish). Consumes `KeyCombo.badgeComponents` from
// PrivoVoiceKit, so it stays AppKit-free and previewable.

import SwiftUI
import PrivoVoiceKit

struct KeyComboBadges: View {
    let combo: KeyCombo

    var body: some View {
        let tokens = combo.badgeComponents
        HStack(spacing: 5) {
            if tokens.isEmpty {
                KeyCap(text: "Not set", muted: true)
            } else {
                ForEach(Array(tokens.enumerated()), id: \.offset) { index, token in
                    if index > 0 {
                        Text("+")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Theme.iconIdle)
                    }
                    KeyCap(text: token, muted: false)
                }
            }
        }
    }
}

/// One rounded, monospaced key cap with a subtle fill and hairline border.
/// Shared by the keyboard and mouse binding badges.
struct KeyCap: View {
    let text: String
    let muted: Bool

    var body: some View {
        Text(text)
            .font(Typeface.mono.weight(.medium))
            .foregroundStyle(muted ? Theme.textMuted : Theme.text)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous)
                    .fill(Theme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous)
                            .strokeBorder(Theme.border, lineWidth: Theme.hairline)))
    }
}

#if DEBUG
#Preview("KeyComboBadges") {
    VStack(alignment: .leading, spacing: 14) {
        KeyComboBadges(combo: KeyCombo(keyCode: nil, modifiers: [.function]))
        KeyComboBadges(combo: KeyCombo(keyCode: 49, keyLabel: "Space", modifiers: [.option]))
        KeyComboBadges(combo: KeyCombo(keyCode: 46, keyLabel: "M", modifiers: [.control]))
        KeyComboBadges(combo: KeyCombo(keyCode: nil, modifiers: []))
    }
    .padding(28)
}
#endif
