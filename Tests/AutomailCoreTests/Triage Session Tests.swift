import Foundation
import Testing

import AutomailCore



/// Protects the steps of one run: no message moves before the user approves, and a stop at any step changes nothing.
struct TriageSessionTests {
    
    /// The account of the test settings.
    private let account = "ky@icloud.com at imap.mail.me.com"
    
    
    /// Settings with a username and a batch size of 3.
    private var configuration: Configuration {
        var configuration = Configuration.default
        configuration.server.username = "ky@icloud.com"
        configuration.batchSize = 3
        return configuration
    }
    
    
    /// A session with the given test doubles, and with ``configuration`` if `customConfiguration` is `nil`.
    private func session(provider: FakeMailProvider,
                         clipboard: FakeClipboard,
                         console: FakeConsole,
                         keptStore: FakeKeptStore = FakeKeptStore(),
                         configuration customConfiguration: Configuration? = nil) -> TriageSession {
        TriageSession(configuration: customConfiguration ?? configuration,
                      provider: provider,
                      clipboard: clipboard,
                      console: console,
                      keptStore: keptStore,
                      clock: { Date(timeIntervalSince1970: 1_796_767_500) },
                      timeZone: TimeZone(identifier: "America/Denver") ?? .gmt)
    }
    
    
    /// The batch identifier of the test clock.
    private let batchId = "2026-12-08T150500-0700"
    
    
    @Test
    func approvedPlanMovesMessagesAndRemembersKeptOnes() async throws {
        let provider = FakeMailProvider(inboxIds: Array(1...5))
        let clipboard = FakeClipboard(pastes: ["automail/1.1.0 \(batchId)\n1 archive\n2 junk\n3 alert\nend"])
        let console = FakeConsole(lines: ["", "y"])
        let keptStore = FakeKeptStore(saved: KeptMessages(account: account, inboxVersion: 7, ids: [MessageId(rawValue: 4)]))
        
        let outcome = try await session(provider: provider, clipboard: clipboard, console: console, keptStore: keptStore).run()
        
        #expect([5, 3, 2].map { MessageId(rawValue: $0) } == provider.chosenIds)
        #expect(true == clipboard.copiedTexts.first?.contains(#""batch":"\#(batchId)""#))
        #expect([
            PlannedMove(action: .archive, mailbox: "Archive", ids: [MessageId(rawValue: 5)]),
            PlannedMove(action: .junk, mailbox: "Junk", ids: [MessageId(rawValue: 3)]),
        ] == provider.movedPlans.first)
        #expect([7] == provider.movedVersions)
        #expect([2, 4].map { MessageId(rawValue: $0) } == keptStore.saved?.ids.sorted())
        #expect(.done(report: provider.report(for: provider.movedPlans[0])) == outcome)
        #expect(console.output.contains { $0.hasPrefix("Claude's plan for 3 messages:") })
        #expect(console.output.contains("Moved 1 message to \"Archive\".\nMoved 1 message to \"Junk\"."))
    }
    
    
    @Test
    func acceptedMoveActionMovesToItsMailbox() async throws {
        var configuration = configuration
        configuration.mailboxes.custom = ["receipts": "Receipts"]
        configuration.acceptedActions = TriageAction.builtIns + [.move(mailboxKey: "receipts")]
        let provider = FakeMailProvider(inboxIds: Array(1...5))
        let clipboard = FakeClipboard(pastes: ["automail/1.1.0 \(batchId)\n1 move:receipts\n2 archive\n3 keep\nend"])
        let console = FakeConsole(lines: ["", "y"])
        
        _ = try await session(provider: provider, clipboard: clipboard, console: console, configuration: configuration).run()
        
        #expect(true == clipboard.copiedTexts.first?.contains(#""accept-actions":["alert","keep","archive","junk","trash","move:receipts"]"#))
        #expect([
            PlannedMove(action: .archive, mailbox: "Archive", ids: [MessageId(rawValue: 4)]),
            PlannedMove(action: .move(mailboxKey: "receipts"), mailbox: "Receipts", ids: [MessageId(rawValue: 5)]),
        ] == provider.movedPlans.first)
        #expect(console.output.contains { $0.contains("Move (receipts): 1 message moves to \"Receipts\"") })
        #expect(console.output.contains("Moved 1 message to \"Archive\".\nMoved 1 message to \"Receipts\"."))
    }
    
    
    @Test
    func emptyInboxStopsBeforeTheClipboard() async throws {
        let clipboard = FakeClipboard(pastes: [])
        let outcome = try await session(provider: FakeMailProvider(inboxIds: []),
                                        clipboard: clipboard,
                                        console: FakeConsole(lines: [])).run()
        
        #expect(.noMessages == outcome)
        #expect([] == clipboard.copiedTexts)
    }
    
    
    @Test(arguments: [
        ["q"],
        [" Q "],
        [],
    ])
    func userCanStopBeforeTheReply(lines: [String]) async throws {
        let provider = FakeMailProvider(inboxIds: [1])
        let keptStore = FakeKeptStore()
        let outcome = try await session(provider: provider,
                                        clipboard: FakeClipboard(pastes: []),
                                        console: FakeConsole(lines: lines),
                                        keptStore: keptStore).run()
        
        #expect(.stoppedByUser == outcome)
        #expect([] == provider.movedPlans)
        #expect(nil == keptStore.saved)
    }
    
    
    @Test(arguments: [
        [""],
        ["n"],
        ["yep"],
    ])
    func moveNeedsApproval(answers: [String]) async throws {
        let provider = FakeMailProvider(inboxIds: [1])
        let keptStore = FakeKeptStore()
        let outcome = try await session(provider: provider,
                                        clipboard: FakeClipboard(pastes: ["automail/1.1.0 \(batchId)\n1 trash\nend"]),
                                        console: FakeConsole(lines: [""] + answers),
                                        keptStore: keptStore).run()
        
        #expect(.stoppedByUser == outcome)
        #expect([] == provider.movedPlans)
        #expect(nil == keptStore.saved)
    }
    
    
    @Test
    func clipboardWithoutAReplyAsksAgain() async throws {
        let provider = FakeMailProvider(inboxIds: [1])
        let clipboard = FakeClipboard(pastes: ["the batch, not a reply", "automail/1.1.0 \(batchId)\n1 trash\nend"])
        let console = FakeConsole(lines: ["", "", "YES"])
        
        let outcome = try await session(provider: provider, clipboard: clipboard, console: console).run()
        
        #expect(.done(report: provider.report(for: provider.movedPlans[0])) == outcome)
        #expect(console.output.contains { $0.hasPrefix(TriageReplyError.noReply.description) })
    }
    
    
    @Test
    func clipboardThatCannotPasteAsksAgain() async throws {
        let provider = FakeMailProvider(inboxIds: [1])
        let clipboard = FakeClipboard(pastes: [nil, "automail/1.1.0 \(batchId)\n1 trash\nend"])
        let console = FakeConsole(lines: ["", "", "y"])
        
        let outcome = try await session(provider: provider, clipboard: clipboard, console: console).run()
        
        #expect(.done(report: provider.report(for: provider.movedPlans[0])) == outcome)
        #expect(console.output.contains { $0.hasPrefix("The clipboard could not give its text.") })
    }
    
    
    @Test
    func planWithoutMovesNeedsNoApproval() async throws {
        let provider = FakeMailProvider(inboxIds: [1, 2])
        let keptStore = FakeKeptStore()
        let outcome = try await session(provider: provider,
                                        clipboard: FakeClipboard(pastes: ["automail/1.1.0 \(batchId)\n2 keep\nend"]),
                                        console: FakeConsole(lines: [""]),
                                        keptStore: keptStore).run()
        
        #expect(.done(report: MoveReport(results: [])) == outcome)
        #expect([] == provider.movedPlans)
        #expect([MessageId(rawValue: 1)] == keptStore.saved?.ids.sorted())
    }
    
    
    @Test
    func damagedRecordIsIgnored() async throws {
        let provider = FakeMailProvider(inboxIds: [1, 2])
        let console = FakeConsole(lines: ["q"])
        _ = try await session(provider: provider,
                              clipboard: FakeClipboard(pastes: []),
                              console: console,
                              keptStore: FakeKeptStore(isDamaged: true)).run()
        
        #expect([2, 1].map { MessageId(rawValue: $0) } == provider.chosenIds)
        #expect(console.output.contains { $0.hasPrefix("Automail cannot read its record of kept messages") })
    }
    
    
    @Test
    func failedMoveForgetsNothingAndIsAnError() async throws {
        let provider = FakeMailProvider(inboxIds: [1], moveError: .inboxChanged)
        let keptStore = FakeKeptStore()
        
        await #expect(throws: MailError.inboxChanged) {
            try await session(provider: provider,
                              clipboard: FakeClipboard(pastes: ["automail/1.1.0 \(batchId)\n1 trash\nend"]),
                              console: FakeConsole(lines: ["", "y"]),
                              keptStore: keptStore).run()
        }
        
        #expect(nil == keptStore.saved)
    }
}



// MARK: - Test doubles

/// A value that tests can read and change from any task.
private final class Locked<Value>: @unchecked Sendable {
    
    /// Protects ``value``.
    private let lock = NSLock()
    
    /// The value without the lock. Use ``value`` instead.
    private var unsafeValue: Value
    
    
    /// Wraps a value.
    init(_ value: Value) {
        self.unsafeValue = value
    }
    
    
    /// The value.
    var value: Value {
        get {
            lock.withLock { unsafeValue }
        }
        set {
            lock.withLock { unsafeValue = newValue }
        }
    }
}



/// A mail server with the given messages, which records what Automail asks of it.
private struct FakeMailProvider: MailProvider {
    
    /// All messages in the inbox.
    let inboxIds: [UInt32]
    
    /// The error for each move, or `nil` to move without problems.
    var moveError: MailError? = nil
    
    /// The messages that Automail chose to read.
    private let chosen = Locked<[MessageId]>([])
    
    /// The planned moves of each call to ``move(_:inboxVersion:)``.
    private let moved = Locked<[[PlannedMove]]>([])
    
    /// The inbox version of each call to ``move(_:inboxVersion:)``.
    private let versions = Locked<[UInt32]>([])
    
    
    /// Creates a server with the given messages.
    init(inboxIds: [UInt32], moveError: MailError? = nil) {
        self.inboxIds = inboxIds
        self.moveError = moveError
    }
    
    
    var chosenIds: [MessageId] { chosen.value }
    var movedPlans: [[PlannedMove]] { moved.value }
    var movedVersions: [UInt32] { versions.value }
    
    
    func readInbox(choosing choose: @escaping @Sendable (InboxListing) -> [MessageId]) async throws -> InboxRead {
        let listing = InboxListing(version: 7, ids: inboxIds.map { MessageId(rawValue: $0) })
        let ids = choose(listing)
        chosen.value = ids
        return InboxRead(listing: listing, messages: ids.map { InboxMessage.sample(id: $0.rawValue) })
    }
    
    
    func move(_ moves: [PlannedMove], inboxVersion: UInt32) async throws -> MoveReport {
        if let moveError {
            throw moveError
        }
        
        moved.value.append(moves)
        versions.value.append(inboxVersion)
        return report(for: moves)
    }
    
    
    /// The report of a successful move.
    func report(for moves: [PlannedMove]) -> MoveReport {
        MoveReport(results: moves.map { MoveResult(move: $0, failure: nil) })
    }
}



/// A clipboard that gives the given texts, one for each paste.
private struct FakeClipboard: Clipboard {
    
    /// The texts for the next pastes. `nil` means that the paste fails.
    private let pastes: Locked<[String?]>
    
    /// The texts that Automail copied.
    private let copies = Locked<[String]>([])
    
    
    /// Creates a clipboard with the texts for the pastes. `nil` means that the paste fails.
    init(pastes: [String?]) {
        self.pastes = Locked(pastes)
    }
    
    
    var copiedTexts: [String] { copies.value }
    
    
    func copy(_ text: String) throws {
        copies.value.append(text)
    }
    
    
    func paste() throws -> String {
        if let text = pastes.value.isEmpty ? "" : pastes.value.removeFirst() {
            return text
        }
        else {
            throw FakeClipboardError.cannotPaste
        }
    }
}



/// The error of a paste that fails.
private enum FakeClipboardError: Error, CustomStringConvertible {
    
    /// The clipboard could not give its text.
    case cannotPaste
    
    
    var description: String {
        "The clipboard could not give its text."
    }
}



/// A terminal where the user types the given lines.
private struct FakeConsole: Console {
    
    /// The lines that the user types next.
    private let lines: Locked<[String]>
    
    /// The texts that Automail wrote.
    private let written = Locked<[String]>([])
    
    
    /// Creates a terminal with the lines that the user types.
    init(lines: [String]) {
        self.lines = Locked(lines)
    }
    
    
    var output: [String] { written.value }
    
    
    func write(_ text: String) {
        written.value.append(text)
    }
    
    
    func readLine() -> String? {
        lines.value.isEmpty ? nil : lines.value.removeFirst()
    }
}



/// A record store in memory.
private struct FakeKeptStore: KeptMessagesStore {
    
    /// Whether loading fails, as with a damaged file.
    var isDamaged = false
    
    /// The record.
    private let record: Locked<KeptMessages?>
    
    
    /// Creates a store with a saved record.
    init(saved: KeptMessages? = nil, isDamaged: Bool = false) {
        self.record = Locked(saved)
        self.isDamaged = isDamaged
    }
    
    
    var saved: KeptMessages? { record.value }
    
    
    func load() throws -> KeptMessages? {
        if isDamaged {
            throw CocoaError(.fileReadCorruptFile)
        }
        
        return record.value
    }
    
    
    func save(_ kept: KeptMessages) throws {
        record.value = kept
    }
}
