// Reads the few characters just before the caret in the frontmost app, so
// smart spacing can decide whether a dictation needs a leading space.
//
// Read-only Accessibility queries on the focused element (the app already
// holds Accessibility permission for pasting). Every call has a short
// messaging timeout and the read gives up on the first timeout, so a hung app
// costs at most ~0.25 s and never blocks the paste. Any failure → `.unknown`.
// We never set AXEnhancedUserInterface / AXManualAccessibility on other apps.

import AppKit
import ApplicationServices

/// What is known about the text just before the insertion point.
enum InsertionContext: Equatable, Sendable {
    /// The text just before the caret (a few characters); "" = start of field.
    case known(String)
    /// A password field: never add anything, never remember what went in.
    case secure
    /// Nothing reliable could be read.
    case unknown
}

/// Where a dictation is about to go: the target process and its context.
struct InsertionTarget: Equatable, Sendable {
    var pid: pid_t?
    var context: InsertionContext
}

@MainActor
enum InsertionContextReader {
    /// UTF-16 units read before the caret: enough for the last character
    /// (even an emoji ZWJ sequence's tail) plus the one before a straight quote.
    static let lookBehind = 8
    /// Per-call AX messaging timeout.
    static let messagingTimeout: Float = 0.25
    /// Give up if the whole read has taken longer than this.
    static let budget: TimeInterval = 0.35
    /// A text value longer than this (UTF-16 units) is not fetched whole.
    static let maxValueLength = 200_000

    /// Terminal emulators expose the whole screen / scrollback as one text
    /// area whose reported caret need not be the prompt cursor, so their
    /// context is treated as unknown.
    static let terminalBundleIDs: Set<String> = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "com.mitchellh.ghostty",
        "dev.warp.Warp-Stable",
        "dev.warp.Warp",
        "net.kovidgoyal.kitty",
        "org.alacritty",
        "io.alacritty",
        "com.github.wez.wezterm",
    ]

    /// The frontmost app's insertion context. Never throws; `.unknown` on any failure.
    static func read() -> InsertionTarget {
        guard let app = NSWorkspace.shared.frontmostApplication else {
            return InsertionTarget(pid: nil, context: .unknown)
        }
        let pid = app.processIdentifier
        // Our own window: read the first responder directly instead of
        // AX-querying our own process from the main thread (it would wait on us).
        if pid == ProcessInfo.processInfo.processIdentifier {
            return InsertionTarget(pid: pid, context: readOwnFirstResponder())
        }
        if let id = app.bundleIdentifier, terminalBundleIDs.contains(id) {
            return InsertionTarget(pid: pid, context: .unknown)
        }
        guard AXIsProcessTrusted() else { return InsertionTarget(pid: pid, context: .unknown) }
        return InsertionTarget(pid: pid, context: readFocusedElement(expectedPID: pid))
    }

    // MARK: Accessibility

    /// The focused element's text before the caret, through AX.
    static func readFocusedElement(expectedPID: pid_t) -> InsertionContext {
        let started = Date()
        func overBudget() -> Bool { Date().timeIntervalSince(started) > budget }

        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, messagingTimeout)
        guard let focused = copyAttribute(system, kAXFocusedUIElementAttribute),
              CFGetTypeID(focused) == AXUIElementGetTypeID() else { return .unknown }
        let element = focused as! AXUIElement   // type checked above
        // Focus must be in the frontmost app (and never in our own process).
        var elementPID: pid_t = 0
        guard AXUIElementGetPid(element, &elementPID) == .success, elementPID == expectedPID
        else { return .unknown }
        AXUIElementSetMessagingTimeout(element, messagingTimeout)

        var subroleRef: CFTypeRef?
        let subroleError = AXUIElementCopyAttributeValue(
            element, kAXSubroleAttribute as CFString, &subroleRef)
        if subroleError == .cannotComplete || overBudget() { return .unknown }
        if let subrole = subroleRef as? String, subrole == (kAXSecureTextFieldSubrole as String) {
            return .secure
        }

        guard let rangeRef = copyAttribute(element, kAXSelectedTextRangeAttribute),
              CFGetTypeID(rangeRef) == AXValueGetTypeID() else { return .unknown }
        var selection = CFRange()
        guard AXValueGetValue(rangeRef as! AXValue, .cfRange, &selection),   // type checked above
              selection.location >= 0, selection.location != kCFNotFound
        else { return .unknown }
        let caret = selection.location
        if caret == 0 { return .known("") }
        if overBudget() { return .unknown }

        // Preferred: just the few characters before the caret.
        let start = max(0, caret - lookBehind)
        var wanted = CFRange(location: start, length: caret - start)
        if let rangeValue = AXValueCreate(.cfRange, &wanted) {
            var out: CFTypeRef?
            let err = AXUIElementCopyParameterizedAttributeValue(
                element, kAXStringForRangeParameterizedAttribute as CFString, rangeValue, &out)
            if err == .cannotComplete || overBudget() { return .unknown }
            if err == .success, let s = out as? String, !s.isEmpty {
                return .known(dropBrokenLead(s))
            }
        }

        // Fallback: the whole value, only when it is a string of sane length.
        if let countRef = copyAttribute(element, kAXNumberOfCharactersAttribute),
           let count = countRef as? Int, count > maxValueLength { return .unknown }
        if overBudget() { return .unknown }
        guard let value = copyAttribute(element, kAXValueAttribute) as? String else { return .unknown }
        let ns = value as NSString
        guard ns.length <= maxValueLength, caret <= ns.length else { return .unknown }
        return .known(tail(of: ns, endingAt: caret))
    }

    /// One attribute, or nil on any error (including a timeout).
    private static func copyAttribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var out: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &out) == .success else { return nil }
        return out
    }

    // MARK: Our own window

    /// The key window's first responder, when it is a text view (a SwiftUI /
    /// AppKit text field's field editor, or a text view).
    static func readOwnFirstResponder() -> InsertionContext {
        guard let textView = NSApp.keyWindow?.firstResponder as? NSTextView else { return .unknown }
        if textView.isFieldEditor, textView.delegate is NSSecureTextField { return .secure }
        let caret = textView.selectedRange().location
        let ns = textView.string as NSString
        guard caret != NSNotFound, caret <= ns.length else { return .unknown }
        return .known(tail(of: ns, endingAt: caret))
    }

    // MARK: Slicing

    /// Up to `lookBehind` UTF-16 units ending at `caret`, never starting in
    /// the middle of a surrogate pair.
    static func tail(of ns: NSString, endingAt caret: Int) -> String {
        guard caret > 0 else { return "" }
        var start = max(0, caret - lookBehind)
        if start > 0, UTF16.isTrailSurrogate(ns.character(at: start)) { start -= 1 }
        return ns.substring(with: NSRange(location: start, length: caret - start))
    }

    /// A range read by AX can begin with half a surrogate pair, which arrives
    /// as U+FFFD; drop it (only the end of the text matters).
    static func dropBrokenLead(_ s: String) -> String {
        guard s.first == "\u{FFFD}", s.count > 1 else { return s }
        return String(s.dropFirst())
    }
}
