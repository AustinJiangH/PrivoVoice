// Our own memory of the last insertion, used when the target's text can't be
// read (many Electron apps, web pages, terminals): a second dictation into the
// same app shortly after the first continues with a space, as if we had read
// the text we just pasted.
//
// Pure value type: the AX result, the clock and the Return/Enter signal are
// injected, so the decision is unit-tested without Accessibility.

import Foundation

struct InsertionMemory {
    struct Entry: Equatable {
        var pid: pid_t
        /// The last few characters we inserted.
        var tail: String
        var at: Date
    }

    /// How long a previous insertion stays a trustworthy guess.
    static let window: TimeInterval = 5 * 60
    /// Characters of the inserted text remembered (enough for SmartSpacing).
    static let tailLength = 8

    private(set) var last: Entry?

    /// The `before` to hand to `SmartSpacing.leadingSeparator`.
    ///
    /// - A known context is used as read.
    /// - A password field → nil (nothing is added).
    /// - Unknown → the tail of our previous insertion, but only when it went to
    ///   the same process, at most `window` ago, no Return/Enter key-down has
    ///   been seen since, and secure input isn't on (it hides Return from us).
    ///   Otherwise nil, so nothing is added.
    func before(for target: InsertionTarget, now: Date,
                lastReturnKeyDown: Date?, secureInputOn: Bool) -> String? {
        switch target.context {
        case .known(let text):
            return text
        case .secure:
            return nil
        case .unknown:
            guard let last, let pid = target.pid, pid == last.pid, !secureInputOn else { return nil }
            let age = now.timeIntervalSince(last.at)
            guard age >= 0, age <= Self.window else { return nil }
            if let returned = lastReturnKeyDown, returned >= last.at { return nil }
            return last.tail
        }
    }

    /// Remember what was just inserted (separator + text) into `target`.
    /// Password fields and targets without a process are forgotten instead.
    mutating func record(inserted: String, into target: InsertionTarget, at now: Date) {
        guard let pid = target.pid, target.context != .secure, !inserted.isEmpty else {
            last = nil
            return
        }
        last = Entry(pid: pid, tail: String(inserted.suffix(Self.tailLength)), at: now)
    }
}
