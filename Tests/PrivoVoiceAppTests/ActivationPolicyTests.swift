// Which windows keep the app a regular (menu bar + Dock) app: only the main
// window, never the HUD panels or other windows.

import AppKit
import XCTest
@testable import PrivoVoiceApp

@MainActor
final class ActivationPolicyTests: XCTestCase {
    func testOnlyTheMainWindowCounts() {
        let main = NSWindow(contentRect: .init(x: 0, y: 0, width: 10, height: 10),
                            styleMask: [.titled], backing: .buffered, defer: true)
        main.identifier = NSUserInterfaceItemIdentifier(WindowID.main)
        XCTAssertTrue(ActivationPolicyController.isMainWindow(main))

        // SwiftUI suffixes the scene id on some versions.
        main.identifier = NSUserInterfaceItemIdentifier("\(WindowID.main)-AppWindow-1")
        XCTAssertTrue(ActivationPolicyController.isMainWindow(main))

        let other = NSWindow(contentRect: .init(x: 0, y: 0, width: 10, height: 10),
                             styleMask: [.titled], backing: .buffered, defer: true)
        XCTAssertFalse(ActivationPolicyController.isMainWindow(other))

        // A HUD-style panel never counts, even with the main id.
        let panel = NSPanel(contentRect: .init(x: 0, y: 0, width: 10, height: 10),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        XCTAssertFalse(ActivationPolicyController.isMainWindow(panel))
        panel.identifier = NSUserInterfaceItemIdentifier(WindowID.main)
        XCTAssertFalse(ActivationPolicyController.isMainWindow(panel))
    }
}
