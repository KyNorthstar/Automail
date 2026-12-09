//
//  Secret Filter.swift
//  Automail
//
//  Created by Ky directing Claude Opus 5.5 on 2026-12-08.
//



/// Finds header text that can contain a secret, so that Automail does not show that text to Claude.
///
/// A login code or a reset link must stay on the computer.
/// Some senders put such a secret in the subject, e.g. `"123456 is your code"`.
///
/// The filter looks for the usual signs of a secret. It cannot be certain:
/// it hides some text that has no secret (e.g. a promo code), and it can miss a secret that has none of these signs.
/// When it is not sure, it hides the text.
///
/// Sanitize the text with ``TextSanitizer`` before you examine it, because hidden characters can split a code.
///
/// ```swift
/// SecretFilter().reasonToHide("G-482913 is your Google verification code")  // .loginCode
/// SecretFilter().reasonToHide("Robot camo is back")  // nil
/// ```
public struct SecretFilter: Sendable {
    
    /// Creates a filter.
    public init() {}
    
    
    /// The reason to hide this text from Claude, or `nil` if the text shows no sign of a secret.
    public func reasonToHide(_ text: String) -> HiddenReason? {
        let lowercased = text.lowercased()
        let tokens = text.split { false == $0.isTokenCharacter }
        
        if Self.linkMarkers.contains(where: { lowercased.contains($0) }) {
            return .link
        }
        else if tokens.contains(where: \.isLongMixedToken) {
            return .secretToken
        }
        else if lowercased.hasLoginKeyword,
                (Self.minimumCodeDigitCount <= text.count(where: \.isWholeNumber)
                 || tokens.contains(where: \.isCodeShaped))
        {
            return .loginCode
        }
        else if text.isLoneCode {
            return .loginCode
        }
        else {
            return nil
        }
    }
}



// MARK: - Signs of a secret

private extension SecretFilter {
    
    /// Text that starts a link. A link can contain a token, e.g. for a password reset.
    static let linkMarkers = ["://", "www."]
    
    /// The smallest number of digits that a one-time code usually has.
    static let minimumCodeDigitCount = 4
    
    /// Words and phrases near a one-time code, as lowercase words. Each phrase must match complete words.
    static let loginPhrases: [[Substring]] = [
        ["code"], ["codes"], ["passcode"], ["otp"], ["one", "time"], ["2fa"], ["mfa"], ["two", "factor"],
        ["verification"], ["verify"], ["verifying"], ["authentication"], ["authenticate"], ["pin"],
        ["login"], ["log", "in"], ["logon"], ["sign", "in"], ["signin"],
        ["password"], ["passwords"], ["passphrase"], ["token"], ["magic", "link"], ["reset"],
        ["código"], ["codigo"], ["verificación"], ["verificacion"], ["contraseña"], ["contrasena"],
    ]
    
    /// Parts of words near a one-time code, in scripts that do not separate words with spaces.
    static let loginWordParts = ["인증", "비밀번호", "코드"]
}



private extension String {
    
    /// Whether this lowercase text contains a word that usually comes near a one-time code.
    var hasLoginKeyword: Bool {
        let words = split { false == ($0.isLetter || $0.isNumber) }
        
        return SecretFilter.loginWordParts.contains { contains($0) }
            || SecretFilter.loginPhrases.contains { phrase in
                words.indices.contains { start in
                    words[start...].starts(with: phrase)
                }
            }
    }
    
    
    /// Whether all of this text is one code, e.g. `"482 913"` or `"X7K9P2"`.
    var isLoneCode: Bool {
        let trimmed = trimmedOfPunctuation
        let digitCount = trimmed.count(where: \.isWholeNumber)
        
        if trimmed.allSatisfy({ $0.isWholeNumber || " -.".contains($0) }) {
            return SecretFilter.minimumCodeDigitCount <= digitCount
        }
        else {
            return (4...16).contains(trimmed.count)
                && trimmed.allSatisfy(\.isTokenCharacter)
                && trimmed.contains(where: \.isLetter)
                && 0 < digitCount
        }
    }
    
    
    /// This text without punctuation, symbols, and white space at its start and end.
    var trimmedOfPunctuation: Substring {
        let start = firstIndex { false == $0.isPunctuationOrWhiteSpace } ?? endIndex
        let end = lastIndex { false == $0.isPunctuationOrWhiteSpace }.map(index(after:)) ?? start
        return self[start..<end]
    }
}



private extension Substring {
    
    /// Whether this token is long, and has letters and digits, e.g. a reset token or a session key.
    var isLongMixedToken: Bool {
        16 <= count
            && contains(where: \.isLetter)
            && contains(where: \.isWholeNumber)
    }
    
    
    /// Whether this token looks like a one-time code, e.g. `"G-482913"`, `"ABC-DEF"`, or `"x7k9p2"`.
    ///
    /// Words in capital letters, e.g. `"URGENT"`, are not codes, because they have no digit and no hyphen.
    var isCodeShaped: Bool {
        let isCapitalsDigitsAndHyphens = allSatisfy { $0.isUppercase || $0.isWholeNumber || "-" == $0 }
        let hasDigit = contains(where: \.isWholeNumber)
        let hasHyphen = contains { "-" == $0 }
        
        return (4...16).contains(count)
            && ((isCapitalsDigitsAndHyphens && (hasDigit || hasHyphen))
                || (contains(where: \.isLetter) && hasDigit))
    }
}



private extension Character {
    
    /// Whether this character can be part of a token: a letter, a number, `-`, or `_`.
    var isTokenCharacter: Bool {
        isLetter || isNumber || "-" == self || "_" == self
    }
    
    
    /// Whether this character is punctuation, a symbol (e.g. an emoji), or white space.
    var isPunctuationOrWhiteSpace: Bool {
        isPunctuation || isSymbol || isWhitespace
    }
}



// MARK: - Hidden reason

/// Why Automail did not show a text to Claude.
///
/// The raw value is the text in the `hidden` field of a batch.
public enum HiddenReason: String, CaseIterable, Sendable {
    
    /// The text can contain a one-time code, e.g. for a login.
    case loginCode = "login-code"
    
    /// The text contains a long series of letters and digits, which can be a token.
    case secretToken = "secret-token"
    
    /// The text contains a link, which can contain a token.
    case link
    
    /// Automail cannot decode the text, so the filter cannot examine it.
    case undecodable
}
