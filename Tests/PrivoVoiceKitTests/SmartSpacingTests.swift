// Table-driven tests for SmartSpacing.leadingSeparator — one table per rule.

import XCTest
@testable import PrivoVoiceKit

final class SmartSpacingTests: XCTestCase {

    private struct Case {
        let text: String
        let before: String?
        let expected: String
        let note: String
    }

    private func check(_ cases: [Case], file: StaticString = #filePath, line: UInt = #line) {
        for c in cases {
            XCTAssertEqual(SmartSpacing.leadingSeparator(for: c.text, before: c.before), c.expected,
                           "\(c.note): before=\(String(reflecting: c.before)) text=\(String(reflecting: c.text))",
                           file: file, line: line)
        }
    }

    // Rule 1
    func testEmptyOrWhitespaceLedTextGetsNothing() {
        check([
            Case(text: "", before: "word", expected: "", note: "empty text"),
            Case(text: " already", before: "word", expected: "", note: "leading space"),
            Case(text: "\tindented", before: "word", expected: "", note: "leading tab"),
            Case(text: "\nnewline", before: "word", expected: "", note: "leading newline"),
            Case(text: "\nIntro.\n1. Item.", before: "word", expected: "", note: "list already separated"),
        ])
    }

    // Rule 2
    func testUnknownOrStartOfFieldGetsNothing() {
        check([
            Case(text: "Hello", before: nil, expected: "", note: "nothing known"),
            Case(text: "Hello", before: "", expected: "", note: "start of field"),
            Case(text: "Intro.\n1. Item.", before: "", expected: "", note: "list at start of field"),
        ])
    }

    // Rule 3
    func testAfterWhitespaceGetsNothing() {
        check([
            Case(text: "world", before: "Hello ", expected: "", note: "after a space"),
            Case(text: "world", before: "Hello\n", expected: "", note: "after a newline"),
            Case(text: "world", before: "Hello\t", expected: "", note: "after a tab"),
            Case(text: "world", before: "Hello\u{3000}", expected: "", note: "after an ideographic space"),
            Case(text: "Intro.\n1. Item.", before: "Notes:\n", expected: "", note: "list after a newline"),
        ])
    }

    // Rule 4
    func testAfterOpeningBracketOrQuoteGetsNothing() {
        check([
            Case(text: "see below", before: "note (", expected: "", note: "after ("),
            Case(text: "x", before: "a[", expected: "", note: "after ["),
            Case(text: "x", before: "a{", expected: "", note: "after {"),
            Case(text: "bonjour", before: "il dit «", expected: "", note: "after «"),
            Case(text: "hi", before: "she said “", expected: "", note: "after “"),
            Case(text: "hi", before: "she said ‘", expected: "", note: "after ‘"),
            Case(text: "Qué", before: "¿", expected: "", note: "after ¿"),
            Case(text: "Hola", before: "x ¡", expected: "", note: "after ¡"),
            Case(text: "注", before: "（", expected: "", note: "after fullwidth ("),
            Case(text: "hi", before: "said \"", expected: "", note: "straight \" after a space opens"),
            Case(text: "hi", before: "\"", expected: "", note: "straight \" at the start opens"),
            Case(text: "hi", before: "(\"", expected: "", note: "straight \" after ( opens"),
            Case(text: "hi", before: "said '", expected: "", note: "straight ' after a space opens"),
            Case(text: "and then", before: "said \"hi\"", expected: " ", note: "closing straight \""),
            Case(text: "and then", before: "the dogs'", expected: " ", note: "closing straight '"),
            Case(text: "and then", before: "(aside)", expected: " ", note: "after a closing bracket"),
        ])
    }

    // Rule 5
    func testAttachingPunctuationGetsNothing() {
        check([
            Case(text: ", and then", before: "first", expected: "", note: "starts with ,"),
            Case(text: ". Next", before: "end", expected: "", note: "starts with ."),
            Case(text: "!", before: "wow", expected: "", note: "starts with !"),
            Case(text: "?", before: "really", expected: "", note: "starts with ?"),
            Case(text: "; then", before: "a", expected: "", note: "starts with ;"),
            Case(text: ": list", before: "a", expected: "", note: "starts with :"),
            Case(text: ") done", before: "a", expected: "", note: "starts with )"),
            Case(text: "…", before: "a", expected: "", note: "starts with …"),
            Case(text: "% of it", before: "50", expected: "", note: "starts with %"),
            Case(text: "” he said", before: "a", expected: "", note: "starts with ”"),
            Case(text: "，然后", before: "word", expected: "", note: "fullwidth comma"),
            Case(text: "。", before: "word", expected: "", note: "ideographic full stop"),
            Case(text: "\"quoted\"", before: "word", expected: " ", note: "straight quote is ambiguous → space"),
        ])
    }

    // Rule 6
    func testUnspacedScriptsGetNothing() {
        check([
            Case(text: "我们走吧", before: "你好", expected: "", note: "Chinese after Chinese"),
            Case(text: "我们走吧", before: "Hello", expected: "", note: "Chinese after English"),
            Case(text: "and more", before: "你好", expected: "", note: "English after Chinese"),
            Case(text: "ありがとう", before: "すみません", expected: "", note: "Hiragana"),
            Case(text: "コーヒー", before: "word", expected: "", note: "Katakana"),
            Case(text: "word", before: "テスト", expected: "", note: "after Katakana"),
            Case(text: "次", before: "終わり。", expected: "", note: "after ideographic full stop"),
            Case(text: "ok", before: "１２３", expected: "", note: "after fullwidth digits"),
            Case(text: "ครับ", before: "สวัสดี", expected: "", note: "Thai"),
            Case(text: "ສະບາຍດີ", before: "word", expected: "", note: "Lao"),
            Case(text: "សួស្តី", before: "word", expected: "", note: "Khmer"),
            Case(text: "မင်္ဂလာပါ", before: "word", expected: "", note: "Myanmar"),
            Case(text: "감사합니다", before: "안녕하세요", expected: " ", note: "Korean uses spaces"),
            Case(text: "thanks", before: "안녕", expected: " ", note: "English after Korean"),
        ])
    }

    // Rule 7
    func testOtherwiseSpaceOrNewline() {
        check([
            Case(text: "and then we left", before: "We came", expected: " ", note: "mid-sentence English"),
            Case(text: "Next sentence.", before: "Done.", expected: " ", note: "after a full stop"),
            Case(text: "Hello", before: "great 🎉 ", expected: "", note: "emoji then space (rule 3)"),
            Case(text: "Hello", before: "party🎉", expected: " ", note: "after an emoji"),
            Case(text: "🎉 yay", before: "party", expected: " ", note: "text starts with an emoji"),
            Case(text: "Hello", before: "👍🏽", expected: " ", note: "after an emoji with skin tone"),
            Case(text: "Intro.\n1. First.\n2. Second.", before: "Prose.", expected: "\n",
                 note: "multi-line list starts on its own line"),
            Case(text: "Ça va", before: "Bonjour", expected: " ", note: "Latin with accents"),
            Case(text: "Привет", before: "Да", expected: " ", note: "Cyrillic"),
        ])
    }

    func testUnspacedScriptTable() {
        XCTAssertTrue(SmartSpacing.isUnspacedScript("中"))
        XCTAssertTrue(SmartSpacing.isUnspacedScript("あ"))
        XCTAssertTrue(SmartSpacing.isUnspacedScript("ア"))
        XCTAssertTrue(SmartSpacing.isUnspacedScript("ｱ"), "halfwidth katakana")
        XCTAssertTrue(SmartSpacing.isUnspacedScript("𠀀"), "CJK extension B")
        XCTAssertFalse(SmartSpacing.isUnspacedScript("한"))
        XCTAssertFalse(SmartSpacing.isUnspacedScript("ﾡ"), "halfwidth Hangul stays spaced")
        XCTAssertFalse(SmartSpacing.isUnspacedScript("a"))
        XCTAssertFalse(SmartSpacing.isUnspacedScript("🎉"))
    }
}
