//
//  Header Field Decoding.swift
//  Automail
//
//  Created by Ky directing Claude Opus 5.5 on 2026-12-08.
//

import Foundation



public extension String {
    
    /// Decodes the raw bytes of an email header field, e.g. a subject or a display name.
    ///
    /// A header field can contain encoded words (RFC 2047), e.g. `=?UTF-8?B?7JWI64WV?=`.
    /// This initializer decodes them, and it reads all other bytes as UTF-8.
    ///
    /// The result is `nil` if a part of the field cannot be decoded.
    /// For example: bytes that are not UTF-8, a damaged encoded word, or a character set that Automail does not know.
    /// Do not show such a field in its raw form, because an encoded word can hide a secret from ``SecretFilter``.
    ///
    /// The result can contain line breaks and control characters. Use ``TextSanitizer`` before you show it.
    ///
    /// ```swift
    /// String(headerField: Array("=?UTF-8?Q?Caf=C3=A9?= is open".utf8))  // "Café is open"
    /// ```
    ///
    /// - Parameter bytes: The value of the header field, as the server gives it
    init?(headerField bytes: some Collection<UInt8>) {
        let decodedSegments = HeaderSegment.segments(of: Array(bytes)).map(\.decoded)
        guard decodedSegments.allSatisfy({ nil != $0 }) else {
            return nil
        }
        
        self = decodedSegments.compactMap { $0 }.joined()
    }
}



// MARK: - Segments

/// One part of a header field: literal text, or one encoded word.
private enum HeaderSegment {
    
    /// Bytes that are not part of an encoded word.
    case literal(bytes: ArraySlice<UInt8>)
    
    /// One complete encoded word, e.g. `=?UTF-8?Q?Caf=C3=A9?=`.
    case encodedWord(word: EncodedWord)
    
    
    /// Splits a header field into segments.
    ///
    /// RFC 2047 says that a reader ignores white space between two adjacent encoded words. Thus, the result does not contain that white space.
    static func segments(of bytes: [UInt8]) -> [Self] {
        var segments: [Self] = []
        var literalStart = bytes.startIndex
        var index = bytes.startIndex
        
        while index < bytes.endIndex {
            if let (word, end) = EncodedWord.parse(bytes, at: index) {
                if literalStart < index {
                    segments.append(.literal(bytes: bytes[literalStart..<index]))
                }
                
                segments.append(.encodedWord(word: word))
                index = end
                literalStart = end
            }
            else {
                index += 1
            }
        }
        
        if literalStart < bytes.endIndex {
            segments.append(.literal(bytes: bytes[literalStart...]))
        }
        
        return segments.removingWhiteSpaceBetweenEncodedWords()
    }
    
    
    /// The text of this segment, or `nil` if it cannot be decoded.
    var decoded: String? {
        switch self {
        case .literal(bytes: let bytes):
            String(validating: bytes, as: UTF8.self)
            
        case .encodedWord(word: let word):
            word.decoded
        }
    }
    
    
    /// Whether this segment is an encoded word.
    var isEncodedWord: Bool {
        switch self {
        case .literal(bytes: _):
            false
            
        case .encodedWord(word: _):
            true
        }
    }
    
    
    /// Whether this segment contains only spaces, tabs, and line breaks.
    var isLinearWhiteSpace: Bool {
        switch self {
        case .literal(bytes: let bytes):
            bytes.allSatisfy(\.isLinearWhiteSpace)
            
        case .encodedWord(word: _):
            false
        }
    }
}



private extension Array<HeaderSegment> {
    
    /// This list without the white space segments that separate two encoded words.
    func removingWhiteSpaceBetweenEncodedWords() -> Self {
        enumerated()
            .filter { offset, segment in
                false == (segment.isLinearWhiteSpace
                          && isEncodedWord(at: offset - 1)
                          && isEncodedWord(at: offset + 1))
            }
            .map(\.element)
    }
    
    
    /// Whether the segment at the given offset exists and is an encoded word.
    private func isEncodedWord(at offset: Int) -> Bool {
        indices.contains(offset) && self[offset].isEncodedWord
    }
}



// MARK: - Encoded words

/// One encoded word of RFC 2047, e.g. `=?ISO-8859-1?Q?Caf=E9?=`.
private struct EncodedWord {
    
    /// The character set, or `nil` if Automail does not know the name that the word gives.
    let charset: HeaderCharset?
    
    /// How the payload encodes the bytes of the text.
    let encoding: Encoding
    
    /// The encoded bytes between the third `?` and the final `?=`.
    let payload: ArraySlice<UInt8>
    
    
    /// The text of this word, or `nil` if it cannot be decoded.
    var decoded: String? {
        guard let charset else {
            return nil
        }
        
        return encoding.decodedBytes(of: payload).flatMap(charset.decode)
    }
    
    
    /// Reads the encoded word that starts at the given index.
    ///
    /// - Returns: The word and the index after it, or `nil` if no complete encoded word starts at `start`
    static func parse(_ bytes: [UInt8], at start: Int) -> (word: Self, end: Int)? {
        guard bytes[start...].starts(with: "=?".utf8) else {
            return nil
        }
        
        let charsetStart = start + 2
        let charsetEnd = bytes[charsetStart...].firstIndex { false == $0.isCharsetByte } ?? bytes.endIndex
        let encodingIndex = charsetEnd + 1
        guard
            charsetStart < charsetEnd,
            bytes[charsetEnd...].starts(with: "?".utf8),
            encodingIndex < bytes.endIndex,
            let encoding = Encoding(byte: bytes[encodingIndex]),
            bytes[(encodingIndex + 1)...].starts(with: "?".utf8)
            else {
                return nil
        }
        
        let payloadStart = encodingIndex + 2
        let payloadEnd = bytes[payloadStart...].firstIndex { false == $0.isEncodedTextByte } ?? bytes.endIndex
        guard bytes[payloadEnd...].starts(with: "?=".utf8) else {
            return nil
        }
        
        let charsetName = String(decoding: bytes[charsetStart..<charsetEnd], as: UTF8.self)
        let word = Self(charset: HeaderCharset(name: charsetName),
                        encoding: encoding,
                        payload: bytes[payloadStart..<payloadEnd])
        return (word: word, end: payloadEnd + 2)
    }
    
    
    
    /// The two encodings of RFC 2047.
    enum Encoding {
        
        /// Base64, marked with `B`.
        case base64
        
        /// A form of quoted-printable, marked with `Q`. `_` means a space, and `=` starts the hexadecimal value of one byte.
        case quoted
        
        
        /// The encoding that a marker byte names, or `nil` if the byte names no encoding.
        init?(byte: UInt8) {
            switch byte {
            case UInt8(ascii: "B"), UInt8(ascii: "b"):
                self = .base64
                
            case UInt8(ascii: "Q"), UInt8(ascii: "q"):
                self = .quoted
                
            default:
                return nil
            }
        }
        
        
        /// The bytes that the payload encodes, or `nil` if the payload is damaged.
        func decodedBytes(of payload: ArraySlice<UInt8>) -> [UInt8]? {
            switch self {
            case .base64:
                payload.decodedBase64
                
            case .quoted:
                payload.decodedQuoted
            }
        }
    }
}



// MARK: - Character sets

/// A character set that encoded words can name, and that Automail can decode on all platforms.
///
/// Automail decodes these itself, because the encodings that Foundation supports are different on Linux and on macOS.
private enum HeaderCharset {
    
    /// UTF-8. US-ASCII text also uses this, because UTF-8 is a superset of ASCII.
    case utf8
    
    /// ISO-8859-1, where each byte is the Unicode scalar with the same value.
    case latin1
    
    /// ISO-8859-15, which is ISO-8859-1 with 8 changes, e.g. `€` at `0xA4`.
    case latin9
    
    /// Windows-1252, which is ISO-8859-1 with printable characters from `0x80` to `0x9F`.
    case windows1252
    
    
    /// The character set with the given name, or `nil` if Automail does not know it.
    ///
    /// Names are not case sensitive. A language suffix (RFC 2231), e.g. `*en`, has no effect.
    init?(name: String) {
        let baseName = name.split(separator: "*", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        
        switch baseName.lowercased() {
        case "utf-8", "utf8", "us-ascii", "ascii":
            self = .utf8
            
        case "iso-8859-1", "iso_8859-1", "latin1", "l1", "iso-ir-100", "cp819", "ibm819", "csisolatin1":
            self = .latin1
            
        case "iso-8859-15", "iso_8859-15", "latin-9", "latin9", "l9":
            self = .latin9
            
        case "windows-1252", "cp1252", "x-cp1252":
            self = .windows1252
            
        default:
            return nil
        }
    }
    
    
    /// The text that the bytes encode, or `nil` if they are not valid in this character set.
    func decode(_ bytes: [UInt8]) -> String? {
        switch self {
        case .utf8:
            String(validating: bytes, as: UTF8.self)
            
        case .latin1:
            String(String.UnicodeScalarView(bytes.map(Unicode.Scalar.init)))
            
        case .latin9:
            String(String.UnicodeScalarView(bytes.map { Self.latin9Differences[$0] ?? Unicode.Scalar($0) }))
            
        case .windows1252:
            String(String.UnicodeScalarView(bytes.map { Self.windows1252Differences[$0] ?? Unicode.Scalar($0) }))
        }
    }
    
    
    /// The bytes of ISO-8859-15 that are not the same as in ISO-8859-1.
    private static let latin9Differences: [UInt8 : Unicode.Scalar] = [
        0xA4: "\u{20AC}", 0xA6: "\u{0160}", 0xA8: "\u{0161}", 0xB4: "\u{017D}",
        0xB8: "\u{017E}", 0xBC: "\u{0152}", 0xBD: "\u{0153}", 0xBE: "\u{0178}",
    ]
    
    /// The bytes of Windows-1252 that are not the same as in ISO-8859-1.
    ///
    /// The bytes `0x81`, `0x8D`, `0x8F`, `0x90`, and `0x9D` have no character, so they stay control characters, as in the WHATWG Encoding Standard.
    private static let windows1252Differences: [UInt8 : Unicode.Scalar] = [
        0x80: "\u{20AC}", 0x82: "\u{201A}", 0x83: "\u{0192}", 0x84: "\u{201E}",
        0x85: "\u{2026}", 0x86: "\u{2020}", 0x87: "\u{2021}", 0x88: "\u{02C6}",
        0x89: "\u{2030}", 0x8A: "\u{0160}", 0x8B: "\u{2039}", 0x8C: "\u{0152}",
        0x8E: "\u{017D}", 0x91: "\u{2018}", 0x92: "\u{2019}", 0x93: "\u{201C}",
        0x94: "\u{201D}", 0x95: "\u{2022}", 0x96: "\u{2013}", 0x97: "\u{2014}",
        0x98: "\u{02DC}", 0x99: "\u{2122}", 0x9A: "\u{0161}", 0x9B: "\u{203A}",
        0x9C: "\u{0153}", 0x9E: "\u{017E}", 0x9F: "\u{0178}",
    ]
}



// MARK: - Bytes

private extension UInt8 {
    
    /// Whether this byte is a space, a tab, a carriage return, or a line feed.
    var isLinearWhiteSpace: Bool {
        switch self {
        case UInt8(ascii: " "), UInt8(ascii: "\t"), UInt8(ascii: "\r"), UInt8(ascii: "\n"):
            true
            
        default:
            false
        }
    }
    
    
    /// Whether this byte can be part of the character set name of an encoded word.
    ///
    /// RFC 2047 allows printable ASCII characters except its "especials". `*` starts a language suffix (RFC 2231).
    var isCharsetByte: Bool {
        (0x21...0x7E).contains(self)
            && false == #"()<>@,;:"/[]?.="#.utf8.contains(self)
    }
    
    
    /// Whether this byte can be part of the payload of an encoded word: printable ASCII, but not `?`.
    var isEncodedTextByte: Bool {
        (0x21...0x7E).contains(self)
            && UInt8(ascii: "?") != self
    }
    
    
    /// The value of this hexadecimal digit, or `nil` if the byte is not one.
    var hexadecimalValue: UInt8? {
        switch self {
        case UInt8(ascii: "0")...UInt8(ascii: "9"):
            self - UInt8(ascii: "0")
            
        case UInt8(ascii: "A")...UInt8(ascii: "F"):
            self - UInt8(ascii: "A") + 10
            
        case UInt8(ascii: "a")...UInt8(ascii: "f"):
            self - UInt8(ascii: "a") + 10
            
        default:
            nil
        }
    }
}



private extension ArraySlice<UInt8> {
    
    /// The bytes that this Base64 text encodes, or `nil` if it is not valid Base64.
    ///
    /// Some senders omit the `=` padding at the end, so this adds it.
    var decodedBase64: [UInt8]? {
        let padding: String
        switch count % 4 {
        case 0:
            padding = ""
            
        case 2:
            padding = "=="
            
        case 3:
            padding = "="
            
        default:
            return nil
        }
        
        return Data(base64Encoded: String(decoding: self, as: UTF8.self) + padding).map { Array($0) }
    }
    
    
    /// The bytes that this "Q" text of RFC 2047 encodes, or `nil` if it contains a damaged `=` sequence.
    var decodedQuoted: [UInt8]? {
        var decoded: [UInt8] = []
        decoded.reserveCapacity(count)
        var index = startIndex
        
        while index < endIndex {
            switch self[index] {
            case UInt8(ascii: "_"):
                decoded.append(UInt8(ascii: " "))
                index += 1
                
            case UInt8(ascii: "="):
                guard
                    index + 2 < endIndex,
                    let high = self[index + 1].hexadecimalValue,
                    let low = self[index + 2].hexadecimalValue
                    else {
                        return nil
                }
                
                decoded.append((high << 4) | low)
                index += 3
                
            default:
                decoded.append(self[index])
                index += 1
            }
        }
        
        return decoded
    }
}
