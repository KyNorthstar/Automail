import Testing

import AutomailCore



/// Protects the promises of ``TextSanitizer`` against text that a sender controls.
struct TextSanitizerTests {
    
    /// A sanitizer with the default limit of the configuration.
    private let sanitizer = TextSanitizer(maximumLength: 200)
    
    
    @Test(arguments: [
        ("   \n\n  dbrand  \r\n  Robot camo \n is back   ", "dbrand Robot camo is back"),
        ("a\tb\u{0B}c\u{0C}d", "a b c d"),
        ("a\u{85}b\u{2028}c\u{2029}d", "a b c d"),
        ("a\u{A0}\u{2003}\u{3000}b", "a b"),
        (" \r\n\t ", ""),
        ("", ""),
    ])
    func whiteSpaceBecomesSingleSpaces(input: String, expected: String) {
        #expect(expected == sanitizer.sanitizing(input))
    }
    
    
    @Test(arguments: [
        ("\u{1B}[31mred", "[31mred"),
        ("a\u{0}b\u{7}c\u{7F}d\u{9B}e", "abcde"),
        ("invoice\u{202E}fdp.exe", "invoicefdp.exe"),
        ("\u{2066}a\u{2069}\u{200E}b\u{200F}", "ab"),
        ("pass\u{200B}wo\u{AD}rd re\u{2060}set\u{FEFF}", "password reset"),
        ("co\u{200C}de co\u{200D}de co\u{34F}de co\u{FE0F}de", "code code code code"),
        ("1\u{200D}2 a\u{3164}b", "12 ab"),
        ("hi\u{E0041}\u{E0042}", "hi"),
        ("a \u{200B} b", "a b"),
        ("\u{200D}😀\u{200D}", "😀"),
        ("1\u{FE0F}2\u{FE0E}3", "123"),
        ("#\u{FE0F}*\u{FE0E}x", "#*x"),
        ("9\u{FE0F}", "9"),
    ])
    func hiddenScalarsAreRemoved(input: String, expected: String) {
        #expect(Array(expected.unicodeScalars) == Array(sanitizer.sanitizing(input).unicodeScalars))
    }
    
    
    @Test(arguments: [
        "🚨🔥 BUY NOW! 🤩 75% off",
        "👩‍💻 👨🏽‍🚒 🏳️‍🌈 🏴‍☠️",
        "1️⃣ ❤️ ✈︎",
        "🏴󠁧󠁢󠁳󠁣󠁴󠁿 🇰🇷",
        "면접 시간 안내",
        "Señor Müller: cafe\u{301}",
        "#\u{FE0F}\u{20E3} *\u{FE0F}\u{20E3} 0\u{20E3}",
        "©\u{FE0F} ®\u{FE0F} ™\u{FE0F}",
    ])
    func visibleTextDoesNotChange(input: String) {
        #expect(Array(input.unicodeScalars) == Array(sanitizer.sanitizing(input).unicodeScalars))
    }
    
    
    @Test(arguments: [
        (5, "abcde", "abcde"),
        (5, "abcdef", "abcd…"),
        (5, "abc def", "abc…"),
        (3, "👩‍💻👩‍💻👩‍💻👩‍💻", "👩‍💻👩‍💻…"),
        (1, "ab", "…"),
        (0, "ab", "…"),
    ])
    func longTextIsCut(limit: UInt, input: String, expected: String) {
        #expect(expected == TextSanitizer(maximumLength: limit).sanitizing(input))
    }
    
    
    @Test
    func oneCharacterCannotHoldUnlimitedMarks() {
        let input = "a" + String(repeating: "\u{301}", count: 10_000)
        
        #expect(32 == sanitizer.sanitizing(input).unicodeScalars.count)
    }
    
    
    @Test(arguments: [
        "  a \u{202E}\n b  ",
        "👩\u{200D}\u{200B}💻",
        String(repeating: "word ", count: 100),
    ])
    func secondPassChangesNothing(input: String) {
        let once = sanitizer.sanitizing(input)
        
        #expect(once == sanitizer.sanitizing(once))
    }
}
