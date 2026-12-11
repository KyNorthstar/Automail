//
//  Triage Action.swift
//  Automail
//
//  Created by Ky directing Claude Opus 5.5 on 2026-12-08.
//



/// What Automail does with one message, as Claude decides.
///
/// ``word`` is the word in a batch and in Claude's reply, e.g. `"archive"` or `"move:receipts"`.
public enum TriageAction: Hashable, Sendable {
    
    /// The message is important. It stays in the inbox, and Automail shows it first.
    case alert
    
    /// The message stays in the inbox. Automail also does this for each message without a clear decision.
    case keep
    
    /// Automail moves the message to the archive mailbox.
    case archive
    
    /// Automail moves the message to the junk mailbox.
    case junk
    
    /// Automail moves the message to the trash mailbox. This is not a permanent deletion.
    case trash
    
    /// Automail moves the message to a mailbox that the user names in the settings.
    ///
    /// `mailboxKey` is the key of the mailbox in the `[mailboxes]` table of the settings, e.g. `"receipts"` for `receipts = "Receipts"`.
    /// The word of this action is `"move:"` and the key, e.g. `"move:receipts"`.
    case move(mailboxKey: String)
    
    
    /// The actions that do not need a setting, in the order in which Automail shows them.
    ///
    /// ``move(mailboxKey:)`` actions come after these, in the order of `actions.accept` in the settings.
    public static let builtIns: [Self] = [.alert, .keep, .archive, .junk, .trash]
    
    /// The start of the word of each ``move(mailboxKey:)`` action.
    public static let movePrefix = "move:"
    
    
    /// Reads the word of an action, e.g. `"archive"` or `"move:receipts"`.
    ///
    /// This gives `nil` for a word that is not an action. A word with ``movePrefix`` is an action only if its key obeys ``isValidMailboxKey(_:)``.
    /// This does not check whether the settings accept the action.
    public init?(word: String) {
        if word.hasPrefix(Self.movePrefix) {
            let mailboxKey = String(word.dropFirst(Self.movePrefix.count))
            
            if Self.isValidMailboxKey(mailboxKey) {
                self = .move(mailboxKey: mailboxKey)
            }
            else {
                return nil
            }
        }
        else if let builtIn = Self.builtIns.first(where: { word == $0.word }) {
            self = builtIn
        }
        else {
            return nil
        }
    }
    
    
    /// The word of this action in a batch and in Claude's reply, e.g. `"archive"` or `"move:receipts"`.
    public var word: String {
        switch self {
        case .alert:
            "alert"
            
        case .keep:
            "keep"
            
        case .archive:
            "archive"
            
        case .junk:
            "junk"
            
        case .trash:
            "trash"
            
        case .move(mailboxKey: let mailboxKey):
            Self.movePrefix + mailboxKey
        }
    }
    
    
    /// Whether this action moves the message out of the inbox.
    public var movesMessage: Bool {
        switch self {
        case .alert, .keep:
            false
            
        case .archive, .junk, .trash, .move(mailboxKey: _):
            true
        }
    }
    
    
    /// Whether a key in the `[mailboxes]` table can be part of the word of a ``move(mailboxKey:)`` action.
    ///
    /// A valid key is not empty, and has only the letters A to Z and a to z, the digits 0 to 9, `-`, and `_`.
    /// These are the characters of a bare key in TOML, e.g. `receipts` in `receipts = "Receipts"`.
    /// Thus, the word of the action has no white space, which separates the words of a line in a reply, and Claude can copy it exactly.
    public static func isValidMailboxKey(_ key: String) -> Bool {
        false == key.isEmpty
            && key.unicodeScalars.allSatisfy { scalar in
                ("a"..."z").contains(scalar)
                    || ("A"..."Z").contains(scalar)
                    || ("0"..."9").contains(scalar)
                    || "-" == scalar
                    || "_" == scalar
            }
    }
}
