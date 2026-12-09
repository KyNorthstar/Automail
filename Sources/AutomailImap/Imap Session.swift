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
    /// - Throws: ``MailError/loginRefused(reason:)`` if the server refuses the user name or the password
    static func logIn(connection: IMAPConnection,
                      greeting: IMAPConnection.Greeting,
                      serverName: String,
                      username: String,
                      password: String) async throws -> Self {
        let greetingStatus = ImapStatus(greeting.status)
        guard greetingStatus.isOk else {
            throw MailError.cannotConnect(server: serverName, reason: "The server sent \(greetingStatus.text)")
        }
        
        let unauthenticated = Self(connection: connection, serverName: serverName, capabilities: [])
        let login = try await unauthenticated.sendWithoutCheck(.login(username: username, password: password))
        
        guard login.status.isOk else {
            throw MailError.loginRefused(reason: login.status.text)
        }
        
        if let capabilities = login.status.capabilities ?? login.responses.lazy.compactMap(\.capabilities).first {
            return Self(connection: connection, serverName: serverName, capabilities: capabilities)
        }
        else {
            let capabilities = try await unauthenticated.send(.capability).lazy.compactMap(\.capabilities).first
            return Self(connection: connection, serverName: serverName, capabilities: capabilities ?? [])
        }
    }
    
    
    /// Ends the session. A failure here does not matter, because the work is complete.
    func logOut() async {
        _ = try? await sendWithoutCheck(.logout)
    }
}



// MARK: - Inbox

extension ImapSession {
    
    /// Opens the inbox, and gives its version (UIDVALIDITY).
    ///
    /// - Parameter readOnly: `true` to use `EXAMINE`, which cannot change the inbox; `false` to use `SELECT`, which is necessary to move messages
    func openInbox(readOnly: Bool) async throws -> UInt32 {
        let responses = try await send(readOnly ? .examineInbox : .selectInbox)
        let versions = responses.compactMap(\.uidValidity)
        
        guard let version = versions.last else {
            throw MailError.unexpectedResponse(reason: "The server did not give the UIDVALIDITY of the inbox.")
        }
        
        return version
    }
    
    
    /// The identifiers of all messages in the open inbox.
    func allMessageIds() async throws -> [MessageId] {
        try await send(.searchAllMessages)
            .flatMap(\.searchedIds)
            .map { MessageId(rawValue: $0.rawValue) }
    }
    
    
    /// The header fields of the given messages in the open inbox.
    ///
    /// A message that left the inbox after the search is not in the result.
    func headers(of ids: [MessageId]) async throws -> [MessageId : InboxMessage] {
        guard let uids = UIDSetNonEmpty(ids) else {
            return [:]
        }
        
        let responses = try await send(.fetchHeaders(uids: uids))
        var attributesById: [MessageId : [MessageAttribute]] = [:]
        var current: [MessageAttribute] = []
        
        for case .fetch(let fetch) in responses {
            switch fetch {
            case .start(_):
                current = []
                
            case .startUID(let uid):
                current = [.uid(uid)]
                
            case .simpleAttribute(let attribute):
                current.append(attribute)
                
            case .finish:
                if let uid = current.uid, uids.set.contains(uid) {
                    attributesById[MessageId(rawValue: uid.rawValue), default: []] += current
                }
                
                current = []
                
            case .streamingBegin, .streamingBytes, .streamingEnd:
                break
            }
        }
        
        return attributesById.mapValues(InboxMessage.init(attributes:))
            .compactMapValues { $0 }
    }
}



// MARK: - Mailboxes and moves

extension ImapSession {
    
    /// All mailboxes on the server.
    func mailboxes() async throws -> [ListedMailbox] {
        try await send(.listMailboxes).compactMap(\.listedMailbox)
    }
    
    
    /// Moves messages from the open inbox to another mailbox.
    ///
    /// - Throws: ``MailError``. ``MailError/copiedButNotRemoved(mailbox:reason:)`` means that the messages are in both mailboxes
    func move(_ ids: [MessageId], to mailbox: ListedMailbox, method: MoveMethod) async throws {
        guard let uids = UIDSetNonEmpty(ids) else {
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
    
    /// Sends a command, and gives the responses before its tagged response.
    ///
    /// - Throws: ``MailError/serverRefused(command:reason:)`` if the server answers `NO` or `BAD`
    @discardableResult
    func send(_ command: SafeCommand) async throws -> [Response] {
        let result = try await sendWithoutCheck(command)
        
        guard result.status.isOk else {
            throw MailError.serverRefused(command: command.name, reason: result.status.text)
        }
        
        return result.responses
    }
    
    
    /// Sends a command, and gives all of its responses, also if the server refuses it.
    ///
    /// - Throws: ``MailError/cannotConnect(server:reason:)`` if the connection fails
    func sendWithoutCheck(_ command: SafeCommand) async throws -> (status: ImapStatus, responses: [Response]) {
        do {
            return try await connection.send(command.command) { _, responses in
                var untagged: [Response] = []
                let tagged = try await responses.forEach { response in
                    if case .tagged = response {
                        return
                    }
                    
                    untagged.append(response)
                }
                
                return (status: ImapStatus(tagged.state), responses: untagged)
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
/// Automail must not delete a message permanently, send mail, read a message body, or mark a message as read.
/// These commands cannot do those things:
/// - `EXAMINE` opens the inbox as read-only, so reading the headers changes nothing.
/// - `UID FETCH` asks only for `UID`, `INTERNALDATE`, and `ENVELOPE`. None of these reads a body or sets `\Seen` (RFC 3501, section 6.4.5).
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
    
    /// `UID SEARCH ALL`.
    case searchAllMessages
    
    /// `UID FETCH` of `UID`, `INTERNALDATE`, and `ENVELOPE`.
    case fetchHeaders(uids: UIDSetNonEmpty)
    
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
            
        case .searchAllMessages:
            .uidSearch(key: .all)
            
        case .fetchHeaders(uids: let uids):
            .uidFetch(.set(uids), [.uid, .internalDate, .envelope], [])
            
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
            
        case .searchAllMessages:
            "UID SEARCH ALL"
            
        case .fetchHeaders(uids: _):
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
    /// - Throws: ``MailError/cannotMoveSafely`` if the server supports neither `MOVE` nor `UIDPLUS`. Without `UIDPLUS`, only `EXPUNGE` can remove a copied message, and it also removes the `\Deleted` messages of other programs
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
    /// A mailbox whose bytes are the name in UTF-8 comes first. Next is a mailbox whose decoded name is the same.
    ///
    /// - Throws: ``MailError/missingMailbox(name:)`` if no mailbox that can receive messages has this name
    func mailbox(named name: String) throws -> ListedMailbox {
        let candidates = filter(\.canReceive)
        
        guard let mailbox = candidates.first(where: { [UInt8](name.utf8) == $0.name.bytes })
                ?? candidates.first(where: { name == $0.displayName })
            else {
                throw MailError.missingMailbox(name: name)
        }
        
        return mailbox
    }
}



// MARK: - Responses

/// The state of a greeting or a tagged response.
struct ImapStatus {
    
    /// Whether the server answered `OK` (or `PREAUTH` in a greeting).
    let isOk: Bool
    
    /// The text that the server gave, e.g. `"[AUTHENTICATIONFAILED] Invalid credentials"`.
    let text: String
    
    /// The capabilities in the response code, if there are some.
    let capabilities: [Capability]?
    
    
    /// The status of a tagged response.
    init(_ state: TaggedResponse.State) {
        switch state {
        case .ok(let text):
            self.init(isOk: true, responseText: text)
            
        case .no(let text):
            self.init(isOk: false, responseText: text)
            
        case .bad(let text):
            self.init(isOk: false, responseText: text)
        }
    }
    
    
    /// The status of a greeting.
    init(_ status: UntaggedStatus) {
        switch status {
        case .ok(let text), .preauth(let text):
            self.init(isOk: true, responseText: text)
            
        case .no(let text), .bad(let text), .bye(let text):
            self.init(isOk: false, responseText: text)
        }
    }
    
    
    /// Reads the text and the response code.
    private init(isOk: Bool, responseText: ResponseText) {
        self.isOk = isOk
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
    
    
    /// The identifiers in this response to `UID SEARCH`, or nothing.
    var searchedIds: [UID] {
        if case .untagged(.mailboxData(.search(let ids, _))) = self {
            ids.map(UID.init)
        }
        else {
            []
        }
    }
    
    
    /// The mailbox in this response to `LIST`, if it gives one.
    var listedMailbox: ListedMailbox? {
        guard case .untagged(.mailboxData(.list(let info))) = self else {
            return nil
        }
        
        let separator = info.path.pathSeparator.map(String.init) ?? ""
        let displayName = info.path.displayStringComponents(omittingEmptySubsequences: false).joined(separator: separator)
        let isFolderOnly = info.attributes.contains(.noSelect) || info.attributes.contains(.nonExistent)
        
        return ListedMailbox(name: info.path.name,
                             displayName: displayName,
                             canReceive: false == isFolderOnly && false == info.path.name.isInbox)
    }
}



private extension UIDSetNonEmpty {
    
    /// The set of the given messages, or `nil` if there are none.
    init?(_ ids: [MessageId]) {
        self.init(set: UIDSet(ids.map { UID(rawValue: $0.rawValue) }))
    }
}



private extension Array<MessageAttribute> {
    
    /// The UID in these attributes, if there is one.
    var uid: UID? {
        lazy.compactMap { attribute in
            if case .uid(let uid) = attribute {
                uid
            }
            else {
                nil
            }
        }.first
    }
}
