//
//  Message Header.swift
//  Automail
//
//  Created by Ky directing Claude Opus 5.5 on 2026-12-08.
//



/// The `From`, `To`, and `Subject` fields of one message, read from the raw text of its header.
///
/// Automail asks the server for the raw header text, and not for a summary that the server makes, e.g. the IMAP `ENVELOPE`.
/// An IMAP library must hold all of a summary in memory at one time, and it has a limit for this.
/// Thus, one message with many recipients or with a long subject can stop Automail from reading all of the inbox.
/// Raw header text arrives in parts, so it has no such limit.
///
/// The senders write the header, so it can be damaged or unusual. This parser never fails.
/// A part that it cannot read becomes a display name without an address, or it does not appear.
///
/// ```swift
/// let header = MessageHeader(parsing: Array("From: Ky <ky@example.com>\r\nSubject: Hi\r\n\r\n".utf8))
/// header.from     // [MailAddress(name: Array("Ky".utf8), address: "ky@example.com")]
/// header.subject  // Array("Hi".utf8)
/// ```
public struct MessageHeader: Sendable, Equatable {
    
    /// The addresses in all `From` fields.
    public var from: [MailAddress]
    
    /// The addresses in all `To` fields.
    public var to: [MailAddress]
    
    /// The raw bytes of the first `Subject` field, without line breaks and without white space at the start and the end, or `nil` if there is no `Subject` field.
    ///
    /// Encoded words (RFC 2047) stay encoded. ``HeaderPresenter`` decodes them.
    public var subject: [UInt8]?
    
    
    /// Reads the fields from the raw text of a header, e.g. the response to IMAP `BODY.PEEK[HEADER.FIELDS (FROM TO SUBJECT)]`.
    ///
    /// The text can contain other fields, which this ignores. The header ends at the first empty line, or at the end of the bytes.
    public init(parsing bytes: some Collection<UInt8>) {
        var from: [MailAddress] = []
        var to: [MailAddress] = []
        var subject: [UInt8]?
        
        for field in HeaderField.fields(in: Array(bytes)) {
            switch field.name {
            case "from":
                from += AddressListParser.addresses(in: field.value)
                
            case "to":
                to += AddressListParser.addresses(in: field.value)
                
            case "subject" where nil == subject:
                subject = field.value.trimmingWhiteSpace()
                
            default:
                break
            }
        }
        
        self.from = from
        self.to = to
        self.subject = subject
    }
}



// MARK: - Fields

/// One field of a header, with its folding removed.
private struct HeaderField {
    
    /// The name in lowercase ASCII, e.g. `"subject"`.
    let name: String
    
    /// The value after the colon. The line breaks of folding are removed, and the white space after them stays (RFC 5322, section 2.2.3).
    let value: [UInt8]
    
    
    /// The fields in the given header, in their order.
    ///
    /// A line that does not start a field and does not continue a field is ignored. The header ends at the first empty line.
    /// A line can end with CRLF or with LF alone.
    static func fields(in bytes: [UInt8]) -> [Self] {
        var fields: [Self] = []
        var name: String?
        var value: [UInt8] = []
        
        for rawLine in bytes.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false) {
            let line = UInt8(ascii: "\r") == rawLine.last ? rawLine.dropLast() : rawLine
            
            if line.isEmpty {
                break
            }
            else if let first = line.first, first.isFoldingWhiteSpace {
                if nil != name {
                    value += line
                }
            }
            else {
                if let name {
                    fields.append(Self(name: name, value: value))
                }
                
                if let colon = line.firstIndex(of: UInt8(ascii: ":")) {
                    let nameBytes = line[..<colon].reversed().drop(while: \.isFoldingWhiteSpace).reversed()
                    name = String(decoding: nameBytes, as: UTF8.self).lowercased()
                    value = Array(line[line.index(after: colon)...])
                }
                else {
                    name = nil
                    value = []
                }
            }
        }
        
        if let name {
            fields.append(Self(name: name, value: value))
        }
        
        return fields
    }
}



// MARK: - Address lists

/// Reads an address list of RFC 5322 (section 3.4), with the obsolete forms of its section 4.4 and the UTF-8 of RFC 6532.
///
/// After a part that it cannot read, it continues at the next comma.
private struct AddressListParser {
    
    /// The tokens of the list.
    private let tokens: [AddressToken]
    
    /// The index of the next token to read.
    private var position = 0
    
    
    /// Creates a parser for the given tokens.
    private init(tokens: [AddressToken]) {
        self.tokens = tokens
    }
    
    
    /// The addresses in the value of an address field, e.g. `To`.
    ///
    /// A group gives its members, or its name alone if it has no members, e.g. `undisclosed-recipients:;`.
    static func addresses(in value: [UInt8]) -> [MailAddress] {
        var parser = Self(tokens: AddressToken.tokens(in: value))
        var addresses: [MailAddress] = []
        
        while let token = parser.current {
            if case .special(character: .comma) = token.kind {
                parser.position += 1
            }
            else {
                addresses += parser.address(inGroup: false)
            }
        }
        
        return addresses
    }
    
    
    /// The token at the read position, or `nil` at the end.
    private var current: AddressToken? {
        position < tokens.endIndex ? tokens[position] : nil
    }
    
    
    /// Reads one address, or one group at the top level, and all tokens after it up to the next comma.
    ///
    /// In a group, it also stops before a semicolon, which ends the group. It always reads at least one token.
    private mutating func address(inGroup: Bool) -> [MailAddress] {
        var phrase: [AddressToken] = []
        var comments: [[UInt8]] = []
        
        while let token = current, token.isPhrasePart {
            if case .comment(bytes: let text) = token.kind {
                comments.append(text)
            }
            else {
                phrase.append(token)
            }
            
            position += 1
        }
        
        var addresses: [MailAddress]
        
        switch current?.kind {
        case .special(character: .lessThan):
            position += 1
            let name = Self.displayName(of: phrase)
            let address = angleAddress()
            addresses = nil == name && nil == address ? [] : [MailAddress(name: name, address: address)]
            
        case .special(character: .colon) where false == inGroup:
            position += 1
            let members = groupMembers()
            
            if false == members.isEmpty {
                addresses = members
            }
            else if let name = Self.displayName(of: phrase) {
                addresses = [MailAddress(name: name, address: nil)]
            }
            else {
                addresses = []
            }
            
        case .special(character: .at):
            position += 1
            let domain = domain(comments: &comments)
            let parts = Self.nameAndLocalPart(of: phrase)
            addresses = [MailAddress(name: Self.displayName(of: parts.name), address: Self.address(local: parts.local, domain: domain))]
            
        default:
            addresses = Self.displayName(of: phrase).map { [MailAddress(name: $0, address: nil)] } ?? []
        }
        
        while let token = current, false == token.endsAddress(inGroup: inGroup) {
            if case .comment(bytes: let text) = token.kind {
                comments.append(text)
            }
            
            position += 1
        }
        
        let comment = comments.lazy.map { $0.trimmingWhiteSpace() }.first { false == $0.isEmpty }
        
        return addresses.map { address in
            if nil == address.name, nil != address.address, let comment {
                MailAddress(name: comment, address: address.address)
            }
            else {
                address
            }
        }
    }
    
    
    /// Reads the members of a group, after its colon, up to and including the semicolon that ends the group.
    private mutating func groupMembers() -> [MailAddress] {
        var members: [MailAddress] = []
        
        while let token = current {
            switch token.kind {
            case .special(character: .semicolon):
                position += 1
                return members
                
            case .special(character: .comma):
                position += 1
                
            default:
                members += address(inGroup: true)
            }
        }
        
        return members
    }
    
    
    /// Reads the inside of `<…>`, after the `<`, up to and including the `>`, and gives the address, or `nil` if it is empty (e.g. `<>`).
    ///
    /// It also stops before a comma or a semicolon, so a damaged address does not hide the next ones.
    /// A route of the obsolete form (e.g. `<@relay.example,@other.example:ky@example.com>`) is ignored. Only a route can contain a comma.
    private mutating func angleAddress() -> String? {
        var parts: [AddressToken] = []
        var isRoute = current?.isAt ?? false
        
        while let token = current {
            switch token.kind {
            case .special(character: .greaterThan):
                position += 1
                return Self.address(in: parts)
                
            case .special(character: .colon) where isRoute:
                isRoute = false
                parts = []
                position += 1
                
            case .special(character: .comma) where isRoute:
                position += 1
                
            case .special(character: .comma), .special(character: .semicolon):
                return Self.address(in: parts)
                
            case .comment(bytes: _):
                position += 1
                
            default:
                parts.append(token)
                position += 1
            }
        }
        
        return Self.address(in: parts)
    }
    
    
    /// Reads the domain of an address, after its `@`: atoms and domain literals with periods between them.
    ///
    /// - Parameter comments: Gets the comments between the parts of the domain
    private mutating func domain(comments: inout [[UInt8]]) -> [AddressToken] {
        var parts: [AddressToken] = []
        
        while let token = current {
            switch token.kind {
            case .comment(bytes: let text):
                comments.append(text)
                
            case .special(character: .period):
                parts.append(token)
                
            case .atom(bytes: _), .domainLiteral(bytes: _):
                if let last = parts.last, false == last.isPeriod {
                    return parts
                }
                
                parts.append(token)
                
            default:
                return parts
            }
            
            position += 1
        }
        
        return parts
    }
}



// MARK: Text of the parts

private extension AddressListParser {
    
    /// The text of a display name, with one space where the field had white space between words, or `nil` if there are no words.
    static func displayName(of phrase: [AddressToken]) -> [UInt8]? {
        var name: [UInt8] = []
        
        for token in phrase {
            if token.followsSpace, false == name.isEmpty {
                name.append(UInt8(ascii: " "))
            }
            
            name += token.text
        }
        
        return name.isEmpty ? nil : name
    }
    
    
    /// Splits the words before the `@` of an address without `<…>` into a display name and the local part of the address.
    ///
    /// The local part is the last word, with the words that periods join to it, e.g. `ky.n` in `Ky ky.n@example.com`.
    /// A valid address has no display name here. A damaged one, e.g. `Ky ky@example.com`, can have one.
    static func nameAndLocalPart(of phrase: [AddressToken]) -> (name: [AddressToken], local: [AddressToken]) {
        var start = phrase.endIndex
        
        while start > phrase.startIndex {
            let candidate = phrase[start - 1]
            
            if candidate.isPeriod || phrase.endIndex == start || phrase[start].isPeriod {
                start -= 1
            }
            else {
                break
            }
        }
        
        return (name: Array(phrase[..<start]), local: Array(phrase[start...]))
    }
    
    
    /// The address in the tokens inside `<…>`, or `nil` if they contain no word.
    static func address(in parts: [AddressToken]) -> String? {
        if let at = parts.firstIndex(where: \.isAt) {
            address(local: Array(parts[..<at]), domain: Array(parts[parts.index(after: at)...]))
        }
        else if parts.contains(where: \.isWord) {
            String(decoding: parts.flatMap(\.addressText), as: UTF8.self)
        }
        else {
            nil
        }
    }
    
    
    /// The text of an address, e.g. `"ky@example.com"`, or `nil` if the two parts are empty.
    ///
    /// The parts keep no white space, because white space is not part of an address.
    static func address(local: [AddressToken], domain: [AddressToken]) -> String? {
        if local.isEmpty, domain.isEmpty {
            return nil
        }
        else {
            let bytes = local.flatMap(\.addressText) + [UInt8(ascii: "@")] + domain.flatMap(\.addressText)
            return String(decoding: bytes, as: UTF8.self)
        }
    }
}



// MARK: - Tokens

/// A part of an address field, after Automail read its quotes and its white space.
private struct AddressToken {
    
    /// What this token is.
    let kind: Kind
    
    /// Whether white space or a comment came before this token. A display name keeps one space between its words where the field had one.
    let followsSpace: Bool
    
    
    /// The kinds of tokens.
    enum Kind {
        
        /// A run of characters that are not special, e.g. `ky`, `example`, or an encoded word.
        case atom(bytes: [UInt8])
        
        /// The text of a quoted string, without the quotes and without the backslash before each quoted character.
        case quoted(bytes: [UInt8])
        
        /// The text of a comment, without the outer parentheses and without the backslash before each quoted character.
        case comment(bytes: [UInt8])
        
        /// A domain literal with its brackets, e.g. `[192.0.2.1]`.
        case domainLiteral(bytes: [UInt8])
        
        /// A character with a special meaning in an address.
        case special(character: Special)
    }
    
    
    /// The characters with a special meaning in an address.
    enum Special: Character {
        case lessThan = "<"
        case greaterThan = ">"
        case colon = ":"
        case semicolon = ";"
        case at = "@"
        case comma = ","
        case period = "."
        
        
        /// The special character of a byte, or `nil` if the byte is not one.
        init?(byte: UInt8) {
            self.init(rawValue: Character(Unicode.Scalar(byte)))
        }
    }
    
    
    /// The tokens in the value of an address field.
    static func tokens(in bytes: [UInt8]) -> [Self] {
        var tokens: [Self] = []
        var index = bytes.startIndex
        var followsSpace = false
        
        while index < bytes.endIndex {
            let byte = bytes[index]
            let kind: Kind
            
            if byte.isFoldingWhiteSpace || UInt8(ascii: "\r") == byte || UInt8(ascii: "\n") == byte {
                followsSpace = true
                index += 1
                continue
            }
            else if UInt8(ascii: "\"") == byte {
                let quoted = bytes.delimitedText(after: index, closing: UInt8(ascii: "\""), nests: false)
                kind = .quoted(bytes: quoted.text)
                index = quoted.end
            }
            else if UInt8(ascii: "(") == byte {
                let comment = bytes.delimitedText(after: index, closing: UInt8(ascii: ")"), nests: true)
                tokens.append(Self(kind: .comment(bytes: comment.text), followsSpace: followsSpace))
                followsSpace = true
                index = comment.end
                continue
            }
            else if UInt8(ascii: "[") == byte {
                let end = bytes.domainLiteralEnd(after: index)
                kind = .domainLiteral(bytes: Array(bytes[index..<end]))
                index = end
            }
            else if let special = Special(byte: byte) {
                kind = .special(character: special)
                index += 1
            }
            else {
                let end = bytes[index...].firstIndex(where: \.endsAtom) ?? bytes.endIndex
                kind = .atom(bytes: Array(bytes[index..<end]))
                index = end
            }
            
            tokens.append(Self(kind: kind, followsSpace: followsSpace))
            followsSpace = false
        }
        
        return tokens
    }
    
    
    /// Whether this token can be part of a display name, or of the local part of an address: a word, a period, or a comment.
    var isPhrasePart: Bool {
        switch kind {
        case .atom(bytes: _), .quoted(bytes: _), .comment(bytes: _), .domainLiteral(bytes: _), .special(character: .period):
            true
            
        case .special(character: _):
            false
        }
    }
    
    
    /// Whether this token ends an address: a comma, or a semicolon in a group.
    func endsAddress(inGroup: Bool) -> Bool {
        switch kind {
        case .special(character: .comma):
            true
            
        case .special(character: .semicolon):
            inGroup
            
        default:
            false
        }
    }
    
    
    /// Whether this token is `@`.
    var isAt: Bool {
        if case .special(character: .at) = kind {
            true
        }
        else {
            false
        }
    }
    
    
    /// Whether this token is a word: an atom, a quoted string, or a domain literal.
    var isWord: Bool {
        switch kind {
        case .atom(bytes: _), .quoted(bytes: _), .domainLiteral(bytes: _):
            true
            
        case .comment(bytes: _), .special(character: _):
            false
        }
    }
    
    
    /// Whether this token is `.`.
    var isPeriod: Bool {
        if case .special(character: .period) = kind {
            true
        }
        else {
            false
        }
    }
    
    
    /// The text of this token in a display name. A quoted string gives its text without the quotes.
    var text: [UInt8] {
        switch kind {
        case .atom(bytes: let bytes), .quoted(bytes: let bytes), .comment(bytes: let bytes), .domainLiteral(bytes: let bytes):
            bytes
            
        case .special(character: let special):
            Array(special.rawValue.utf8)
        }
    }
    
    
    /// The text of this token in an address. A quoted string keeps its quotes, e.g. `"ky n"` in `"ky n"@example.com`.
    var addressText: [UInt8] {
        if case .quoted(bytes: let bytes) = kind {
            let escaped = bytes.flatMap { byte in
                UInt8(ascii: "\"") == byte || UInt8(ascii: "\\") == byte ? [UInt8(ascii: "\\"), byte] : [byte]
            }
            return [UInt8(ascii: "\"")] + escaped + [UInt8(ascii: "\"")]
        }
        else {
            return text
        }
    }
}



// MARK: - Bytes

private extension UInt8 {
    
    /// Whether this byte is white space that can start a folded line: a space or a tab.
    var isFoldingWhiteSpace: Bool {
        UInt8(ascii: " ") == self || UInt8(ascii: "\t") == self
    }
    
    
    /// Whether this byte ends an atom: white space, a quote, the start of a comment or of a domain literal, or a special character.
    var endsAtom: Bool {
        switch self {
        case UInt8(ascii: " "), UInt8(ascii: "\t"), UInt8(ascii: "\r"), UInt8(ascii: "\n"),
             UInt8(ascii: "\""), UInt8(ascii: "("), UInt8(ascii: "["):
            true
            
        default:
            nil != AddressToken.Special(byte: self)
        }
    }
}



private extension Collection<UInt8> {
    
    /// These bytes without white space at the start and the end.
    func trimmingWhiteSpace() -> [UInt8] {
        let isSpace: (UInt8) -> Bool = { $0.isFoldingWhiteSpace || UInt8(ascii: "\r") == $0 || UInt8(ascii: "\n") == $0 }
        return Array(drop(while: isSpace).reversed().drop(while: isSpace).reversed())
    }
}



private extension Array<UInt8> {
    
    /// Reads a quoted string or a comment that starts at `start`, and gives its text and the index after its end.
    ///
    /// A backslash quotes the next byte, and does not stay in the text. Without the closing byte, the text continues to the end.
    ///
    /// - Parameters:
    ///   - start: The index of the opening quote or parenthesis
    ///   - closing: The byte that ends the text
    ///   - nests: `true` for a comment, which can contain comments. Their parentheses stay in the text
    func delimitedText(after start: Index, closing: UInt8, nests: Bool) -> (text: [UInt8], end: Index) {
        let opening = self[start]
        var text: [UInt8] = []
        var depth = 0
        var cursor = self.index(after: start)
        
        while cursor < endIndex {
            let byte = self[cursor]
            cursor += 1
            
            if UInt8(ascii: "\\") == byte, cursor < endIndex {
                text.append(self[cursor])
                cursor += 1
            }
            else if closing == byte, 0 == depth {
                return (text: text, end: cursor)
            }
            else {
                if nests, opening == byte {
                    depth += 1
                }
                else if nests, closing == byte {
                    depth -= 1
                }
                
                text.append(byte)
            }
        }
        
        return (text: text, end: endIndex)
    }
    
    
    /// The index after the `]` of a domain literal that starts at `start`, or the end if there is no `]`.
    func domainLiteralEnd(after start: Index) -> Index {
        var cursor = self.index(after: start)
        
        while cursor < endIndex {
            let byte = self[cursor]
            cursor += 1
            
            if UInt8(ascii: "\\") == byte, cursor < endIndex {
                cursor += 1
            }
            else if UInt8(ascii: "]") == byte {
                return cursor
            }
        }
        
        return endIndex
    }
}
