//
//  TextSanitizer.swift
//  Automail
//
//  Created by Ky directing Claude Sonnet 5.5 on 2026-12-08.
//



/// Makes text from an email safe to show, copy, and examine.
///
/// A sender controls the subject, the name, and the address of an email.
/// That text can contain line breaks, terminal control codes, invisible characters, or text-direction overrides.
/// Sanitize all such text before other code reads it.
/// For example, a filter for secrets cannot find a word that contains invisible characters.
///
/// Decode the header encoding before you use this type.
///
/// ```swift
/// let sanitizer = TextSanitizer(maximumLength: 200)
/// sanitizer.sanitizing("  New\r\ndrop ")  // "New drop"
/// ```
public struct TextSanitizer: Sendable {
    
    /// The largest number of characters in a result, which includes the `…` that shows a cut.
    private let maximumLength: UInt
    
    
    /// Creates a sanitizer with the given output length limit
    ///
    /// - Parameter maximumLength: The limit for each sanitized result. Must be at least `1`
    public init(maximumLength: UInt) {
        self.maximumLength = max(1, maximumLength)
    }
    
    
    /// Gives a one-line copy of the text without hidden content.
    ///
    /// Each run of white space becomes one space, and the result has no space at its start or end.
    /// Emoji and letters with accents stay.
    /// The result removes zero-width non-joiners, which can change the shape of some scripts (e.g. Persian).
    public func sanitizing(_ text: String) -> String {
        let singleLine = text.unicodeScalars
            .removingHiddenScalars()
            .split(separator: " ")
            .map { String(String.UnicodeScalarView($0)) }
            .joined(separator: " ")
        
        return truncated(singleLine.map(\.limitingScalarCount).joined())
    }
    
    
    /// Keeps a hostile sender from filling the list with one very long value.
    private func truncated(_ text: String) -> String {
        if text.count <= maximumLength {
            return text
        }
        
        let start = text.prefix(.init(maximumLength - 1))
        let trimmedStart = " " == start.last ? start.dropLast() : start
        return String(trimmedStart) + "…"
    }
}



// MARK: - Characters

private extension Character {
    
    /// The largest number of Unicode scalars in one character.
    ///
    /// Without this limit, one visible character can hold thousands of combining marks.
    static let maximumScalarCount = 32
    
    
    /// This character without the scalars after ``maximumScalarCount``.
    var limitingScalarCount: String {
        String(String.UnicodeScalarView(unicodeScalars.prefix(Self.maximumScalarCount)))
    }
}



// MARK: - Unicode scalars

private extension String.UnicodeScalarView {
    
    /// Changes each white space scalar to a plain space, and removes control and invisible scalars.
    ///
    /// Invisible scalars that are a necessary part of an emoji stay.
    func removingHiddenScalars() -> [Unicode.Scalar] {
        let scalars = Array(self)
        var result: [Unicode.Scalar] = []
        result.reserveCapacity(scalars.count)
        
        for (index, scalar) in scalars.enumerated() {
            if scalar.properties.isWhitespace {
                result.append(" ")
            }
            else if false == scalar.isHidden
                || scalar.isPartOfEmoji(
                    after: result.last,
                    before: scalars.dropFirst(index + 1).first)
            {
                result.append(scalar)
            }
        }
        
        return result
    }
}



private extension Unicode.Scalar {
    
    /// Joins two or more emoji into one picture.
    static let zeroWidthJoiner: Self = "\u{200D}"
    
    /// Starts the emoji flags that use tag characters.
    static let blackFlag: Self = "\u{1F3F4}"
    
    /// The tag characters that can follow ``blackFlag``.
    static let emojiTags: ClosedRange<Self> = "\u{E0020}"..."\u{E007F}"
    
    /// The text style selector and the emoji style selector.
    static let styleSelectors: ClosedRange<Self> = "\u{FE0E}"..."\u{FE0F}"
    
    /// The scalars that can start a keycap emoji, e.g. `1️⃣`.
    ///
    /// These have the Unicode emoji property, but a style selector after one of them is part of an emoji only before ``combiningEnclosingKeycap``.
    static let keycapBases: Set<Self> = ["#", "*", "0", "1", "2", "3", "4", "5", "6", "7", "8", "9"]
    
    /// Draws a keycap around the scalar before it.
    static let combiningEnclosingKeycap: Self = "\u{20E3}"
    
    
    /// Whether a reader cannot see this scalar, or a terminal can obey it as a command.
    var isHidden: Bool {
        switch properties.generalCategory {
        case .control, .format:
            true
            
        default:
            properties.isDefaultIgnorableCodePoint
        }
    }
    
    
    /// Whether this scalar can be one component of a picture emoji.
    ///
    /// The digits have the Unicode emoji property, so this also examines the value.
    var isPictograph: Bool {
        properties.isEmoji && 0x2000 <= value
    }
    
    
    /// Whether an emoji needs this hidden scalar at this position.
    ///
    /// - Parameters:
    ///   - previous: The scalar before this one in the result, or `nil` at the start.
    ///   - next: The scalar after this one in the source text, or `nil` at the end.
    func isPartOfEmoji(after previous: Self?, before next: Self?) -> Bool {
        switch (previous, self) {
        case (.some(let previous), Self.styleSelectors) where Self.keycapBases.contains(previous):
            return Self.combiningEnclosingKeycap == next
            
        case (.some(let previous), Self.styleSelectors):
            return previous.properties.isEmoji
            
        case (.some(let previous), Self.zeroWidthJoiner):
            let followsPictograph = previous.isPictograph
                || previous.properties.isEmojiModifier
                || Self.styleSelectors.contains(previous)
            return followsPictograph && true == next?.isPictograph
            
        case (.some(let previous), Self.emojiTags):
            return Self.blackFlag == previous || Self.emojiTags.contains(previous)
            
        default:
            return false
        }
    }
}
