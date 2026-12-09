// An sRGB colour value plus the contrast maths the theme uses. Colours live as
// `RGB` (not `Color`) so they can be blended, compared and contrast-checked in
// tests; `Theme` turns them into appearance-aware SwiftUI colours. This file and
// `Theme.swift` are the only places colour literals for the window live.

import AppKit
import SwiftUI

struct RGB: Hashable, Sendable {
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double = 1

    init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red; self.green = green; self.blue = blue; self.alpha = alpha
    }

    /// 0xRRGGBB.
    init(_ hex: UInt32, alpha: Double = 1) {
        self.init(
            red: Double((hex >> 16) & 0xff) / 255,
            green: Double((hex >> 8) & 0xff) / 255,
            blue: Double(hex & 0xff) / 255,
            alpha: alpha)
    }

    static let white = RGB(0xFFFFFF)
    static let black = RGB(0x000000)

    var nsColor: NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    func opacity(_ alpha: Double) -> RGB {
        RGB(red: red, green: green, blue: blue, alpha: alpha)
    }

    /// This colour laid over `background` at `amount` (0…1), as an opaque colour.
    func over(_ background: RGB, amount: Double) -> RGB {
        RGB(red: background.red + (red - background.red) * amount,
            green: background.green + (green - background.green) * amount,
            blue: background.blue + (blue - background.blue) * amount)
    }

    /// Flattens a translucent colour onto `background`.
    func flattened(on background: RGB) -> RGB {
        RGB(red: red, green: green, blue: blue).over(background, amount: alpha)
    }

    /// WCAG 2 relative luminance.
    var luminance: Double {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// WCAG 2 contrast ratio (1…21) between two opaque colours.
    func contrast(with other: RGB) -> Double {
        let a = luminance, b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// This colour moved toward `target` in small steps until it reaches
    /// `ratio` against `background` — e.g. the brand green darkened just enough
    /// to be readable as text on white. Returns `self` if it already does.
    func ink(on background: RGB, toward target: RGB, ratio: Double = 4.5) -> RGB {
        var ink = self
        var step = 0.0
        while ink.contrast(with: background) < ratio, step < 1 {
            step += 0.02
            ink = target.over(self, amount: step)
        }
        return ink
    }
}

/// One token's values per appearance. High-contrast values default to the
/// regular ones; they apply when "Increase contrast" is on in System Settings.
struct Adaptive: Sendable {
    var light: RGB
    var dark: RGB
    var lightHighContrast: RGB?
    var darkHighContrast: RGB?

    init(_ light: RGB, _ dark: RGB, highContrast: (light: RGB, dark: RGB)? = nil) {
        self.light = light
        self.dark = dark
        self.lightHighContrast = highContrast?.light
        self.darkHighContrast = highContrast?.dark
    }

    /// Same value in every appearance.
    init(_ both: RGB) { self.init(both, both) }

    func resolve(dark isDark: Bool, highContrast: Bool = false) -> RGB {
        switch (isDark, highContrast) {
        case (false, false): return light
        case (true, false): return dark
        case (false, true): return lightHighContrast ?? light
        case (true, true): return darkHighContrast ?? dark
        }
    }

    /// An appearance-aware SwiftUI colour: AppKit resolves it against the
    /// view's effective appearance (light/dark, increased contrast), so it
    /// follows System Settings live without any environment plumbing.
    var color: Color {
        let token = self
        return Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [
                .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
            ])
            let isDark = match == .darkAqua || match == .accessibilityHighContrastDarkAqua
            let isHighContrast = match == .accessibilityHighContrastAqua
                || match == .accessibilityHighContrastDarkAqua
            return token.resolve(dark: isDark, highContrast: isHighContrast).nsColor
        })
    }
}
