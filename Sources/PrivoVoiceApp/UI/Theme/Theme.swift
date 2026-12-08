// The main window's design tokens, in the manner of Unsloth Studio's light and
// dark themes (calm, flat, opaque; white sidebar and cards on a warm off-white
// page; hairline borders; neutral grey washes; brand green only on primary
// actions, toggles, checks and progress). Values come from Studio's published
// theme (studio/frontend/src/index.css) and match Voxtine's SwiftUI
// translation; only the look is borrowed — no code, fonts or assets.
//
// Views use `Theme.*` (colours, type, radii, spacing) and the components in
// `ThemeComponents.swift`; no colour literals in views. Every colour adapts to
// light/dark and to "Increase contrast" on its own (see `Adaptive.color`).
// The HUD has its own palette (`HUDTheme`) and is unaffected by this file.

import SwiftUI

/// Raw token values, per appearance. Tests read these for contrast checks;
/// views read the resolved colours on `Theme`.
enum Palette {
    // Surfaces
    static let background = Adaptive(RGB(0xFEFEFD), RGB(0x181818))
    static let sidebar = Adaptive(RGB(0xFFFFFF), RGB(0x272727))
    static let surface = Adaptive(RGB(0xFFFFFF), RGB(0x272727))
    /// Grey fill for soft buttons and neutral chips (Studio `--secondary`).
    static let fillSecondary = Adaptive(RGB(0xF2F2F2), RGB(0x303030))
    /// Filled inputs (Studio `--panel-input-surface`).
    static let fillInput = Adaptive(RGB(0xF5F5F5), RGB.white.opacity(0.07))
    /// Hover / selected-row wash (Studio `--accent`, a neutral grey).
    static let hover = Adaptive(RGB(0xECECEC), RGB(0x3A3A3A))
    /// The strong neutral ("black") button and its label.
    static let actionFill = Adaptive(RGB(0x1A1C1F), RGB(0xFCFCFC))
    static let onAction = Adaptive(RGB(0xFFFFFF), RGB(0x181818))

    // Text and lines
    static let text = Adaptive(RGB(0x0F1114), RGB(0xFCFCFC))
    /// Text on grey fills (chips, soft buttons) — Studio `--secondary-foreground`.
    static let textOnFill = Adaptive(RGB(0x262626), RGB(0xFCFCFC))
    static let textMuted = Adaptive(RGB(0x737373), RGB(0xB0B0B0),
                                    highContrast: (RGB(0x575757), RGB(0xD4D4D4)))
    static let navText = Adaptive(RGB(0x383835), RGB(0xFCFCFC))
    static let iconIdle = Adaptive(RGB(0x8F8F8F), RGB(0x767676),
                                   highContrast: (RGB(0x666666), RGB(0xB8B8B8)))
    static let border = Adaptive(RGB(0xE5E5E5), RGB(0x3A3A3A),
                                 highContrast: (RGB(0xA8A8A8), RGB(0x767676)))
    static let sidebarBorder = Adaptive(RGB(0xF2F2F2), RGB(0x3A3A3A),
                                        highContrast: (RGB(0xA8A8A8), RGB(0x767676)))

    // Brand + status
    static let accentRGB = RGB(0x17B88B)
    static let accent = Adaptive(accentRGB)
    /// Label on an accent fill. Studio uses white; near-black is used here
    /// because white on #17B88B is only 2.5:1 (near-black is 7.4:1).
    static let onAccent = Adaptive(RGB(0x0F1114))
    /// Green as text or a thin glyph on a surface, darkened only as far as
    /// needed to read (4.5:1).
    static let accentText = Adaptive(
        accentRGB.ink(on: surface.light, toward: text.light),
        accentRGB.ink(on: surface.dark, toward: text.dark))
    static let success = Adaptive(accentRGB)
    static let warning = Adaptive(RGB(0xC99D00), RGB(0xFFD60A))
    static let danger = Adaptive(RGB(0xCE4035), RGB(0xED716A))
    /// Studio has no "info" token; its chart-3 teal stands in.
    static let info = Adaptive(RGB(0x00B5B9), RGB(0x00C8CC))

    /// Studio's five chart colours (chart-1 is the brand green).
    static let charts: [Adaptive] = [
        Adaptive(RGB(0x17B88B), RGB(0x37CA9A)),
        Adaptive(RGB(0x72B055), RGB(0x83C266)),
        Adaptive(RGB(0x00B5B9), RGB(0x00C8CC)),
        Adaptive(RGB(0xCE7FAA), RGB(0xE58EBD)),
        Adaptive(RGB(0xCBA960), RGB(0xE1B75C)),
    ]

    /// Opacity of a tone's chip / callout fill over the surface.
    static let tintAmount = 0.12

    /// A tone's text colour on its own tinted chip, ≥ 4.5:1 in every appearance.
    static func chipInk(_ tone: Adaptive) -> Adaptive {
        func ink(dark: Bool, hc: Bool) -> RGB {
            let base = tone.resolve(dark: dark, highContrast: hc)
            let chip = base.over(surface.resolve(dark: dark, highContrast: hc), amount: tintAmount)
            return base.ink(on: chip, toward: text.resolve(dark: dark, highContrast: hc))
        }
        return Adaptive(ink(dark: false, hc: false), ink(dark: true, hc: false),
                        highContrast: (ink(dark: false, hc: true), ink(dark: true, hc: true)))
    }
}

enum Theme {
    // MARK: Colours

    static let background = Palette.background.color
    static let sidebar = Palette.sidebar.color
    static let surface = Palette.surface.color
    static let fillSecondary = Palette.fillSecondary.color
    static let fillInput = Palette.fillInput.color
    static let hover = Palette.hover.color
    static let actionFill = Palette.actionFill.color
    static let onAction = Palette.onAction.color

    static let text = Palette.text.color
    static let textOnFill = Palette.textOnFill.color
    static let textMuted = Palette.textMuted.color
    static let navText = Palette.navText.color
    static let iconIdle = Palette.iconIdle.color
    static let border = Palette.border.color
    static let sidebarBorder = Palette.sidebarBorder.color

    static let accent = Palette.accent.color
    static let onAccent = Palette.onAccent.color
    static let accentText = Palette.accentText.color
    static let success = Palette.success.color
    static let warning = Palette.warning.color
    static let danger = Palette.danger.color
    static let info = Palette.info.color

    static let chart1 = Palette.charts[0].color
    static let chart2 = Palette.charts[1].color
    static let chart3 = Palette.charts[2].color
    static let chart4 = Palette.charts[3].color
    static let chart5 = Palette.charts[4].color

    // MARK: Shape

    /// Corner radii (pt): 8 / 12 / 16 / 20 / 24 as in Studio, plus 6 for key
    /// caps and 10 for rows and buttons (Voxtine's translation).
    enum Radius {
        static let xs: CGFloat = 6
        static let sm: CGFloat = 8
        static let row: CGFloat = 10
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 20
        static let xxl: CGFloat = 24
    }

    /// 4-pt spacing grid.
    enum Space {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 20
        static let xxl: CGFloat = 24
        static let page: CGFloat = 28
    }

    /// Hairline width for borders and dividers.
    static let hairline: CGFloat = 1
    /// Fixed sidebar width.
    static let sidebarWidth: CGFloat = 216
    /// Settings and onboarding content column width.
    static let readableWidth: CGFloat = 720

    /// Ease-out, no springs (Studio: 100 / 150 / 200 ms, cubic-bezier(.215,.61,.355,1)).
    enum Motion {
        static let fast = Animation.timingCurve(0.215, 0.61, 0.355, 1, duration: 0.1)
        static let base = Animation.timingCurve(0.215, 0.61, 0.355, 1, duration: 0.15)
        static let slow = Animation.timingCurve(0.215, 0.61, 0.355, 1, duration: 0.2)
    }
}

/// Type roles. All system fonts: Studio's body font on macOS is the system font;
/// its heading font (Hellix) is commercial, so headings use SF Pro at heavier
/// weights. Built on text styles so sizes follow the system where macOS does.
enum Typeface {
    /// Large hero line (Dashboard equivalence, onboarding titles).
    static let display = Font.system(size: 30, weight: .semibold)
    /// Page titles ("Dashboard", "Models", "Settings").
    static let pageTitle = Font.title.weight(.semibold)
    /// Section titles inside a page (use-case groups).
    static let sectionTitle = Font.title3.weight(.semibold)
    /// Card and settings-group titles.
    static let cardTitle = Font.headline.weight(.semibold)
    /// App name in the sidebar.
    static let brand = Font.title3.weight(.semibold)
    /// Sidebar navigation labels.
    static let nav = Font.body
    static let navSelected = Font.body.weight(.medium)
    static let body = Font.body
    static let callout = Font.callout
    static let caption = Font.caption
    /// Small muted label above a group ("Navigate", settings group titles).
    static let sectionLabel = Font.subheadline.weight(.medium)
    /// Chip / badge text.
    static let chip = Font.caption.weight(.medium)
    /// Big numbers on the Dashboard.
    static let statLarge = Font.system(size: 40, weight: .semibold).monospacedDigit()
    static let statSmall = Font.system(size: 24, weight: .semibold).monospacedDigit()
    /// Tabular digits for counters and percentages.
    static let metric = Font.caption.weight(.medium).monospacedDigit()
    /// Ids, paths, parameter counts, key caps.
    static let mono = Font.caption.monospaced()
}
