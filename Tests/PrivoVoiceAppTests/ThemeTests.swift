// Contrast checks for the window theme (WCAG 2), in light, dark and both
// "Increase contrast" variants.

import XCTest
@testable import PrivoVoiceApp

final class ThemeTests: XCTestCase {

    private let appearances: [(name: String, dark: Bool, hc: Bool)] = [
        ("light", false, false), ("dark", true, false),
        ("light HC", false, true), ("dark HC", true, true),
    ]

    private func assertContrast(_ fg: Adaptive, on bg: Adaptive, atLeast ratio: Double,
                                _ label: String, file: StaticString = #filePath, line: UInt = #line) {
        for a in appearances {
            let back = bg.resolve(dark: a.dark, highContrast: a.hc)
                .flattened(on: Palette.surface.resolve(dark: a.dark, highContrast: a.hc))
            let fore = fg.resolve(dark: a.dark, highContrast: a.hc).flattened(on: back)
            let c = fore.contrast(with: back)
            XCTAssertGreaterThanOrEqual(c, ratio, "\(label) (\(a.name)): \(String(format: "%.2f", c)):1",
                                        file: file, line: line)
        }
    }

    func testBodyTextContrast() {
        for bg in [Palette.background, Palette.surface, Palette.sidebar] {
            assertContrast(Palette.text, on: bg, atLeast: 7, "text")
            assertContrast(Palette.navText, on: bg, atLeast: 4.5, "nav text")
            assertContrast(Palette.textMuted, on: bg, atLeast: 4.5, "muted text")
        }
        // Text on grey fills: chips, soft buttons, the selected sidebar row.
        for bg in [Palette.fillSecondary, Palette.hover] {
            assertContrast(Palette.textOnFill, on: bg, atLeast: 4.5, "text on fill")
            assertContrast(Palette.navText, on: bg, atLeast: 4.5, "nav text on selection")
        }
        // Muted grey on grey fills is ~4.3:1 (as in Studio), so views put
        // `textOnFill`, never `textMuted`, inside chips and pills.
    }

    func testAccentLabelAndInk() {
        // White on the accent button fill: ≥ 3:1 (WCAG non-text / UI), and
        // ≥ 4.5:1 with "Increase contrast".
        for a in appearances {
            let fill = Palette.accentFill.resolve(dark: a.dark, highContrast: a.hc)
            let label = Palette.onAccent.resolve(dark: a.dark, highContrast: a.hc)
            XCTAssertGreaterThanOrEqual(label.contrast(with: fill), a.hc ? 4.5 : 3,
                                        "label on accent fill (\(a.name))")
        }
        XCTAssertEqual(Palette.onAccent.light, RGB.white, "Studio's white label on green")
        assertContrast(Palette.accentText, on: Palette.surface, atLeast: 4.5, "accent text")
        assertContrast(Palette.onAction, on: Palette.actionFill, atLeast: 4.5, "label on action")
    }

    func testToneChipInk() {
        for tone in [Palette.accent, Palette.warning, Palette.danger, Palette.info] {
            let ink = Palette.chipInk(tone)
            for a in appearances {
                let surface = Palette.surface.resolve(dark: a.dark, highContrast: a.hc)
                let chip = tone.resolve(dark: a.dark, highContrast: a.hc).over(surface, amount: Palette.tintAmount)
                let c = ink.resolve(dark: a.dark, highContrast: a.hc).contrast(with: chip)
                XCTAssertGreaterThanOrEqual(c, 4.5, "chip ink (\(a.name)): \(c)")
                // Also readable straight on the surface (labels outside a chip).
                XCTAssertGreaterThanOrEqual(ink.resolve(dark: a.dark, highContrast: a.hc).contrast(with: surface), 4.5)
            }
        }
    }

    func testNonTextContrast() {
        // Idle icons and status dots: WCAG non-text contrast (3:1).
        for bg in [Palette.surface, Palette.sidebar] {
            assertContrast(Palette.iconIdle, on: bg, atLeast: 3, "idle icon")
        }
    }

    func testStudioPaletteValues() {
        // The default tokens are Unsloth Studio's (studio/frontend/src/index.css).
        XCTAssertEqual(Palette.accentRGB, RGB(0x17B88B))
        XCTAssertEqual(Palette.background.light, RGB(0xFEFEFD))
        XCTAssertEqual(Palette.background.dark, RGB(0x181818))
        XCTAssertEqual(Palette.surface.dark, RGB(0x272727))
        XCTAssertEqual(Palette.border.light, RGB(0xE5E5E5))
        XCTAssertEqual(Palette.danger.light, RGB(0xCE4035))
    }

    func testHeadingFontLoads() {
        // The bundled Figtree is found next to the test bundle, as in the app.
        XCTAssertTrue(FigtreeFont.isAvailable)
        XCTAssertNotNil(FigtreeFont.font(size: 14, weight: .medium))
    }
}
