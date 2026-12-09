// The HUD's palette — the app's original warm theme, kept verbatim so the
// floating live-transcript overlay (and the menu-bar menu's control tint) look
// exactly as before. The main window uses `Theme` instead; nothing in
// `UI/` outside this folder should reference `HUDTheme`.

import AppKit
import SwiftUI

enum HUDTheme {

    // MARK: - Palette (raw hues)
    // Source: https://coolors.co/fe5d26-f2c078-faedca-c1dbb3-7ebc89
    static let tigerFlame = Color(hex: 0xFE5D26)   // vivid orange-red
    static let sunlitClay = Color(hex: 0xF2C078)   // warm amber
    static let teaGreen = Color(hex: 0xC1DBB3)     // soft green
    static let emerald = Color(hex: 0x7EBC89)      // green

    // MARK: - Semantic roles

    /// HUD + menu-bar menu accent.
    static let accent = tigerFlame
    /// Listening / streaming / within the limit.
    static let positive = emerald
    /// Approaching the single-pass limit; minute-mark reminders.
    static let warning = sunlitClay
    /// Over the limit, errors, stop.
    static let danger = tigerFlame
    /// In-flight work — transcribing, polishing.
    static let progress = sunlitClay
}

extension Color {
    /// 0xRRGGBB hex initializer (sRGB, opaque).
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xff) / 255,
            green: Double((hex >> 8) & 0xff) / 255,
            blue: Double(hex & 0xff) / 255,
            opacity: 1
        )
    }
}
