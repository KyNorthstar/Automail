//
//  Mail Provider.swift
//  Automail
//
//  Created by Ky directing Claude Opus 5.5 on 2026-12-08.
//



/// The connection to the mail server.
///
/// Automail uses one session to read a batch, and a different session to move messages.
/// The user can talk with Claude for many minutes between the two, which is longer than a server keeps an idle connection open.
///
/// An implementation must not delete a message permanently, send mail, read a message body, or mark a message as read.
public protocol MailProvider: Sendable {
    
    /// Reads messages from the inbox, without a change to the inbox.
    ///
    /// - Parameter choose: Chooses the messages to read, from the list of all messages in the inbox
    /// - Returns: The list of all messages in the inbox, and the chosen messages from newest to oldest
    /// - Throws: ``MailError``
    func readInbox(choosing choose: @escaping @Sendable (InboxListing) -> [MessageId]) async throws -> InboxRead
    
    
    /// Moves messages from the inbox to other mailboxes.
    ///
    /// It examines all of the mailboxes and the inbox before it moves a message.
    /// If one move fails, the other moves continue, and the report gives the failure.
    ///
    /// - Parameters:
    ///   - moves: The messages to move, and their destinations
    ///   - inboxVersion: The ``InboxListing/version`` from when Automail read the messages
    ///
    /// - Returns: The result of each move
    /// - Throws: ``MailError`` if it cannot move messages safely. In that case, it moved no message
    func move(_ moves: [PlannedMove], inboxVersion: UInt32) async throws -> MoveReport
}



/// The messages that a ``MailProvider`` read from the inbox.
public struct InboxRead: Sendable, Equatable {
    
    /// All messages in the inbox.
    public let listing: InboxListing
    
    /// The chosen messages, from newest to oldest.
    public let messages: [InboxMessage]
    
    
    /// Creates a result.
    public init(listing: InboxListing, messages: [InboxMessage]) {
        self.listing = listing
        self.messages = messages
    }
}



/// The result of each move that ``MailProvider/move(_:inboxVersion:)`` tried.
public struct MoveReport: Sendable, Equatable, CustomStringConvertible {
    
    /// One result for each planned move, in the same order.
    public let results: [MoveResult]
    
    
    /// Creates a report.
    public init(results: [MoveResult]) {
        self.results = results
    }
    
    
    /// Whether all moves succeeded.
    public var isComplete: Bool {
        results.allSatisfy { nil == $0.failure }
    }
    
    
    /// One line for each move, e.g. `Moved 12 messages to "Archive".`
    public var description: String {
        results.map(\.description).joined(separator: "\n")
    }
}



/// The result of one move.
public struct MoveResult: Sendable, Equatable, CustomStringConvertible {
    
    /// The move that the provider tried.
    public let move: PlannedMove
    
    /// Why the move failed, or `nil` if it succeeded.
    public let failure: String?
    
    
    /// Creates a result.
    public init(move: PlannedMove, failure: String?) {
        self.move = move
        self.failure = failure
    }
    
    
    public var description: String {
        let messages = "\(move.ids.count) message\((1 == move.ids.count) ? "" : "s")"
        
        return failure.map { "Automail could not move \(messages) to \"\(move.mailbox)\": \($0)" }
            ?? "Moved \(messages) to \"\(move.mailbox)\"."
    }
}



/// A problem with the mail server.
public enum MailError: Error, Equatable, CustomStringConvertible {
    
    /// Automail could not connect to the server, or the connection failed.
    case cannotConnect(server: String, reason: String)
    
    /// The server refused the user name or the password.
    case loginRefused(reason: String)
    
    /// The server refused a command that Automail needs.
    case serverRefused(command: String, reason: String)
    
    /// The server has no mailbox with a name from the settings.
    case missingMailbox(name: String)
    
    /// The server cannot move messages without a risk to other messages: it supports neither `MOVE` (RFC 6851) nor `UIDPLUS` (RFC 4315).
    case cannotMoveSafely
    
    /// The server gave new identifiers to the messages in the inbox after Automail read them.
    case inboxChanged
    
    /// The server copied messages to a mailbox, but did not remove them from the inbox. The messages are in both mailboxes.
    case copiedButNotRemoved(mailbox: String, reason: String)
    
    /// The server sent a response that Automail did not expect.
    case unexpectedResponse(reason: String)
    
    
    public var description: String {
        switch self {
        case .cannotConnect(server: let server, reason: let reason):
            "Automail could not connect to \(server): \(reason)"
            
        case .loginRefused(reason: let reason):
            "The server refused the user name or the password: \(reason)"
            
        case .serverRefused(command: let command, reason: let reason):
            "The server refused \(command): \(reason)"
            
        case .missingMailbox(name: let name):
            "The server has no mailbox \"\(name)\". Change its name in automail.toml."
            
        case .cannotMoveSafely:
            "The server cannot move messages safely, because it supports neither MOVE nor UIDPLUS. Automail moved no message."
            
        case .inboxChanged:
            "The inbox changed after Automail read it. Automail moved no message. Run Automail again."
            
        case .copiedButNotRemoved(mailbox: let mailbox, reason: let reason):
            "The messages are in the inbox and also in \"\(mailbox)\", because the server did not remove them from the inbox: \(reason)"
            
        case .unexpectedResponse(reason: let reason):
            "The server sent a response that Automail did not expect: \(reason)"
        }
    }
}
