import AutomailCore
import Foundation
import IMAPCommands
import Testing

@testable import AutomailImap



/// Protects the IMAP promises: reading changes nothing, any inbox can be read, and a move uses only safe commands, after all checks pass.
///
/// Each test runs against ``FakeImapServer``, and compares the exact commands that the server received.
struct ImapMailProviderTests {
    
    /// The command that starts each session.
    private let login = #"LOGIN "ky@icloud.com" "app-specific-password""#
    
    /// The command that asks for the header fields of messages 5 and 9.
    private let fetchHeaderFields = #"UID FETCH 5,9 (UID INTERNALDATE BODY.PEEK[HEADER.FIELDS ("FROM" "TO" "SUBJECT")])"#
    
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
        let (inbox, commands) = try await FakeImapServer.withServer(script: Script.reading()) { server in
            let inbox = try await provider(socketPath: server.socketPath).readInbox { listing in
                Array(listing.ids.sorted(by: >).prefix(2))
            }
            return (inbox, server.commands)
        }
        
        #expect([login, #"EXAMINE "INBOX""#, "UID FETCH 1:* (UID)", fetchHeaderFields, "LOGOUT"] == commands)
        #expect(InboxListing(version: 7, ids: [3, 5, 9].map { MessageId(rawValue: $0) }) == inbox.listing)
        #expect([9, 5].map { MessageId(rawValue: $0) } == inbox.messages.map(\.id))
    }
    
    
    @Test
    func headerFieldsStayRawBytes() async throws {
        let inbox = try await FakeImapServer.withServer(script: Script.reading()) { server in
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
        let commands = try await FakeImapServer.withServer(script: Script.reading(messageCount: 0)) { server in
            let inbox = try await provider(socketPath: server.socketPath).readInbox { listing in listing.ids }
            
            #expect([] == inbox.listing.ids)
            #expect([] == inbox.messages)
            return server.commands
        }
        
        #expect([login, #"EXAMINE "INBOX""#, "LOGOUT"] == commands)
    }
    
    
    @Test
    func largeInboxIsListed() async throws {
        let listing = (1...5_000).map { "* \($0) FETCH (UID \($0 * 2))" }
        let header = Script.headerResponse(sequence: 5_000, uid: 10_000, header: "Subject: Newest\r\n\r\n")
        let script = Script.reading(messageCount: 5_000, listing: listing, headers: [header])
        
        let inbox = try await FakeImapServer.withServer(script: script) { server in
            try await provider(socketPath: server.socketPath).readInbox { listing in Array(listing.ids.suffix(1)) }
        }
        
        #expect(5_000 == inbox.listing.ids.count)
        #expect([Array("Newest".utf8)] == inbox.messages.map(\.subject))
    }
    
    
    @Test
    func largeHeadersDoNotStopTheRead() async throws {
        let recipients = (1...600).map { "Person \($0) <person\($0)@example.com>" }.joined(separator: ",\r\n ")
        let subject = String(repeating: "x", count: 5_000)
        let headers = [
            Script.headerResponse(sequence: 3, uid: 9, header: "To: \(recipients)\r\nSubject: \(subject)\r\n\r\n"),
            Script.headerResponse(sequence: 2, uid: 5, header: "Subject: Small\r\n\r\n"),
        ]
        
        let inbox = try await FakeImapServer.withServer(script: Script.reading(headers: headers)) { server in
            try await provider(socketPath: server.socketPath).readInbox { _ in [9, 5].map { MessageId(rawValue: $0) } }
        }
        
        #expect([600, 0] == inbox.messages.map(\.to.count))
        #expect([Array(subject.utf8), Array("Small".utf8)] == inbox.messages.map(\.subject))
    }
    
    
    @Test
    func headerAfterTheLimitIsCut() async throws {
        let padding = String(repeating: "y", count: FetchedMessages.maximumHeaderLength)
        let header = "From: first@example.com\r\nX-Padding: \(padding)\r\nTo: late@example.com\r\n\r\n"
        let script = Script.reading(headers: [Script.headerResponse(sequence: 3, uid: 9, header: header)])
        
        let inbox = try await FakeImapServer.withServer(script: script) { server in
            try await provider(socketPath: server.socketPath).readInbox { _ in [MessageId(rawValue: 9)] }
        }
        
        #expect([[MailAddress(name: nil, address: "first@example.com")]] == inbox.messages.map(\.from))
        #expect([[]] == inbox.messages.map(\.to))
    }
    
    
    @Test
    func messageWithoutHeaderHasEmptyFields() async throws {
        let headers = [#"* 3 FETCH (UID 9 INTERNALDATE "08-Dec-2026 14:02:11 -0700" BODY[HEADER.FIELDS (FROM TO SUBJECT)] NIL)"#]
        
        let inbox = try await FakeImapServer.withServer(script: Script.reading(headers: headers)) { server in
            try await provider(socketPath: server.socketPath).readInbox { _ in [MessageId(rawValue: 9)] }
        }
        
        #expect([InboxMessage(id: MessageId(rawValue: 9),
                              received: Date(timeIntervalSince1970: 1_796_763_731),
                              from: [],
                              to: [],
                              subject: nil)] == inbox.messages)
    }
    
    
    @Test
    func serverThatRefusesTheFieldListGivesTheWholeHeader() async throws {
        let header = "Received: from somewhere\r\nFrom: Ky <ky@example.com>\r\nDKIM-Signature: a=b\r\nSubject: Whole\r\n\r\n"
        let wholeHeader = Script.headerResponse(sequence: 3, uid: 9, header: header, section: "BODY[HEADER]")
        let script = Script.reading(headers: ["TAG BAD Unknown section"], wholeHeaders: [wholeHeader])
        
        let (inbox, commands) = try await FakeImapServer.withServer(script: script) { server in
            let inbox = try await provider(socketPath: server.socketPath).readInbox { _ in [MessageId(rawValue: 9)] }
            return (inbox, server.commands)
        }
        
        #expect([
            login,
            #"EXAMINE "INBOX""#,
            "UID FETCH 1:* (UID)",
            #"UID FETCH 9 (UID INTERNALDATE BODY.PEEK[HEADER.FIELDS ("FROM" "TO" "SUBJECT")])"#,
            "UID FETCH 9 (UID INTERNALDATE BODY.PEEK[HEADER])",
            "LOGOUT",
        ] == commands)
        #expect([[MailAddress(name: Array("Ky".utf8), address: "ky@example.com")]] == inbox.messages.map(\.from))
        #expect([Array("Whole".utf8)] == inbox.messages.map(\.subject))
    }
    
    
    @Test
    func refusedHeaderFetchIsAnError() async throws {
        try await FakeImapServer.withServer(script: Script.reading(headers: ["TAG NO Mailbox busy"])) { server in
            await #expect(throws: MailError.serverRefused(command: "UID FETCH", reason: "Mailbox busy")) {
                try await provider(socketPath: server.socketPath).readInbox { listing in listing.ids }
            }
        }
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
                                                          reason: "The server refused the connection: Too many connections")) {
                try await provider(socketPath: server.socketPath).readInbox { listing in listing.ids }
            }
        }
    }
    
    
    @Test
    func greetingThatLogsInForAutomailIsRefused() async throws {
        let commands = try await FakeImapServer.withServer(greeting: "* PREAUTH Logged in as someone", script: { _ in [] }) { server in
            let error = await #expect(throws: MailError.self) {
                try await provider(socketPath: server.socketPath).readInbox { listing in listing.ids }
            }
            
            guard case .cannotConnect(server: "the test server", reason: _)? = error else {
                Issue.record("Expected cannotConnect, but got \(String(describing: error))")
                return server.commands
            }
            
            return server.commands
        }
        
        #expect([] == commands)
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
    func emptyPlanDoesNotConnect() async throws {
        let report = try await provider(socketPath: "/tmp/automail-no-such-server.sock").move([], inboxVersion: 7)
        
        #expect([] == report.results)
    }
    
    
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
    func moveToAMailboxFromTheSettingsUsesTheSameSafeCommands() async throws {
        let listResponse = #"* LIST (\HasNoChildren) "/" "Archive"\#r\#n* LIST (\HasNoChildren) "/" "Receipts""#
        let script = Script.moving(capabilities: "IMAP4rev1 UIDPLUS", listResponse: listResponse)
        let moves = [PlannedMove(action: .move(mailboxKey: "receipts"), mailbox: "Receipts", ids: [3, 5].map { MessageId(rawValue: $0) })]
        let (report, commands) = try await FakeImapServer.withServer(script: script) { server in
            (try await provider(socketPath: server.socketPath).move(moves, inboxVersion: 7), server.commands)
        }
        
        #expect([login, #"LIST "" "*""#, #"SELECT "INBOX""#,
                 #"UID COPY 3,5 "Receipts""#, #"UID STORE 3,5 +FLAGS.SILENT (\Deleted)"#, "UID EXPUNGE 3,5",
                 "LOGOUT"] == commands)
        #expect(report.isComplete)
    }
    
    
    @Test
    func missingMailboxFromTheSettingsChangesNothing() async throws {
        let script = Script.moving(capabilities: "IMAP4rev1 UIDPLUS")
        let moves = self.moves + [PlannedMove(action: .move(mailboxKey: "receipts"), mailbox: "Receipts", ids: [MessageId(rawValue: 7)])]
        let commands = try await FakeImapServer.withServer(script: script) { server in
            await #expect(throws: MailError.missingMailbox(name: "Receipts")) {
                try await provider(socketPath: server.socketPath).move(moves, inboxVersion: 7)
            }
            
            return server.commands
        }
        
        #expect([login, #"LIST "" "*""#, "LOGOUT"] == commands)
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
    
    /// A `FETCH` response with a header, as a server sends it: the header is a literal (`{count}`, a line break, and the bytes).
    ///
    /// - Parameters:
    ///   - sequence: The sequence number of the message
    ///   - uid: The UID of the message
    ///   - internalDate: When the server received the message
    ///   - header: The raw header, with CRLF line breaks and the empty line at the end
    ///   - section: The name of the section, as the server gives it
    static func headerResponse(sequence: Int,
                               uid: Int,
                               internalDate: String = "08-Dec-2026 14:02:11 -0700",
                               header: String,
                               section: String = "BODY[HEADER.FIELDS (FROM TO SUBJECT)]") -> String {
        #"* \#(sequence) FETCH (UID \#(uid) INTERNALDATE "\#(internalDate)" \#(section) {\#(header.utf8.count)}"#
            + "\r\n" + header + ")"
    }
    
    
    /// A server for reading. By default, its inbox has the messages 3, 5, and 9, and it gives the headers of 9 and 5.
    ///
    /// - Parameters:
    ///   - messageCount: The number in the `EXISTS` response
    ///   - listing: The response lines to `UID FETCH 1:* (UID)`, without the tagged response
    ///   - headers: The response lines to the `FETCH` of the header fields. A line that starts with `TAG` replaces the tagged `OK`
    ///   - wholeHeaders: The response lines to the `FETCH` of the whole header
    static func reading(messageCount: Int = 3,
                        listing: [String] = ["* 1 FETCH (UID 3)", "* 2 FETCH (UID 5)", "* 3 FETCH (UID 9)"],
                        headers: [String] = defaultHeaders,
                        wholeHeaders: [String] = []) -> @Sendable (String) -> [String] {
        { command in
            switch command {
            case let login where login.hasPrefix("LOGIN "):
                return ["TAG OK [CAPABILITY IMAP4rev1 UIDPLUS] Logged in"]
                
            case #"EXAMINE "INBOX""#:
                return ["* \(messageCount) EXISTS", "* OK [UIDVALIDITY 7] UIDs valid", "TAG OK [READ-ONLY] EXAMINE completed"]
                
            case "UID FETCH 1:* (UID)":
                return listing + ["TAG OK FETCH completed"]
                
            case let fetch where fetch.hasPrefix("UID FETCH ") && fetch.contains("HEADER.FIELDS"):
                return (headers.last?.hasPrefix("TAG ") ?? false) ? headers : headers + ["TAG OK FETCH completed"]
                
            case let fetch where fetch.hasPrefix("UID FETCH ") && fetch.hasSuffix("BODY.PEEK[HEADER])"):
                return wholeHeaders + ["TAG OK FETCH completed"]
                
            default:
                return ["TAG BAD Unexpected command"]
            }
        }
    }
    
    
    /// The headers of messages 9 and 5, after `FETCH` responses about other changes, which Automail must ignore.
    static let defaultHeaders = [
        #"* 3 FETCH (FLAGS (\Seen))"#,
        "* 4 FETCH (UID 77 FLAGS ())",
        headerResponse(sequence: 3,
                       uid: 9,
                       header: "From: dbrand <hello@dbrand.com>\r\nTo: ky@icloud.com\r\nSubject: =?UTF-8?Q?Robot_camo?= is back\r\n\r\n"),
        headerResponse(sequence: 2,
                       uid: 5,
                       internalDate: "07-Dec-2026 09:00:00 +0000",
                       header: "From: noreply@example.com\r\nTo: undisclosed-recipients:;\r\n\r\n"),
    ]
    
    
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
