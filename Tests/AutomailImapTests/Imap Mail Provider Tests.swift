import AutomailCore
import Foundation
import IMAPCommands
import Testing

@testable import AutomailImap



/// Protects the IMAP promises: reading changes nothing, and a move uses only safe commands, after all checks pass.
///
/// Each test runs against ``FakeImapServer``, and compares the exact commands that the server received.
struct ImapMailProviderTests {
    
    /// The command that starts each session.
    private let login = #"LOGIN "ky@icloud.com" "app-specific-password""#
    
    /// The messages to move in the move tests.
    private let moves = [
        PlannedMove(action: .archive, mailbox: "Archive", ids: [3, 5].map { MessageId(rawValue: $0) }),
        PlannedMove(action: .junk, mailbox: "Junk", ids: [MessageId(rawValue: 9)]),
    ]
    
    
    /// A provider for the fake server at the given socket.
    private func provider(socketPath: String) -> ImapMailProvider {
        ImapMailProvider(connection: IMAPConnection.Configuration(endpoint: .unixDomainSocket(path: socketPath),
                                                                  useTLS: false,
                                                                  logging: .noLogging),
                         serverName: "the test server",
                         username: "ky@icloud.com",
                         password: "app-specific-password")
    }
    
    
    // MARK: Reading
    
    @Test
    func readingUsesOnlyCommandsThatChangeNothing() async throws {
        let (inbox, commands) = try await FakeImapServer.withServer(script: Script.reading) { server in
            let inbox = try await provider(socketPath: server.socketPath).readInbox { listing in
                Array(listing.ids.sorted(by: >).prefix(2))
            }
            return (inbox, server.commands)
        }
        
        #expect([login, #"EXAMINE "INBOX""#, "UID SEARCH ALL", "UID FETCH 5,9 (UID INTERNALDATE ENVELOPE)", "LOGOUT"] == commands)
        #expect(InboxListing(version: 7, ids: [3, 5, 9].map { MessageId(rawValue: $0) }) == inbox.listing)
        #expect([9, 5].map { MessageId(rawValue: $0) } == inbox.messages.map(\.id))
    }
    
    
    @Test
    func headerFieldsStayRawBytes() async throws {
        let inbox = try await FakeImapServer.withServer(script: Script.reading) { server in
            try await provider(socketPath: server.socketPath).readInbox { _ in [9, 5].map { MessageId(rawValue: $0) } }
        }
        
        #expect([
            InboxMessage(id: MessageId(rawValue: 9),
                         received: Date(timeIntervalSince1970: 1_796_763_731),
                         from: [MailAddress(name: Array("dbrand".utf8), address: "hello@dbrand.com")],
                         to: [MailAddress(name: nil, address: "ky@icloud.com")],
                         subject: Array("=?UTF-8?Q?Robot_camo?= is back".utf8)),
            InboxMessage(id: MessageId(rawValue: 5),
                         received: Date(timeIntervalSince1970: 1_796_634_000),
                         from: [MailAddress(name: nil, address: "noreply@example.com")],
                         to: [MailAddress(name: Array("undisclosed-recipients".utf8), address: nil)],
                         subject: nil),
        ] == inbox.messages)
    }
    
    
    @Test
    func emptyInboxNeedsNoFetch() async throws {
        let commands = try await FakeImapServer.withServer(script: Script.reading(searchResult: "* SEARCH")) { server in
            let inbox = try await provider(socketPath: server.socketPath).readInbox { listing in listing.ids }
            
            #expect([] == inbox.messages)
            return server.commands
        }
        
        #expect([login, #"EXAMINE "INBOX""#, "UID SEARCH ALL", "LOGOUT"] == commands)
    }
    
    
    @Test
    func refusedLoginIsAnErrorAndReadsNothing() async throws {
        let commands = try await FakeImapServer.withServer(script: { _ in
            ["TAG NO [AUTHENTICATIONFAILED] Invalid credentials"]
        }) { server in
            await #expect(throws: MailError.loginRefused(reason: "Invalid credentials")) {
                try await provider(socketPath: server.socketPath).readInbox { listing in listing.ids }
            }
            
            return server.commands
        }
        
        #expect([login] == commands)
    }
    
    
    @Test
    func greetingThatRefusesIsAnError() async throws {
        try await FakeImapServer.withServer(greeting: "* BYE Too many connections", script: { _ in [] }) { server in
            await #expect(throws: MailError.cannotConnect(server: "the test server",
                                                          reason: "The server sent Too many connections")) {
                try await provider(socketPath: server.socketPath).readInbox { listing in listing.ids }
            }
        }
    }
    
    
    @Test
    func missingServerIsAnError() async throws {
        let error = await #expect(throws: MailError.self) {
            try await provider(socketPath: "/tmp/automail-no-such-server.sock").readInbox { listing in listing.ids }
        }
        
        guard case .cannotConnect(server: "the test server", reason: _)? = error else {
            Issue.record("Expected cannotConnect, but got \(String(describing: error))")
            return
        }
    }
    
    
    // MARK: Moving
    
    @Test
    func moveUsesUidMoveWhenTheServerSupportsIt() async throws {
        let script = Script.moving(capabilities: "IMAP4rev1 MOVE UIDPLUS")
        let (report, commands) = try await FakeImapServer.withServer(script: script) { server in
            (try await provider(socketPath: server.socketPath).move(moves, inboxVersion: 7), server.commands)
        }
        
        #expect([login, #"LIST "" "*""#, #"SELECT "INBOX""#,
                 #"UID MOVE 3,5 "Archive""#, #"UID MOVE 9 "Junk""#, "LOGOUT"] == commands)
        #expect(report.isComplete)
    }
    
    
    @Test
    func moveWithUidplusExpungesOnlyTheCopiedMessages() async throws {
        let script = Script.moving(capabilities: "IMAP4rev1 UIDPLUS")
        let (report, commands) = try await FakeImapServer.withServer(script: script) { server in
            (try await provider(socketPath: server.socketPath).move(moves, inboxVersion: 7), server.commands)
        }
        
        #expect([login, #"LIST "" "*""#, #"SELECT "INBOX""#,
                 #"UID COPY 3,5 "Archive""#, #"UID STORE 3,5 +FLAGS.SILENT (\Deleted)"#, "UID EXPUNGE 3,5",
                 #"UID COPY 9 "Junk""#, #"UID STORE 9 +FLAGS.SILENT (\Deleted)"#, "UID EXPUNGE 9",
                 "LOGOUT"] == commands)
        #expect(false == commands.contains("EXPUNGE"))
        #expect(report.isComplete)
    }
    
    
    @Test
    func serverWithoutMoveOrUidplusChangesNothing() async throws {
        let commands = try await FakeImapServer.withServer(script: Script.moving(capabilities: "IMAP4rev1")) { server in
            await #expect(throws: MailError.cannotMoveSafely) {
                try await provider(socketPath: server.socketPath).move(moves, inboxVersion: 7)
            }
            
            return server.commands
        }
        
        #expect([login, "LOGOUT"] == commands)
    }
    
    
    @Test(arguments: [
        #"* LIST (\HasNoChildren) "/" "Archive""#,
        #"* LIST (\HasNoChildren) "/" "Archive"\#r\#n* LIST (\Noselect \HasChildren) "/" "Junk""#,
    ])
    func missingMailboxChangesNothing(listResponse: String) async throws {
        let script = Script.moving(capabilities: "IMAP4rev1 UIDPLUS", listResponse: listResponse)
        let commands = try await FakeImapServer.withServer(script: script) { server in
            await #expect(throws: MailError.missingMailbox(name: "Junk")) {
                try await provider(socketPath: server.socketPath).move(moves, inboxVersion: 7)
            }
            
            return server.commands
        }
        
        #expect([login, #"LIST "" "*""#, "LOGOUT"] == commands)
    }
    
    
    @Test
    func changedInboxChangesNothing() async throws {
        let script = Script.moving(capabilities: "IMAP4rev1 UIDPLUS", uidValidity: 8)
        let commands = try await FakeImapServer.withServer(script: script) { server in
            await #expect(throws: MailError.inboxChanged) {
                try await provider(socketPath: server.socketPath).move(moves, inboxVersion: 7)
            }
            
            return server.commands
        }
        
        #expect([login, #"LIST "" "*""#, #"SELECT "INBOX""#, "LOGOUT"] == commands)
    }
    
    
    @Test
    func failedMoveDoesNotStopTheOthers() async throws {
        let script = Script.moving(capabilities: "IMAP4rev1 MOVE", refusing: #"UID MOVE 3,5 "Archive""#)
        let report = try await FakeImapServer.withServer(script: script) { server in
            try await provider(socketPath: server.socketPath).move(moves, inboxVersion: 7)
        }
        
        #expect([
            MoveResult(move: moves[0], failure: "The server refused UID MOVE: Over quota"),
            MoveResult(move: moves[1], failure: nil),
        ] == report.results)
    }
    
    
    @Test
    func failedRemovalAfterCopySaysWhereTheMessagesAre() async throws {
        let script = Script.moving(capabilities: "IMAP4rev1 UIDPLUS", refusing: #"UID STORE 3,5 +FLAGS.SILENT (\Deleted)"#)
        let (report, commands) = try await FakeImapServer.withServer(script: script) { server in
            (try await provider(socketPath: server.socketPath).move(moves, inboxVersion: 7), server.commands)
        }
        
        #expect("""
            The messages are in the inbox and also in "Archive", because the server did not remove them from the inbox: \
            The server refused UID STORE: Over quota
            """ == report.results.first?.failure)
        #expect(false == commands.contains("UID EXPUNGE 3,5"))
        #expect(nil == report.results.last?.failure)
    }
    
    
    @Test
    func mailboxNamesMatchTheirDecodedForm() async throws {
        let listResponse = #"* LIST (\HasNoChildren) "/" "Entw&APw-rfe"\#r\#n* LIST (\HasNoChildren) "/" "[Gmail]/Spam""#
        let script = Script.moving(capabilities: "IMAP4rev1 MOVE", listResponse: listResponse)
        let moves = [
            PlannedMove(action: .archive, mailbox: "Entwürfe", ids: [MessageId(rawValue: 3)]),
            PlannedMove(action: .junk, mailbox: "[Gmail]/Spam", ids: [MessageId(rawValue: 9)]),
        ]
        let commands = try await FakeImapServer.withServer(script: script) { server in
            _ = try await provider(socketPath: server.socketPath).move(moves, inboxVersion: 7)
            return server.commands
        }
        
        #expect(commands.contains(#"UID MOVE 3 "Entw&APw-rfe""#))
        #expect(commands.contains(#"UID MOVE 9 "[Gmail]/Spam""#))
    }
    
    
    @Test
    func moveMethodFollowsTheCapabilities() throws {
        #expect(.move == (try MoveMethod(capabilities: [.move, .uidPlus])))
        #expect(.copyThenExpunge == (try MoveMethod(capabilities: [.uidPlus])))
        #expect(throws: MailError.cannotMoveSafely) {
            try MoveMethod(capabilities: [])
        }
    }
}



/// Scripts for ``FakeImapServer`` that act like iCloud Mail, with small changes for each test.
private enum Script {
    
    /// A server for reading, with three messages in the inbox.
    static let reading = reading(searchResult: "* SEARCH 3 5 9")
    
    
    /// A server for reading, with the given response to `UID SEARCH ALL`.
    static func reading(searchResult: String) -> @Sendable (String) -> [String] {
        { command in
            switch command {
            case let login where login.hasPrefix("LOGIN "):
                ["TAG OK [CAPABILITY IMAP4rev1 UIDPLUS] Logged in"]
                
            case #"EXAMINE "INBOX""#:
                ["* 3 EXISTS", "* OK [UIDVALIDITY 7] UIDs valid", "TAG OK [READ-ONLY] EXAMINE completed"]
                
            case "UID SEARCH ALL":
                [searchResult, "TAG OK SEARCH completed"]
                
            case let fetch where fetch.hasPrefix("UID FETCH "):
                [
                    #"* 3 FETCH (FLAGS (\Seen))"#,
                    #"* 4 FETCH (UID 77 FLAGS ())"#,
                    #"* 3 FETCH (UID 9 INTERNALDATE "08-Dec-2026 14:02:11 -0700" ENVELOPE ("Tue, 08 Dec 2026 14:02:11 -0700" "=?UTF-8?Q?Robot_camo?= is back" (("dbrand" NIL "hello" "dbrand.com")) (("dbrand" NIL "hello" "dbrand.com")) (("dbrand" NIL "hello" "dbrand.com")) ((NIL NIL "ky" "icloud.com")) NIL NIL NIL "<1@dbrand.com>"))"#,
                    #"* 2 FETCH (UID 5 INTERNALDATE "07-Dec-2026 09:00:00 +0000" ENVELOPE (NIL NIL ((NIL NIL "noreply" "example.com")) NIL NIL ((NIL NIL "undisclosed-recipients" NIL)(NIL NIL NIL NIL)) NIL NIL NIL NIL))"#,
                    "TAG OK FETCH completed",
                ]
                
            default:
                ["TAG BAD Unexpected command"]
            }
        }
    }
    
    
    /// A server for moving.
    ///
    /// - Parameters:
    ///   - capabilities: The capabilities after `LOGIN`
    ///   - listResponse: The untagged lines of the response to `LIST`
    ///   - uidValidity: The UIDVALIDITY of the inbox
    ///   - refusedCommand: A command that the server answers with `NO`
    static func moving(capabilities: String,
                       listResponse: String = #"* LIST (\HasNoChildren) "/" "Archive"\#r\#n* LIST (\HasNoChildren) "/" "Junk""#,
                       uidValidity: Int = 7,
                       refusing refusedCommand: String? = nil) -> @Sendable (String) -> [String] {
        { command in
            if refusedCommand == command {
                return ["TAG NO Over quota"]
            }
            
            switch command {
            case let login where login.hasPrefix("LOGIN "):
                return ["TAG OK [CAPABILITY \(capabilities)] Logged in"]
                
            case #"LIST "" "*""#:
                return [listResponse, "TAG OK LIST completed"]
                
            case #"SELECT "INBOX""#:
                return ["* 3 EXISTS", "* OK [UIDVALIDITY \(uidValidity)] UIDs valid", "TAG OK [READ-WRITE] SELECT completed"]
            
            case let change where change.hasPrefix("UID MOVE ") || change.hasPrefix("UID COPY ")
                || change.hasPrefix("UID STORE ") || change.hasPrefix("UID EXPUNGE "):
                return ["TAG OK Done"]
                
            default:
                return ["TAG BAD Unexpected command"]
            }
        }
    }
}
