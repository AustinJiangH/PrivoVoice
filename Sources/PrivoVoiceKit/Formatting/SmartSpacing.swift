// Context-aware spacing between a dictation and the text already in the field.
//
// Decided at insertion time from two things: the few characters just before
// the insertion point (read by the app layer, may be unknown) and the text
// being inserted. Pure and table-driven so every rule is unit-tested; when in
// doubt the rule adds a space (the historical behaviour).

import Foundation

public enum SmartSpacing {
    /// What to put between the existing text and `text`: "", " " or "\n".
    ///
    /// - Parameters:
    ///   - text: the transcript about to be inserted (bare, already trimmed).
    ///   - before: the text just before the insertion point. `""` means the
    ///     start of the field; `nil` means nothing is known.
    ///
    /// Rules, first match wins:
    /// 1. `text` is empty or already starts with whitespace → "".
    /// 2. `before` is unknown or empty (start of field) → "".
    /// 3. `before` ends in whitespace or a newline → "".
    /// 4. `before` ends in an opening bracket or opening quote → "".
    /// 5. `text` starts with punctuation that attaches to the previous word → "".
    /// 6. Either side of the join is a script written without spaces between
    ///    words (Chinese, Japanese, Thai, Lao, Khmer, Myanmar) → "".
    /// 7. Otherwise " ", or "\n" when `text` is multi-line (a formatted list
    ///    starts on its own line).
    public static func leadingSeparator(for text: String, before: String?) -> String {
        guard let first = text.first, !first.isWhitespace else { return "" }       // 1
        guard let before, let last = before.last else { return "" }                // 2
        if last.isWhitespace { return "" }                                         // 3
        if opensGroup(before) { return "" }                                        // 4
        if attachesToPrevious(first) { return "" }                                 // 5
        if isUnspacedScript(last) || isUnspacedScript(first) { return "" }         // 6
        return text.contains(where: \.isNewline) ? "\n" : " "                      // 7
    }

    // MARK: Tables

    /// Opening brackets and quotes; text typed right after one hugs it.
    /// ASCII, Latin quotes (incl. low-9 „ ‚ and Spanish ¿ ¡), and the
    /// fullwidth / CJK brackets.
    private static let openers: Set<Character> = [
        "(", "[", "{", "«", "‹", "“", "‘", "„", "‚", "¿", "¡",
        "（", "［", "｛", "「", "『", "【", "〔", "〈", "《", "〖", "｢",
    ]

    /// Punctuation that attaches to the word before it, so the inserted text
    /// must not start with a space: ASCII / Latin, then the CJK and fullwidth
    /// forms. Straight quotes are deliberately absent (ambiguous → space).
    private static let attachers: Set<Character> = [
        ".", ",", "!", "?", ";", ":", ")", "]", "}", "»", "›", "”", "’", "…", "%",
        "。", "，", "、", "！", "？", "；", "：", "）", "］", "｝", "」", "』", "】",
        "〕", "〉", "》", "〗", "％", "．", "｡", "､", "｣",
    ]

    /// Does `before` end in something that opens a group? A straight `"` or
    /// `'` only counts as opening when what precedes it is whitespace, an
    /// opening bracket, or nothing (`He said "` opens; `word"` closes).
    private static func opensGroup(_ before: String) -> Bool {
        guard let last = before.last else { return false }
        if openers.contains(last) { return true }
        guard last == "\"" || last == "'" else { return false }
        let rest = before.dropLast()
        guard let prior = rest.last else { return true }
        return prior.isWhitespace || openers.contains(prior)
    }

    private static func attachesToPrevious(_ c: Character) -> Bool {
        attachers.contains(c)
    }

    /// Unicode ranges of scripts written without spaces between words.
    /// Korean (Hangul) is NOT here: it uses spaces, so it follows the normal rule.
    private static let unspacedRanges: [ClosedRange<UInt32>] = [
        0x0E00...0x0E7F,     // Thai
        0x0E80...0x0EFF,     // Lao
        0x1000...0x109F,     // Myanmar
        0x1780...0x17FF,     // Khmer
        0x19E0...0x19FF,     // Khmer symbols
        0x2E80...0x2FDF,     // CJK radicals, Kangxi radicals
        0x3000...0x303F,     // CJK symbols and punctuation (incl. ideographic space)
        0x3040...0x309F,     // Hiragana
        0x30A0...0x30FF,     // Katakana
        0x3100...0x312F,     // Bopomofo
        0x31F0...0x31FF,     // Katakana phonetic extensions
        0x3400...0x4DBF,     // CJK unified ideographs extension A
        0x4E00...0x9FFF,     // CJK unified ideographs
        0xA9E0...0xA9FF,     // Myanmar extended-B
        0xAA60...0xAA7F,     // Myanmar extended-A
        0xF900...0xFAFF,     // CJK compatibility ideographs
        0xFF00...0xFF9F,     // Fullwidth forms + halfwidth katakana
        0xFFE0...0xFFEF,     // Fullwidth signs (the halfwidth Hangul in between is excluded)
        0x1B000...0x1B16F,   // Kana supplement / extended
        0x20000...0x3FFFF,   // CJK extensions B and later
    ]

    /// Judged by the character's first scalar (a base letter; combining
    /// marks and emoji modifiers come after it).
    static func isUnspacedScript(_ c: Character) -> Bool {
        guard let v = c.unicodeScalars.first?.value else { return false }
        return unspacedRanges.contains { $0.contains(v) }
    }
}
