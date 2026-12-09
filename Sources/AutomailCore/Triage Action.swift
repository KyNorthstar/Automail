//
//  Triage Action.swift
//  Automail
//
//  Created by Ky directing Claude Opus 5.5 on 2026-12-08.
//



/// What Automail does with one message, as Claude decides.
///
/// The raw value is the word in a batch and in Claude's reply.
/// The order of the cases is the order in which Automail shows them.
public enum TriageAction: String, CaseIterable, Codable, Sendable {
    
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
    
    
    /// Whether this action moves the message out of the inbox.
    public var movesMessage: Bool {
        switch self {
        case .alert, .keep:
            false
            
        case .archive, .junk, .trash:
            true
        }
    }
}
