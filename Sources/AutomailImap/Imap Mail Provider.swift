//
//  Imap Mail Provider.swift
//  Automail
//
//  Created by Ky directing Claude Opus 5.5 on 2026-12-08.
//

import AutomailCore
import IMAPCommands
import NIOIMAP



/// Reads and moves messages on an IMAP server, with only the commands that Automail needs.
///
/// Each method opens its own session: it connects with TLS, logs in, does its work, and logs out.
/// ``SafeCommand`` lists every command that a session can send.
///
/// ```swift
/// let provider = ImapMailProvider(server: configuration.server, password: password)
/// let inbox = try await provider.readInbox { listing in Array(listing.ids.suffix(50)) }
/// ```
public struct ImapMailProvider: MailProvider {
    
    /// Where and how to connect.
    private let connection: IMAPConnection.Configuration
    
    /// The name of the server in messages to the user.
    private let serverName: String
    
    /// The user name for `LOGIN`.
    private let username: String
    
    /// The password for `LOGIN`.
    private let password: String
    
    
    /// Uses the server in the settings. The connection always uses TLS.
    ///
    /// - Parameters:
    ///   - server: The server and the user name, from the settings
    ///   - password: The password for the account, e.g. an app-specific password for iCloud Mail
    public init(server: Configuration.Server, password: String) {
        self.init(connection: IMAPConnection.Configuration(hostname: server.host,
                                                           port: server.port,
                                                           useTLS: true,
                                                           logging: .noLogging),
                  serverName: server.host,
                  username: server.username,
                  password: password)
    }
    
    
    /// Uses the given connection. Tests use this for a server on a UNIX domain socket.
    init(connection: IMAPConnection.Configuration, serverName: String, username: String, password: String) {
        self.connection = connection
        self.serverName = serverName
        self.username = username
        self.password = password
    }
    
    
    public func readInbox(choosing choose: @escaping @Sendable (InboxListing) -> [MessageId]) async throws -> InboxRead {
        try await withSession { session in
            let inbox = try await session.openInbox(readOnly: true)
            let listing = InboxListing(version: inbox.version, ids: try await session.allMessageIds(messageCount: inbox.messageCount))
            let chosenIds = choose(listing)
            let messages = try await session.messages(chosenIds)
            
            return InboxRead(listing: listing, messages: chosenIds.compactMap { messages[$0] })
        }
    }
    
    
    public func move(_ moves: [PlannedMove], inboxVersion: UInt32) async throws -> MoveReport {
        if moves.isEmpty {
            return MoveReport(results: [])
        }
        
        return try await withSession { session in
            let method = try MoveMethod(capabilities: session.capabilities)
            let mailboxes = try await session.mailboxes()
            let destinations = try moves.map { try mailboxes.mailbox(named: $0.mailbox) }
            
            guard inboxVersion == (try await session.openInbox(readOnly: false)).version else {
                throw MailError.inboxChanged
            }
            
            var results: [MoveResult] = []
            for (move, destination) in zip(moves, destinations) {
                do {
                    try await session.move(move.ids, to: destination, method: method)
                    results.append(MoveResult(move: move, failure: nil))
                }
                catch let error as MailError {
                    results.append(MoveResult(move: move, failure: error.description))
                }
            }
            
            return MoveReport(results: results)
        }
    }
    
    
    /// Connects, logs in, runs `body`, and logs out, also if `body` throws.
    ///
    /// - Throws: ``MailError`` for each problem with the connection or the server, and each error that `body` throws
    private func withSession<Result>(_ body: (ImapSession) async throws -> Result) async throws -> Result {
        do {
            return try await IMAPConnection.withConnection(configuration: connection) { greeting, connection in
                let session = try await ImapSession.logIn(connection: connection,
                                                          greeting: greeting,
                                                          serverName: serverName,
                                                          username: username,
                                                          password: password)
                do {
                    let result = try await body(session)
                    await session.logOut()
                    return result
                }
                catch {
                    await session.logOut()
                    throw error
                }
            }
        }
        catch let error as MailError {
            throw error
        }
        catch {
            throw MailError.cannotConnect(server: serverName, reason: "\(error)")
        }
    }
}
