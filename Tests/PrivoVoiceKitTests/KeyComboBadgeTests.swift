// Unit tests for KeyCombo badge decomposition — pure/Foundation-only, no
// controller lifecycle or AppKit. (The old auto-spacing helper's tests moved
// to SmartSpacingTests.)

import XCTest
@testable import PrivoVoiceKit

final class KeyComboBadgeTests: XCTestCase {

    // MARK: KeyCombo.badgeComponents

    func testBadgeComponentsFunctionOnly() {
        let combo = KeyCombo(keyCode: nil, modifiers: [.function])
        XCTAssertEqual(combo.badgeComponents, ["fn"])
    }

    func testBadgeComponentsOptionSpace() {
        let combo = KeyCombo(keyCode: 49, keyLabel: "Space", modifiers: [.option])
        XCTAssertEqual(combo.badgeComponents, ["⌥", "Space"])
    }

    func testBadgeComponentsControlM() {
        let combo = KeyCombo(keyCode: 46, keyLabel: "M", modifiers: [.control])
        XCTAssertEqual(combo.badgeComponents, ["⌃", "M"])
    }

    func testBadgeComponentsEmpty() {
        let combo = KeyCombo(keyCode: nil, modifiers: [])
        XCTAssertEqual(combo.badgeComponents, [])
    }

    func testBadgeComponentsCanonicalOrder() {
        // fn, ⌃, ⌥, ⇧, ⌘ then key label — regardless of insertion order.
        let combo = KeyCombo(
            keyCode: 49, keyLabel: "Space",
            modifiers: [.command, .shift, .option, .control, .function])
        XCTAssertEqual(combo.badgeComponents, ["fn", "⌃", "⌥", "⇧", "⌘", "Space"])
    }
}
