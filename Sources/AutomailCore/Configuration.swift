//
//  Configuration.swift
//  Automail
//
//  Created by Ky directing Claude Opus 5.5 on 2026-12-08.
//

import TOML



/// The settings of Automail, from the file `automail.toml`.
///
/// A setting that the file does not give has its default value. An unknown setting, or a value that is not valid, is an error, which names its line.
/// Thus, a spelling mistake in the file cannot silently change what Automail does.
///
/// ```swift
/// let configuration = try Configuration(tomlText: "[server]\nusername = \"ky@icloud.com\"\n")
/// configuration.batchSize  // 50
/// ```
public struct Configuration: Sendable, Equatable {
    
    /// The mail server and the account.
    public var server: Server
    
    /// The mailboxes that receive moved messages.
    public var mailboxes: Mailboxes
    
    /// The largest number of messages in one batch.
    public var batchSize: Int
    
    /// The largest number of characters in each name, address, or subject that Claude sees.
    public var maximumTextLength: Int
    
    /// The actions that Claude can use. It always contains ``TriageAction/keep``.
    ///
    /// The actions of ``TriageAction/builtIns`` come first, in that order. Each ``TriageAction/move(mailboxKey:)`` action comes after them, in the order of `actions.accept`.
    public var acceptedActions: [TriageAction]
    
    
    /// The settings that Automail uses when the file does not give a value.
    ///
    /// ``server`` has an empty user name, which is not valid. The user must give one.
    public static let `default` = Self(
        server: Server(host: "imap.mail.me.com", port: 993, username: ""),
        mailboxes: Mailboxes(archive: "Archive", junk: "Junk", trash: "Deleted Messages"),
        batchSize: 50,
        maximumTextLength: 200,
        acceptedActions: TriageAction.builtIns)
    
    /// The text of the file that Automail makes when there is no settings file.
    ///
    /// It gives each default value, so that the user can see and change it.
    public static let defaultFileText = """
        # Settings for Automail.
        # Automail made this file. Edit it, then run Automail again.
        
        [server]
        # The IMAP server. Automail always uses TLS.
        host = "imap.mail.me.com"
        port = 993
        # Your user name for the IMAP server, e.g. "name@icloud.com".
        username = ""
        
        [mailboxes]
        # The mailboxes that receive the messages that Automail moves.
        # These are the names that iCloud Mail uses.
        archive = "Archive"
        junk = "Junk"
        trash = "Deleted Messages"
        # You can add other mailboxes. A key has only letters, digits, "-", and "_", e.g.:
        # receipts = "Receipts"
        # A mailbox that you add does nothing until "actions.accept" contains "move:" and its key.
        
        [batch]
        # The largest number of messages in one batch, from 1 to 500.
        size = 50
        
        [text]
        # The largest number of characters in each name, address, or subject that Claude sees, from 10 to 1000.
        max_length = 200
        
        [actions]
        # The actions that Claude can use. Remove an action to stop Claude from using it.
        # "keep" is necessary, because each message without a clear decision stays in the inbox.
        # An action with "move:" and the key of a mailbox, e.g. "move:receipts", lets Claude move messages to that mailbox.
        accept = ["alert", "keep", "archive", "junk", "trash"]
        
        """
    
    /// The range of ``batchSize``.
    public static let batchSizeRange = 1...500
    
    /// The range of ``maximumTextLength``.
    public static let maximumTextLengthRange = 10...1000
    
    
    /// Creates settings from their values.
    public init(server: Server,
                mailboxes: Mailboxes,
                batchSize: Int,
                maximumTextLength: Int,
                acceptedActions: [TriageAction]) {
        self.server = server
        self.mailboxes = mailboxes
        self.batchSize = batchSize
        self.maximumTextLength = maximumTextLength
        self.acceptedActions = acceptedActions
    }
    
    
    /// Reads settings from the text of a TOML file.
    ///
    /// - Throws: ``ConfigurationError`` with each problem in the text, and the line of each problem when possible
    public init(tomlText: String) throws {
        let document: TOMLValue
        do {
            document = try TOMLDecoder().decode(TOMLValue.self, from: tomlText)
        }
        catch let error as TOMLDecodingError {
            if case .invalidSyntax(line: let line, column: _, message: let message) = error {
                throw ConfigurationError(problems: [.init(line: line, message: "The text is not valid TOML: \(message)")])
            }
            else {
                throw ConfigurationError(problems: [.init(line: nil, message: "The text is not valid TOML: \(error)")])
            }
        }
        catch {
            throw ConfigurationError(problems: [.init(line: nil, message: "Automail cannot read the text: \(error)")])
        }
        
        var reader = SettingsReader(document: document, locator: TomlKeyLocator(tomlText))
        let defaults = Self.default
        
        let server = Server(
            host: reader.text(["server", "host"], default: defaults.server.host, isValid: \.isValidHost,
                              rule: "must be a host name, e.g. `\"imap.mail.me.com\"`, and not an IP address"),
            port: reader.integer(["server", "port"], default: defaults.server.port, range: 1...UInt16.max),
            username: reader.text(["server", "username"], default: defaults.server.username, isValid: \.isValidUsername,
                                  rule: "must be your user name for the IMAP server, e.g. `\"name@icloud.com\"`. "
                                    + "It must not be empty, start with `-`, or contain spaces"))
        
        let mailboxes = Mailboxes(
            archive: reader.mailboxName(Mailboxes.archiveKey, default: defaults.mailboxes.archive),
            junk: reader.mailboxName(Mailboxes.junkKey, default: defaults.mailboxes.junk),
            trash: reader.mailboxName(Mailboxes.trashKey, default: defaults.mailboxes.trash),
            custom: reader.customMailboxNames())
        
        let batchSize = reader.integer(["batch", "size"], default: defaults.batchSize, range: Self.batchSizeRange)
        let maximumTextLength = reader.integer(["text", "max_length"], default: defaults.maximumTextLength,
                                               range: Self.maximumTextLengthRange)
        let acceptedActions = reader.acceptedActions(default: defaults.acceptedActions, customMailboxKeys: Set(mailboxes.custom.keys))
        
        reader.reportUnknownSettings()
        
        guard reader.problems.isEmpty else {
            throw ConfigurationError(problems: reader.problems)
        }
        
        self.init(server: server,
                  mailboxes: mailboxes,
                  batchSize: batchSize,
                  maximumTextLength: maximumTextLength,
                  acceptedActions: acceptedActions)
    }
    
    
    
    /// The mail server and the account.
    public struct Server: Sendable, Equatable {
        
        /// The host name of the IMAP server, e.g. `"imap.mail.me.com"`.
        public var host: String
        
        /// The port of the IMAP server. Automail always uses TLS, so this is usually `993`.
        public var port: UInt16
        
        /// The user name for the IMAP server.
        public var username: String
        
        
        /// Creates server settings.
        public init(host: String, port: UInt16, username: String) {
            self.host = host
            self.port = port
            self.username = username
        }
        
        
        /// Names the account, e.g. `"name@icloud.com at imap.mail.me.com"`. A saved password and the kept messages belong to it.
        public var account: String {
            "\(username) at \(host)"
        }
    }
    
    
    
    /// The mailboxes that receive moved messages.
    ///
    /// iCloud Mail does not mark its mailboxes with their purpose (RFC 6154). Thus, the user gives their names.
    public struct Mailboxes: Sendable, Equatable {
        
        /// The key of ``archive`` in the `[mailboxes]` table.
        public static let archiveKey = "archive"
        
        /// The key of ``junk`` in the `[mailboxes]` table.
        public static let junkKey = "junk"
        
        /// The key of ``trash`` in the `[mailboxes]` table.
        public static let trashKey = "trash"
        
        /// The keys of the mailboxes of the built-in actions. A ``custom`` mailbox cannot use them.
        public static let builtInKeys: Set<String> = [archiveKey, junkKey, trashKey]
        
        
        /// The mailbox for ``TriageAction/archive``.
        public var archive: String
        
        /// The mailbox for ``TriageAction/junk``.
        public var junk: String
        
        /// The mailbox for ``TriageAction/trash``.
        public var trash: String
        
        /// The other mailboxes in the `[mailboxes]` table, by their keys, e.g. `["receipts": "Receipts"]`.
        ///
        /// A mailbox here only gives a name to a mailbox. Automail moves messages to it only for a ``TriageAction/move(mailboxKey:)`` action that ``Configuration/acceptedActions`` contains.
        public var custom: [String : String]
        
        
        /// Creates mailbox settings.
        public init(archive: String, junk: String, trash: String, custom: [String : String] = [:]) {
            self.archive = archive
            self.junk = junk
            self.trash = trash
            self.custom = custom
        }
        
        
        /// The mailbox that an action moves a message to, or `nil` if the action does not move it.
        ///
        /// This is also `nil` for a ``TriageAction/move(mailboxKey:)`` action whose key is not in ``custom``.
        public func name(for action: TriageAction) -> String? {
            switch action {
            case .alert, .keep:
                nil
                
            case .archive:
                archive
                
            case .junk:
                junk
                
            case .trash:
                trash
                
            case .move(mailboxKey: let mailboxKey):
                custom[mailboxKey]
            }
        }
    }
}



// MARK: - Errors

/// The problems in a settings file.
public struct ConfigurationError: Error, Equatable, CustomStringConvertible {
    
    /// Each problem, in the order of the lines.
    public let problems: [Problem]
    
    
    /// Creates an error from its problems.
    public init(problems: [Problem]) {
        self.problems = problems.sorted { ($0.line ?? 0) < ($1.line ?? 0) }
    }
    
    
    /// One problem per line, e.g. `"line 9: `batch.size` must be from 1 to 500."`.
    public var description: String {
        problems.map(\.description).joined(separator: "\n")
    }
    
    
    
    /// One problem in a settings file.
    public struct Problem: Sendable, Equatable, CustomStringConvertible {
        
        /// The line of the problem, from `1`, or `nil` if the problem has no line.
        public let line: Int?
        
        /// What is wrong, as a sentence.
        public let message: String
        
        
        /// Creates a problem.
        public init(line: Int?, message: String) {
            self.line = line
            self.message = message
        }
        
        
        public var description: String {
            line.map { "line \($0): \(message)" } ?? message
        }
    }
}



// MARK: - Reading settings

/// Reads the settings from a TOML document, and collects each problem with its line.
private struct SettingsReader {
    
    /// The tables and keys at the top of the document.
    private let root: [String : TOMLValue]
    
    /// Finds the lines of keys.
    private let locator: TomlKeyLocator
    
    /// The settings that this reader knows, which it uses to find unknown settings.
    private var knownPaths: Set<[String]> = []
    
    /// The problems that this reader found.
    private(set) var problems: [ConfigurationError.Problem] = []
    
    
    /// Prepares to read a document.
    init(document: TOMLValue, locator: TomlKeyLocator) {
        if case .table(let table) = document {
            self.root = table
        }
        else {
            self.root = [:]
        }
        
        self.locator = locator
    }
    
    
    /// Reads a text setting.
    ///
    /// - Parameters:
    ///   - path: The table and the key, e.g. `["server", "host"]`
    ///   - defaultValue: The value if the document does not give one
    ///   - isValid: Whether a value obeys the rule
    ///   - rule: The end of the problem message for a value that is not valid
    mutating func text(_ path: [String], default defaultValue: String, isValid: (String) -> Bool, rule: String) -> String {
        let text: String
        switch value(at: path) {
        case nil:
            text = defaultValue
            
        case .string(let value)?:
            text = value
            
        case .some:
            report(path, "must be text in quotes")
            return defaultValue
        }
        
        if false == isValid(text) {
            report(path, rule)
        }
        
        return text
    }
    
    
    /// Reads a setting that is a whole number in a range.
    mutating func integer<Number: FixedWidthInteger>(_ path: [String], default defaultValue: Number, range: ClosedRange<Number>) -> Number {
        switch value(at: path) {
        case nil:
            return defaultValue
            
        case .integer(let value)?:
            if let number = Number(exactly: value), range.contains(number) {
                return number
            }
            else {
                report(path, "must be a whole number from \(range.lowerBound) to \(range.upperBound)")
                return defaultValue
            }
            
        case .some:
            report(path, "must be a whole number from \(range.lowerBound) to \(range.upperBound)")
            return defaultValue
        }
    }
    
    
    /// Reads the name of a mailbox in the `[mailboxes]` table.
    mutating func mailboxName(_ key: String, default defaultValue: String) -> String {
        text(["mailboxes", key], default: defaultValue, isValid: \.isValidMailboxName,
             rule: "must be the name of a mailbox, which is not empty, not INBOX, and has no control characters")
    }
    
    
    /// Reads each key of the `[mailboxes]` table that is not a key of a built-in action, as the name of a mailbox for a `move:` action.
    ///
    /// - Returns: The names of the mailboxes, by their keys
    mutating func customMailboxNames() -> [String : String] {
        let table: [String : TOMLValue]
        if case .table(let mailboxTable)? = root["mailboxes"] {
            table = mailboxTable
        }
        else {
            return [:]
        }
        
        var names: [String : String] = [:]
        for key in table.keys.sorted() where false == Configuration.Mailboxes.builtInKeys.contains(key) {
            if TriageAction.isValidMailboxKey(key) {
                names[key] = mailboxName(key, default: "")
            }
            else {
                let path = ["mailboxes", key]
                knownPaths.insert(path)
                report(path, "is not a valid key for a mailbox. A key can have only the letters A to Z and a to z, the digits 0 to 9, `-`, and `_`")
            }
        }
        
        return names
    }
    
    
    /// Reads `actions.accept`.
    ///
    /// - Parameters:
    ///   - defaultValue: The actions if the document does not give `actions.accept`
    ///   - customMailboxKeys: The keys of ``Configuration/Mailboxes/custom``. A `move:` action must use one of them
    ///
    /// - Returns: The actions of ``TriageAction/builtIns`` in that order, then the `move:` actions in the order of the list
    mutating func acceptedActions(default defaultValue: [TriageAction], customMailboxKeys: Set<String>) -> [TriageAction] {
        let path = ["actions", "accept"]
        let allNames = TriageAction.builtIns.map(\.word).joined(separator: ", ")
            + ", and `\(TriageAction.movePrefix)` with the key of a mailbox in `[mailboxes]`, e.g. `\(TriageAction.movePrefix)receipts`"
        
        let names: [String]
        switch value(at: path) {
        case nil:
            return defaultValue
            
        case .array(let values)?:
            let texts = values.compactMap { value in
                if case .string(let text) = value {
                    text
                }
                else {
                    nil
                }
            }
            
            if texts.count != values.count {
                report(path, "must be a list of actions in quotes, e.g. `[\"keep\", \"archive\"]`")
                return defaultValue
            }
            
            names = texts
            
        case .some:
            report(path, "must be a list of actions in quotes, e.g. `[\"keep\", \"archive\"]`")
            return defaultValue
        }
        
        let uniqueNames = names.enumerated()
            .filter { offset, name in offset == names.firstIndex(of: name) }
            .map(\.element)
        
        var customActions: [TriageAction] = []
        for name in uniqueNames {
            switch TriageAction(word: name) {
            case nil:
                if name.hasPrefix(TriageAction.movePrefix) {
                    report(path, "contains `\"\(name)\"`, which is not an action. "
                        + "After `\(TriageAction.movePrefix)`, write the key of a mailbox in `[mailboxes]`, e.g. `\(TriageAction.movePrefix)receipts`")
                }
                else {
                    report(path, "contains `\"\(name)\"`, which is not an action. The actions are: \(allNames)")
                }
                
            case .move(mailboxKey: let mailboxKey)? where Configuration.Mailboxes.builtInKeys.contains(mailboxKey):
                report(path, "contains `\"\(name)\"`. Write `\"\(mailboxKey)\"` in its place")
                
            case .move(mailboxKey: let mailboxKey)? where false == customMailboxKeys.contains(mailboxKey):
                report(path, "contains `\"\(name)\"`, but `[mailboxes]` has no key `\(mailboxKey)`")
                
            case .move(mailboxKey: let mailboxKey)?:
                customActions.append(.move(mailboxKey: mailboxKey))
                
            case .alert?, .keep?, .archive?, .junk?, .trash?:
                break
            }
        }
        
        for repeatedName in uniqueNames where 1 < names.count(where: { repeatedName == $0 }) {
            report(path, "contains `\"\(repeatedName)\"` more than one time")
        }
        
        if false == names.contains(TriageAction.keep.word) {
            report(path, "must contain `\"keep\"`, because each message without a clear decision stays in the inbox")
        }
        
        return TriageAction.builtIns.filter { names.contains($0.word) } + customActions
    }
    
    
    /// Reports each key and table that is not a setting of Automail.
    mutating func reportUnknownSettings() {
        for (tableName, tableValue) in root.sorted(by: { $0.key < $1.key }) {
            let isKnownTable = knownPaths.contains { tableName == $0.first }
            
            switch (tableValue, isKnownTable) {
            case (_, false):
                report([tableName], "is not a setting of Automail")
                
            case (.table(let table), true):
                for key in table.keys.sorted() where false == knownPaths.contains([tableName, key]) {
                    report([tableName, key], "is not a setting of Automail")
                }
                
            case (_, true):
                report([tableName], "must be a table, e.g. `[\(tableName)]`")
            }
        }
    }
    
    
    /// The value at a path, or `nil` if the document does not give one.
    ///
    /// This also records the path as a known setting.
    private mutating func value(at path: [String]) -> TOMLValue? {
        knownPaths.insert(path)
        
        guard let tableName = path.first, let key = path.last, 2 == path.count else {
            assertionFailure("Every setting of Automail is a key in a table, e.g. `batch.size`")
            return nil
        }
        
        if case .table(let table) = root[tableName] {
            return table[key]
        }
        else {
            return nil
        }
    }
    
    
    /// Records a problem with a setting.
    ///
    /// - Parameters:
    ///   - path: The table and the key, e.g. `["batch", "size"]`
    ///   - rule: What is wrong, after the name of the setting, without a period
    private mutating func report(_ path: [String], _ rule: String) {
        problems.append(.init(line: locator.line(of: path),
                              message: "`\(path.joined(separator: "."))` \(rule)."))
    }
}



// MARK: - Valid values

private extension String {
    
    /// Whether this text can be the host name of the server: a plain argument, and not an IP address.
    ///
    /// Automail always uses TLS, which sends the host name to the server and checks it against the certificate of the server.
    /// The TLS library refuses an IP address for this (`NIOSSLExtraError.cannotUseIPAddressInSNI`), so this rule finds the problem before the connection.
    var isValidHost: Bool {
        isPlainArgument && false == isIpAddress
    }
    
    
    /// Whether this text can be a user name: a plain argument.
    var isValidUsername: Bool {
        isPlainArgument
    }
    
    
    /// Whether this text is safe as one argument for a tool: not empty, without white space and control characters, and not with `-` at the start.
    ///
    /// Automail gives the account (the user name and the host) to the password tool of the system as an argument. A tool can read an argument that starts with `-` as an option.
    var isPlainArgument: Bool {
        false == isEmpty
            && false == hasPrefix("-")
            && false == contains { $0.isWhitespace || $0.isControlCharacter }
    }
    
    
    /// Whether this text is an IPv4 address (four numbers with periods, e.g. `192.0.2.1`) or an IPv6 address (which contains `:`).
    ///
    /// A host name never contains `:`, and never has only digits in its last part.
    var isIpAddress: Bool {
        contains(":")
            || (4 == split(separator: ".", omittingEmptySubsequences: false).count
                && allSatisfy { "." == $0 || ("0"..."9").contains($0) })
    }
    
    
    /// Whether this text can be the name of a mailbox that receives messages from the inbox.
    var isValidMailboxName: Bool {
        false == isEmpty
            && "INBOX" != uppercased()
            && false == contains(where: \.isControlCharacter)
    }
}



private extension Character {
    
    /// Whether this character is a control character, e.g. a line break or a terminal command.
    var isControlCharacter: Bool {
        unicodeScalars.contains { .control == $0.properties.generalCategory }
    }
}
