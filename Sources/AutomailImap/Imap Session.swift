//
//  Imap Session.swift
//  Automail
//
//  Created by Ky directing Claude Opus 5.5 on 2026-12-08.
//

import AutomailCore
import IMAPCommands
import NIOCore
import NIOIMAP



/// A logged-in IMAP connection that sends only ``SafeCommand`` values.
struct ImapSession {
    
    /// The connection after `LOGIN`.
    private let connection: IMAPConnection
    
    /// The name of the server in messages to the user.
    private let serverName: String
    
    /// What the server can do, from the response to `LOGIN`, or from `CAPABILITY`.
    let capabilities: [Capability]
    
    
    /// Logs in to a new connection.
    ///
    /// - Throws: ``MailError/cannotConnect(server:reason:)`` if the greeting of the server does not accept the connection,
    ///   and ``MailError/loginRefused(reason:)`` if the server refuses the user name or the password
    static func logIn(connection: IMAPConnection,
                      greeting: IMAPConnection.Greeting,
                      serverName: String,
                      username: String,
                      password: String) async throws -> Self {
        switch greeting.status {
        case .ok(_):
            break
            
        case .preauth(_):
            throw MailError.cannotConnect(server: serverName,
                                          reason: "The server logged in before Automail sent the user name. Automail uses only the account in its settings.")
            
        case .no(let text), .bad(let text), .bye(let text):
            throw MailError.cannotConnect(server: serverName, reason: "The server refused the connection: \(text.text)")
        }
        
        let unauthenticated = Self(connection: connection, serverName: serverName, capabilities: [])
        var untaggedCapabilities: [Capability]?
        let login = try await unauthenticated.sendWithoutCheck(.login(username: username, password: password)) { response in
            untaggedCapabilities = untaggedCapabilities ?? response.capabilities
        }
        
        guard login.isOk else {
            throw MailError.loginRefused(reason: login.text)
        }
        
        if let capabilities = login.capabilities ?? untaggedCapabilities {
            return Self(connection: connection, serverName: serverName, capabilities: capabilities)
        }
        else {
            var capabilities: [Capability] = []
            try await unauthenticated.send(.capability) { response in
                capabilities += response.capabilities ?? []
            }
            
            return Self(connection: connection, serverName: serverName, capabilities: capabilities)
        }
    }
    
    
    /// Ends the session. A failure here does not matter, because the work is complete.
    func logOut() async {
        _ = try? await sendWithoutCheck(.logout)
    }
}



// MARK: - Inbox

extension ImapSession {
    
    /// The inbox after `EXAMINE` or `SELECT`.
    struct OpenedInbox {
        
        /// The UIDVALIDITY of the inbox, which ``InboxListing/version`` uses.
        let version: UInt32
        
        /// The number of messages in the inbox (`EXISTS`), or `nil` if the server did not give it.
        let messageCount: Int?
    }
    
    
    /// Opens the inbox.
    ///
    /// - Parameter readOnly: `true` to use `EXAMINE`, which cannot change the inbox; `false` to use `SELECT`, which is necessary to move messages
    /// - Throws: ``MailError/unexpectedResponse(reason:)`` if the server does not give the UIDVALIDITY
    func openInbox(readOnly: Bool) async throws -> OpenedInbox {
        var version: UInt32?
        var messageCount: Int?
        
        try await send(readOnly ? .examineInbox : .selectInbox) { response in
            version = response.uidValidity ?? version
            messageCount = response.messageCount ?? messageCount
        }
        
        guard let version else {
            throw MailError.unexpectedResponse(reason: "The server did not give the UIDVALIDITY of the inbox.")
        }
        
        return OpenedInbox(version: version, messageCount: messageCount)
    }
    
    
    /// The identifiers of all messages in the open inbox, from the oldest to the newest.
    ///
    /// This uses `UID FETCH 1:* (UID)`, and not `UID SEARCH ALL`.
    /// The response to `SEARCH` is one line with all identifiers, and the IMAP library refuses a line that is too long, e.g. for an inbox with many thousands of messages.
    /// The response to `FETCH` is one short line for each message.
    ///
    /// - Parameter messageCount: The number of messages from ``openInbox(readOnly:)``. If it is `0`, this sends nothing, because there is nothing to list
    func allMessageIds(messageCount: Int?) async throws -> [MessageId] {
        if 0 == messageCount {
            return []
        }
        
        var ids = Set<MessageId>()
        try await send(.listMessageIds) { response in
            if let uid = response.fetchedUid {
                ids.insert(MessageId(rawValue: uid.rawValue))
            }
        }
        
        return ids.sorted()
    }
    
    
    /// The given messages in the open inbox, with their header fields.
    ///
    /// This asks only for the `From`, `To`, and `Subject` fields.
    /// If the server says that this request is a bad command, it asks for the whole header, and reads the same fields from it.
    /// A message that left the inbox after Automail listed it is not in the result.
    func messages(_ ids: [MessageId]) async throws -> [MessageId : InboxMessage] {
        if let uids = UIDSetNonEmpty(ids) {
            var fetched = FetchedMessages(requested: uids)
            let status = try await sendWithoutCheck(.fetchHeaderFields(uids: uids)) { fetched.add($0) }
            
            if status.isBad {
                fetched = FetchedMessages(requested: uids)
                try await send(.fetchHeader(uids: uids)) { fetched.add($0) }
            }
            else if false == status.isOk {
                throw MailError.serverRefused(command: SafeCommand.fetchHeaderFields(uids: uids).name, reason: status.text)
            }
            
            return fetched.messages
        }
        else {
            return [:]
        }
    }
}



// MARK: - Mailboxes and moves

extension ImapSession {
    
    /// All mailboxes on the server.
    func mailboxes() async throws -> [ListedMailbox] {
        var mailboxes: [ListedMailbox] = []
        try await send(.listMailboxes) { response in
            if let mailbox = response.listedMailbox {
                mailboxes.append(mailbox)
            }
        }
        
        return mailboxes
    }
    
    
    /// Moves messages from the open inbox to another mailbox.
    ///
    /// - Throws: ``MailError``. ``MailError/copiedButNotRemoved(mailbox:reason:)`` means that the messages are in both mailboxes
    func move(_ ids: [MessageId], to mailbox: ListedMailbox, method: MoveMethod) async throws {
        guard let uids = UIDSetNonEmpty(ids) else {
            assertionFailure("A planned move has no messages")
            return
        }
        
        switch method {
        case .move:
            try await send(.move(uids: uids, mailbox: mailbox.name))
            
        case .copyThenExpunge:
            try await send(.copy(uids: uids, mailbox: mailbox.name))
            
            do {
                try await send(.markDeleted(uids: uids))
                try await send(.expunge(uids: uids))
            }
            catch let error as MailError {
                throw MailError.copiedButNotRemoved(mailbox: mailbox.displayName, reason: error.description)
            }
        }
    }
}



// MARK: - Sending

private extension ImapSession {
    
    /// Sends a command, and gives each response before its tagged response to `handle`.
    ///
    /// - Throws: ``MailError/serverRefused(command:reason:)`` if the server answers `NO` or `BAD`
    func send(_ command: SafeCommand, handling handle: (Response) -> Void = { _ in }) async throws {
        let status = try await sendWithoutCheck(command, handling: handle)
        
        guard status.isOk else {
            throw MailError.serverRefused(command: command.name, reason: status.text)
        }
    }
    
    
    /// Sends a command, gives each response before its tagged response to `handle`, and gives the status of the tagged response.
    ///
    /// The responses go to `handle` one at a time, and are not kept, so a response with many parts uses little memory.
    ///
    /// - Throws: ``MailError/cannotConnect(server:reason:)`` if the connection fails
    func sendWithoutCheck(_ command: SafeCommand, handling handle: (Response) -> Void = { _ in }) async throws -> ImapStatus {
        do {
            return try await connection.send(command.command) { _, responses in
                let tagged = try await responses.forEach { response in
                    if case .tagged(_) = response {
                        return
                    }
                    
                    handle(response)
                }
                
                return ImapStatus(tagged.state)
            }
        }
        catch {
            throw MailError.cannotConnect(server: serverName, reason: "\(error)")
        }
    }
}



// MARK: - Safe commands

/// The only IMAP commands that Automail sends.
///
/// Automail must not delete a message permanently, send mail, read the body of a message, or mark a message as read.
/// These commands cannot do those things:
/// - `EXAMINE` opens the inbox as read-only, so reading the list and the headers changes nothing.
/// - `UID FETCH` asks only for `UID`, `INTERNALDATE`, and the header: `BODY.PEEK[HEADER.FIELDS (FROM TO SUBJECT)]`, or `BODY.PEEK[HEADER]` if the server refuses the list of fields.
///   The header is not the body, and `PEEK` does not set `\Seen` (RFC 3501, section 6.4.5).
/// - `UID STORE` adds only `\Deleted`, and `UID EXPUNGE` (RFC 4315) removes only the given messages. ``ImapSession/move(_:to:method:)`` sends them only after `UID COPY` succeeded.
///
/// There is no case for `EXPUNGE` without `UID`, which removes every message with `\Deleted`, also messages of other programs.
enum SafeCommand {
    
    /// `LOGIN`.
    case login(username: String, password: String)
    
    /// `CAPABILITY`.
    case capability
    
    /// `EXAMINE INBOX`: opens the inbox as read-only.
    case examineInbox
    
    /// `SELECT INBOX`: opens the inbox to move messages.
    case selectInbox
    
    /// `UID FETCH 1:* (UID)`: the identifiers of all messages.
    case listMessageIds
    
    /// `UID FETCH` of `UID`, `INTERNALDATE`, and `BODY.PEEK[HEADER.FIELDS (FROM TO SUBJECT)]`.
    case fetchHeaderFields(uids: UIDSetNonEmpty)
    
    /// `UID FETCH` of `UID`, `INTERNALDATE`, and `BODY.PEEK[HEADER]`, for a server that refuses ``fetchHeaderFields(uids:)`` as a bad command.
    case fetchHeader(uids: UIDSetNonEmpty)
    
    /// `LIST "" "*"`: all mailboxes.
    case listMailboxes
    
    /// `UID MOVE` (RFC 6851).
    case move(uids: UIDSetNonEmpty, mailbox: MailboxName)
    
    /// `UID COPY`.
    case copy(uids: UIDSetNonEmpty, mailbox: MailboxName)
    
    /// `UID STORE +FLAGS.SILENT (\Deleted)`.
    case markDeleted(uids: UIDSetNonEmpty)
    
    /// `UID EXPUNGE` (RFC 4315).
    case expunge(uids: UIDSetNonEmpty)
    
    /// `LOGOUT`.
    case logout
    
    
    /// The names of the header fields that Automail reads.
    static let headerFieldNames = ["FROM", "TO", "SUBJECT"]
    
    
    /// The command for the IMAP library.
    var command: Command {
        switch self {
        case .login(username: let username, password: let password):
            .login(username: username, password: password)
            
        case .capability:
            .capability
            
        case .examineInbox:
            .examine(.inbox)
            
        case .selectInbox:
            .select(.inbox)
            
        case .listMessageIds:
            .uidFetch(.set(.all), [.uid], [])
            
        case .fetchHeaderFields(uids: let uids):
            .uidFetch(.set(uids), [.uid, .internalDate, .bodySection(peek: true, SectionSpecifier(kind: .headerFields(Self.headerFieldNames)), nil)], [])
            
        case .fetchHeader(uids: let uids):
            .uidFetch(.set(uids), [.uid, .internalDate, .bodySection(peek: true, SectionSpecifier(kind: .header), nil)], [])
            
        case .listMailboxes:
            .list(nil, reference: MailboxName([]), .mailbox(ByteBuffer(string: "*")))
            
        case .move(uids: let uids, mailbox: let mailbox):
            .uidMove(.set(uids), mailbox)
            
        case .copy(uids: let uids, mailbox: let mailbox):
            .uidCopy(.set(uids), mailbox)
            
        case .markDeleted(uids: let uids):
            .uidStore(.set(uids), [], .flags(.add(silent: true, list: [.deleted])))
            
        case .expunge(uids: let uids):
            .uidExpunge(.set(uids))
            
        case .logout:
            .logout
        }
    }
    
    
    /// The name of the command in messages to the user, e.g. `"UID MOVE"`.
    var name: String {
        switch self {
        case .login(username: _, password: _):
            "LOGIN"
            
        case .capability:
            "CAPABILITY"
            
        case .examineInbox:
            "EXAMINE INBOX"
            
        case .selectInbox:
            "SELECT INBOX"
            
        case .listMessageIds, .fetchHeaderFields(uids: _), .fetchHeader(uids: _):
            "UID FETCH"
            
        case .listMailboxes:
            "LIST"
            
        case .move(uids: _, mailbox: _):
            "UID MOVE"
            
        case .copy(uids: _, mailbox: _):
            "UID COPY"
            
        case .markDeleted(uids: _):
            "UID STORE"
            
        case .expunge(uids: _):
            "UID EXPUNGE"
            
        case .logout:
            "LOGOUT"
        }
    }
}



/// How a session moves messages, which depends on what the server can do.
enum MoveMethod: Equatable {
    
    /// `UID MOVE` (RFC 6851), which moves in one step.
    case move
    
    /// `UID COPY`, then `UID STORE` of `\Deleted`, then `UID EXPUNGE` of the same messages (RFC 4315).
    ///
    /// iCloud Mail needs this, because it does not support `MOVE`.
    case copyThenExpunge
    
    
    /// The safest method that the server supports.
    ///
    /// - Throws: ``MailError/cannotMoveSafely`` if the server supports neither `MOVE` nor `UIDPLUS`.
    ///   Without `UIDPLUS`, only `EXPUNGE` can remove a copied message, and it also removes the `\Deleted` messages of other programs
    init(capabilities: [Capability]) throws {
        if capabilities.contains(.move) {
            self = .move
        }
        else if capabilities.contains(.uidPlus) {
            self = .copyThenExpunge
        }
        else {
            throw MailError.cannotMoveSafely
        }
    }
}



/// A mailbox in the response to `LIST`.
struct ListedMailbox: Equatable {
    
    /// The name for commands, as the server gives it.
    let name: MailboxName
    
    /// The name as text, e.g. `"Deleted Messages"` or `"[Gmail]/Spam"`. Mailbox names in the settings use this form.
    let displayName: String
    
    /// Whether the mailbox can receive messages: it is not `INBOX`, and it is not only a folder for other mailboxes (`\Noselect`).
    let canReceive: Bool
}



extension Array<ListedMailbox> {
    
    /// The mailbox with the given name from the settings.
    ///
    /// A mailbox whose name has the same bytes as the given name in UTF-8 comes first. Next is a mailbox whose decoded name is the same.
    ///
    /// - Throws: ``MailError/missingMailbox(name:)`` if no mailbox that can receive messages has this name
    func mailbox(named name: String) throws -> ListedMailbox {
        let candidates = filter(\.canReceive)
        
        if let sameBytes = candidates.first(where: { [UInt8](name.utf8) == $0.name.bytes }) {
            return sameBytes
        }
        else if let sameText = candidates.first(where: { name == $0.displayName }) {
            return sameText
        }
        else {
            throw MailError.missingMailbox(name: name)
        }
    }
}



// MARK: - Responses

/// The state of a tagged response.
struct ImapStatus {
    
    /// Whether the server answered `OK`.
    let isOk: Bool
    
    /// Whether the server answered `BAD`: it did not understand the command, or the command is not valid at this time.
    let isBad: Bool
    
    /// The text that the server gave, e.g. `"Invalid credentials"`.
    let text: String
    
    /// The capabilities in the response code, if there are some.
    let capabilities: [Capability]?
    
    
    /// The status of a tagged response.
    init(_ state: TaggedResponse.State) {
        let responseText: ResponseText
        
        switch state {
        case .ok(let text):
            (isOk, isBad, responseText) = (true, false, text)
            
        case .no(let text):
            (isOk, isBad, responseText) = (false, false, text)
            
        case .bad(let text):
            (isOk, isBad, responseText) = (false, true, text)
        }
        
        self.text = responseText.text
        
        if case .capability(let capabilities) = responseText.code {
            self.capabilities = capabilities
        }
        else {
            self.capabilities = nil
        }
    }
}



private extension Response {
    
    /// The capabilities in this response, if it gives them.
    var capabilities: [Capability]? {
        switch self {
        case .untagged(.capabilityData(let capabilities)):
            capabilities
            
        case .untagged(.conditionalState(.ok(let text))):
            if case .capability(let capabilities) = text.code {
                capabilities
            }
            else {
                nil
            }
            
        default:
            nil
        }
    }
    
    
    /// The UIDVALIDITY in this response, if it gives it.
    var uidValidity: UInt32? {
        if case .untagged(.conditionalState(.ok(let text))) = self, case .uidValidity(let validity) = text.code {
            UInt32(validity)
        }
        else {
            nil
        }
    }
    
    
    /// The number of messages in this `EXISTS` response, if it is one.
    var messageCount: Int? {
        if case .untagged(.mailboxData(.exists(let count))) = self {
            count
        }
        else {
            nil
        }
    }
    
    
    /// The UID in this part of a `FETCH` response, if it gives one.
    var fetchedUid: UID? {
        switch self {
        case .fetch(.startUID(let uid)), .fetch(.simpleAttribute(.uid(let uid))):
            uid
            
        default:
            nil
        }
    }
    
    
    /// The mailbox in this response to `LIST`, if it gives one.
    var listedMailbox: ListedMailbox? {
        if case .untagged(.mailboxData(.list(let info))) = self {
            let separator = info.path.pathSeparator.map(String.init) ?? ""
            let displayName = info.path.displayStringComponents(omittingEmptySubsequences: false).joined(separator: separator)
            let isFolderOnly = info.attributes.contains(.noSelect) || info.attributes.contains(.nonExistent)
            
            return ListedMailbox(name: info.path.name,
                                 displayName: displayName,
                                 canReceive: false == isFolderOnly && false == info.path.name.isInbox)
        }
        else {
            return nil
        }
    }
}



private extension UIDSetNonEmpty {
    
    /// The set of the given messages, or `nil` if there are none.
    init?(_ ids: [MessageId]) {
        self.init(set: UIDSet(ids.map { UID(rawValue: $0.rawValue) }))
    }
}
