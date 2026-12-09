//
//  Triage Session.swift
//  Automail
//
//  Created by Ky directing Claude Opus 5.5 on 2026-12-08.
//

import Foundation



/// One run of Automail: it reads a batch, gives it to the user for Claude, reads Claude's reply, and moves messages after the user approves.
///
/// The user is the airgap between the inbox and Claude. Automail does not connect to Claude. It only uses the clipboard and the terminal.
///
/// The steps:
/// 1. Read the newest messages that Claude did not keep before, without a change to the inbox.
/// 2. Copy the batch text to the clipboard. The user gives it to Claude.
/// 3. Wait. The user copies Claude's reply and presses Return.
/// 4. Read the reply from the clipboard, and show the plan.
/// 5. Move the messages only if the user types `y`.
public struct TriageSession: Sendable {
    
    /// The settings.
    private let configuration: Configuration
    
    /// The connection to the mail server.
    private let provider: any MailProvider
    
    /// The clipboard that carries text to and from Claude.
    private let clipboard: any Clipboard
    
    /// The terminal of the user.
    private let console: any Console
    
    /// The record of the messages that Claude kept.
    private let keptStore: any KeptMessagesStore
    
    /// Gives the time now.
    private let clock: @Sendable () -> Date
    
    /// The time zone of the user.
    private let timeZone: TimeZone
    
    
    /// Prepares a session.
    ///
    /// - Parameters:
    ///   - configuration: The settings
    ///   - provider: The connection to the mail server
    ///   - clipboard: The clipboard of the system
    ///   - console: The terminal of the user
    ///   - keptStore: The record of the messages that Claude kept
    ///   - clock: Gives the time now
    ///   - timeZone: The time zone of the user, for the times in the batch
    public init(configuration: Configuration,
                provider: any MailProvider,
                clipboard: any Clipboard,
                console: any Console,
                keptStore: any KeptMessagesStore,
                clock: @escaping @Sendable () -> Date = Date.init,
                timeZone: TimeZone = .current) {
        self.configuration = configuration
        self.provider = provider
        self.clipboard = clipboard
        self.console = console
        self.keptStore = keptStore
        self.clock = clock
        self.timeZone = timeZone
    }
    
    
    /// Does all of the steps of one run.
    ///
    /// - Returns: How the run ended
    /// - Throws: ``MailError``, or an error of the clipboard when Automail copies the batch. Before such an error, Automail moved no message
    public func run() async throws -> TriageOutcome {
        let account = configuration.server.account
        let savedKept = loadSavedKept()
        let batchSize = configuration.batchSize
        
        console.write("Reading the inbox of \(account)…")
        let inbox = try await provider.readInbox { listing in
            KeptMessages.current(saved: savedKept, account: account, listing: listing)
                .newestUnkept(batchSize, in: listing)
        }
        
        if inbox.messages.isEmpty {
            console.write("The inbox has no messages for Claude.")
            return .noMessages
        }
        
        let presenter = HeaderPresenter(maximumTextLength: configuration.maximumTextLength)
        let batch = Batch(entries: presenter.entries(for: inbox.messages),
                          acceptedActions: configuration.acceptedActions,
                          createdAt: clock(),
                          timeZone: timeZone)
        
        try clipboard.copy(batch.text)
        console.write("""
            Copied \(batch.entries.count) message\((1 == batch.entries.count) ? "" : "s") to the clipboard.
            1. Paste them into a chat with Claude.
            2. Copy all of Claude's reply.
            3. Press Return here. To stop, type q and press Return.
            """)
        
        if let reply = readReply(for: batch) {
            return try await apply(TriagePlan(batch: batch, reply: reply), inbox: inbox, savedKept: savedKept)
        }
        else {
            console.write("Nothing changed.")
            return .stoppedByUser
        }
    }
}



// MARK: - Steps

private extension TriageSession {
    
    /// Waits until the user copies a reply that is valid for the batch.
    ///
    /// If the clipboard cannot give its text, or the text is not a valid reply, the user can copy again. Nothing changed yet, so this is safe.
    ///
    /// - Returns: The reply, or `nil` if the user stopped
    func readReply(for batch: Batch) -> TriageReply? {
        while let line = console.readLine() {
            if "q" == line.trimmingCharacters(in: .whitespaces).lowercased() {
                return nil
            }
            
            do {
                return try TriageReply(parsing: clipboard.paste(), for: batch)
            }
            catch {
                console.write("\(error)\nCopy all of Claude's reply, then press Return. To stop, type q and press Return.")
            }
        }
        
        return nil
    }
    
    
    /// Shows the plan, asks the user to approve the moves, and moves the messages.
    ///
    /// The record of kept messages changes only when the run completes: when nothing moves, or after the moves.
    func apply(_ plan: TriagePlan, inbox: InboxRead, savedKept: KeptMessages?) async throws -> TriageOutcome {
        let account = configuration.server.account
        let moves = plan.moves(mailboxes: configuration.mailboxes)
        console.write(plan.preview(mailboxes: configuration.mailboxes))
        
        if moves.isEmpty {
            console.write("No message moves.")
            saveKept(plan.keptIds, account: account, listing: inbox.listing, savedKept: savedKept)
            return .done(report: MoveReport(results: []))
        }
        
        let movingCount = moves.map(\.ids.count).reduce(0, +)
        console.write("Move \(movingCount) message\((1 == movingCount) ? "" : "s")? Type y and press Return to move. Press Return alone to stop.")
        
        if isApproval(console.readLine()) {
            console.write("Moving messages…")
            let report = try await provider.move(moves, inboxVersion: inbox.listing.version)
            console.write(report.description)
            saveKept(plan.keptIds, account: account, listing: inbox.listing, savedKept: savedKept)
            return .done(report: report)
        }
        else {
            console.write("Nothing changed.")
            return .stoppedByUser
        }
    }
    
    
    /// Whether the answer of the user approves the moves: `y` or `yes`, in any case, with or without spaces around it.
    func isApproval(_ answer: String?) -> Bool {
        ["y", "yes"].contains(answer?.trimmingCharacters(in: .whitespaces).lowercased())
    }
    
    
    /// The saved record of kept messages, or `nil` if there is none or it is damaged.
    ///
    /// A damaged record is not a reason to stop. Without it, Claude only sees some messages again.
    func loadSavedKept() -> KeptMessages? {
        do {
            return try keptStore.load()
        }
        catch {
            console.write("Automail cannot read its record of kept messages, so it ignores it: \(error)")
            return nil
        }
    }
    
    
    /// Saves the record of kept messages with the messages that Claude kept in this run.
    ///
    /// If this fails, the run still succeeded. Claude only sees these messages again in a later batch.
    func saveKept(_ keptIds: [MessageId], account: String, listing: InboxListing, savedKept: KeptMessages?) {
        do {
            try keptStore.save(KeptMessages.current(saved: savedKept, account: account, listing: listing).adding(keptIds))
        }
        catch {
            console.write("Automail could not save its record of kept messages, so Claude can see them again: \(error)")
        }
    }
}



/// How a ``TriageSession`` ended.
public enum TriageOutcome: Sendable, Equatable {
    
    /// The inbox had no messages for Claude.
    case noMessages
    
    /// The user stopped before Automail moved a message.
    case stoppedByUser
    
    /// Automail applied the plan. The report gives each move, and is empty if no message moved.
    case done(report: MoveReport)
}



// MARK: - User interface

/// The clipboard of the system, which carries text between Automail and Claude.
public protocol Clipboard: Sendable {
    
    /// Replaces the contents of the clipboard with text.
    func copy(_ text: String) throws
    
    /// The text on the clipboard.
    func paste() throws -> String
}



/// The terminal of the user.
public protocol Console: Sendable {
    
    /// Shows text to the user, with a line break after it.
    func write(_ text: String)
    
    /// Waits for the user to type a line and press Return.
    ///
    /// - Returns: The line without the line break, or `nil` if the input ended
    func readLine() -> String?
}
