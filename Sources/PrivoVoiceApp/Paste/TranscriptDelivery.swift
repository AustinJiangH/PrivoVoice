// Delivers a finished transcript with context-aware leading spacing: reads
// what is before the caret (or falls back to our memory of the last
// insertion), asks SmartSpacing for the separator, and pastes
// `separator + text`. Everything that stores or shows the transcript keeps
// the bare text.

import AppKit
import Carbon.HIToolbox
import os
import PrivoVoiceKit

@MainActor
final class TranscriptDelivery {
    static let shared = TranscriptDelivery()

    private static let log = Logger(subsystem: "com.privovoice.app", category: "spacing")
    private var memory = InsertionMemory()

    /// Decide the separator now (right before the pasteboard write) and paste.
    func deliver(_ text: String, keepInClipboard: Bool) {
        guard !text.isEmpty else { return }
        let target = InsertionContextReader.read()
        let now = Date()
        let before = memory.before(
            for: target, now: now,
            lastReturnKeyDown: HotkeyMonitor.lastReturnKeyDown.withLock { $0 },
            secureInputOn: IsSecureEventInputEnabled())
        let separator = SmartSpacing.leadingSeparator(for: text, before: before)
        memory.record(inserted: separator + text, into: target, at: now)
        Self.log.debug("""
            context \(Self.describe(target.context), privacy: .public), \
            separator \(separator.debugDescription, privacy: .public)
            """)
        Paster.deliver(text, separator: separator, keepInClipboard: keepInClipboard)
    }

    /// The kind of context only — never its text.
    private static func describe(_ c: InsertionContext) -> String {
        switch c {
        case .known(let s): s.isEmpty ? "start" : "known"
        case .secure: "secure"
        case .unknown: "unknown"
        }
    }
}
