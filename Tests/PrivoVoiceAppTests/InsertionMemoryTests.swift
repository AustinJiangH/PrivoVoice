// The "which `before` to use" decision for smart spacing, without
// Accessibility: the AX result, clock and Return/Enter signal are injected.
// Plus the reader's pure slicing helpers.

import XCTest
import PrivoVoiceKit
@testable import PrivoVoiceApp

final class InsertionMemoryTests: XCTestCase {
    private let t0 = Date(timeIntervalSinceReferenceDate: 1_000_000)
    private let app: pid_t = 4242
    private let other: pid_t = 777

    private func unknown(_ pid: pid_t?) -> InsertionTarget { InsertionTarget(pid: pid, context: .unknown) }

    /// A memory that inserted `inserted` into `app` at `t0`.
    private func remembered(_ inserted: String = " we came") -> InsertionMemory {
        var m = InsertionMemory()
        m.record(inserted: inserted, into: unknown(app), at: t0)
        return m
    }

    func testKnownContextIsUsedAsRead() {
        let m = remembered()
        let target = InsertionTarget(pid: app, context: .known("Hello "))
        XCTAssertEqual(m.before(for: target, now: t0 + 1, lastReturnKeyDown: nil, secureInputOn: false), "Hello ")
        let start = InsertionTarget(pid: app, context: .known(""))
        XCTAssertEqual(m.before(for: start, now: t0 + 1, lastReturnKeyDown: nil, secureInputOn: false), "")
    }

    func testSecureFieldAddsNothingAndIsForgotten() {
        var m = remembered()
        let secure = InsertionTarget(pid: app, context: .secure)
        XCTAssertNil(m.before(for: secure, now: t0 + 1, lastReturnKeyDown: nil, secureInputOn: false))
        m.record(inserted: "hunter2", into: secure, at: t0 + 1)
        XCTAssertNil(m.last, "nothing typed into a password field is remembered")
    }

    func testUnknownWithNoHistoryIsNil() {
        XCTAssertNil(InsertionMemory().before(for: unknown(app), now: t0, lastReturnKeyDown: nil,
                                              secureInputOn: false))
    }

    func testUnknownContinuesInSameAppWithinWindow() {
        let m = remembered()
        let before = m.before(for: unknown(app), now: t0 + 60, lastReturnKeyDown: nil, secureInputOn: false)
        XCTAssertEqual(before, " we came")
        XCTAssertEqual(SmartSpacing.leadingSeparator(for: "and went", before: before), " ")
        // Exactly at the edge of the window still counts.
        XCTAssertNotNil(m.before(for: unknown(app), now: t0 + InsertionMemory.window,
                                 lastReturnKeyDown: nil, secureInputOn: false))
    }

    func testUnknownAfterCJKContinuesWithoutSpace() {
        let m = remembered("我们走吧")
        let before = m.before(for: unknown(app), now: t0 + 5, lastReturnKeyDown: nil, secureInputOn: false)
        XCTAssertEqual(SmartSpacing.leadingSeparator(for: "然后", before: before), "")
    }

    func testDifferentAppIsNil() {
        XCTAssertNil(remembered().before(for: unknown(other), now: t0 + 5, lastReturnKeyDown: nil,
                                         secureInputOn: false))
        XCTAssertNil(remembered().before(for: unknown(nil), now: t0 + 5, lastReturnKeyDown: nil,
                                         secureInputOn: false))
    }

    func testTooOldIsNil() {
        XCTAssertNil(remembered().before(for: unknown(app), now: t0 + InsertionMemory.window + 1,
                                         lastReturnKeyDown: nil, secureInputOn: false))
    }

    func testClockGoingBackwardsIsNil() {
        XCTAssertNil(remembered().before(for: unknown(app), now: t0 - 10, lastReturnKeyDown: nil,
                                         secureInputOn: false))
    }

    func testReturnSinceLastInsertionIsNil() {
        let m = remembered()
        XCTAssertNil(m.before(for: unknown(app), now: t0 + 30, lastReturnKeyDown: t0 + 10,
                              secureInputOn: false))
        // A Return from before the last insertion doesn't matter.
        XCTAssertEqual(m.before(for: unknown(app), now: t0 + 30, lastReturnKeyDown: t0 - 10,
                                secureInputOn: false), " we came")
    }

    func testSecureInputOnIsNil() {
        // Secure input hides Return from the tap, so the memory can't be trusted.
        XCTAssertNil(remembered().before(for: unknown(app), now: t0 + 5, lastReturnKeyDown: nil,
                                         secureInputOn: true))
    }

    func testRecordKeepsOnlyTheTail() {
        var m = InsertionMemory()
        m.record(inserted: " a fairly long sentence here", into: unknown(app), at: t0)
        XCTAssertEqual(m.last?.tail, "nce here")
        XCTAssertEqual(m.last?.pid, app)
        m.record(inserted: "x", into: unknown(nil), at: t0)
        XCTAssertNil(m.last)
    }

    // MARK: Reader slicing

    @MainActor
    func testTailSlicesBeforeCaretWithoutSplittingSurrogates() {
        let ns = "Hello, world" as NSString
        XCTAssertEqual(InsertionContextReader.tail(of: ns, endingAt: 0), "")
        XCTAssertEqual(InsertionContextReader.tail(of: ns, endingAt: 5), "Hello")
        XCTAssertEqual(InsertionContextReader.tail(of: ns, endingAt: ns.length), "o, world")
        // "a🎉bcdefgh": the 8-unit window would start on the 🎉's trail surrogate.
        let emoji = "a🎉bcdefgh" as NSString   // a(1) 🎉(2) bcdefgh(7) = 10 units
        XCTAssertEqual(InsertionContextReader.tail(of: emoji, endingAt: emoji.length), "🎉bcdefgh")
    }

    @MainActor
    func testDropBrokenLead() {
        XCTAssertEqual(InsertionContextReader.dropBrokenLead("\u{FFFD}abc"), "abc")
        XCTAssertEqual(InsertionContextReader.dropBrokenLead("abc"), "abc")
        XCTAssertEqual(InsertionContextReader.dropBrokenLead("\u{FFFD}"), "\u{FFFD}", "never turns into start-of-field")
    }

    @MainActor
    func testTerminalsAreListed() {
        for id in ["com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty",
                   "dev.warp.Warp-Stable", "net.kovidgoyal.kitty", "org.alacritty",
                   "com.github.wez.wezterm"] {
            XCTAssertTrue(InsertionContextReader.terminalBundleIDs.contains(id), id)
        }
    }
}
