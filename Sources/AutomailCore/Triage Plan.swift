//
//  Triage Plan.swift
//  Automail
//
//  Created by Ky directing Claude Opus 5.5 on 2026-12-08.
//



/// What Automail does with each message of a batch, after Claude's reply.
///
/// The user sees ``preview(mailboxes:)`` and approves it before Automail moves a message.
public struct TriagePlan: Sendable, Equatable {
    
    /// The messages.
    public let batch: Batch
    
    /// Claude's decisions for the messages.
    public let reply: TriageReply
    
    
    /// Combines a batch and Claude's reply to it.
    public init(batch: Batch, reply: TriageReply) {
        self.batch = batch
        self.reply = reply
    }
    
    
    /// The action for one message. A message without one clear decision stays in the inbox.
    public func action(for entry: BatchEntry) -> TriageAction {
        reply.decisions[entry.number] ?? .keep
    }
    
    
    /// The messages with the given action, in the order of the batch.
    public func entries(with action: TriageAction) -> [BatchEntry] {
        batch.entries.filter { action == self.action(for: $0) }
    }
    
    
    /// The numbers of the messages without one clear decision, from small to large. These messages stay in the inbox.
    public var undecidedNumbers: [Int] {
        batch.entries
            .map(\.number)
            .filter { nil == reply.decisions[$0] }
    }
    
    
    /// The messages that Claude decided to leave in the inbox: ``TriageAction/alert`` and ``TriageAction/keep``.
    ///
    /// This does not include a message without a clear decision, so that Claude can decide about it in a later batch.
    public var keptIds: [MessageId] {
        batch.entries
            .filter { nil != reply.decisions[$0.number] && false == action(for: $0).movesMessage }
            .map(\.id)
    }
    
    
    /// The groups of messages to move, in the order of ``Batch/acceptedActions``. A group without messages is not in the list.
    public func moves(mailboxes: Configuration.Mailboxes) -> [PlannedMove] {
        batch.acceptedActions.compactMap { action in
            let ids = entries(with: action).map(\.id)
            
            if let mailbox = mailboxes.name(for: action), false == ids.isEmpty {
                return PlannedMove(action: action, mailbox: mailbox, ids: ids)
            }
            else {
                return nil
            }
        }
    }
    
    
    /// A summary of the plan for the user to approve. Important messages come first, and each message that moves has a line.
    ///
    /// ```
    /// Claude's plan for 3 messages:
    ///
    /// Alert: 1 message stays in the inbox
    ///   2  Bank <alerts@bank.example>
    ///      Unusual sign-in attempt
    ///
    /// Archive: 1 message moves to "Archive"
    ///   1  dbrand <hello@dbrand.com>
    ///      Robot camo is back
    ///
    /// Keep: 1 message stays in the inbox
    /// ```
    public func preview(mailboxes: Configuration.Mailboxes) -> String {
        let numberWidth = String(batch.entries.map(\.number).max() ?? 0).count
        let listedActions = batch.acceptedActions.filter { .keep != $0 }
        
        let header = "Claude's plan for \(Self.count(batch.entries.count, "message")):"
        let listedGroups = listedActions.compactMap { action in
            group(for: action, mailboxes: mailboxes, numberWidth: numberWidth)
        }
        let keptCount = entries(with: .keep).count
        let keepLine = (0 == keptCount)
            ? nil
            : "\(TriageAction.keep.title): \(Self.count(keptCount, "message")) \(Self.stay(keptCount))"
        
        return ([header] + listedGroups + [keepLine].compactMap { $0 } + notes)
            .joined(separator: "\n\n")
    }
    
    
    /// The part of the preview for one action, or `nil` if no message has that action.
    private func group(for action: TriageAction, mailboxes: Configuration.Mailboxes, numberWidth: Int) -> String? {
        let entries = entries(with: action)
        
        if entries.isEmpty {
            return nil
        }
        
        let destination = mailboxes.name(for: action)
            .map { "\((1 == entries.count) ? "moves" : "move") to \"\($0)\"" }
            ?? Self.stay(entries.count)
        let title = "\(action.title): \(Self.count(entries.count, "message")) \(destination)"
        
        return ([title] + entries.map { $0.previewLines(numberWidth: numberWidth) })
            .joined(separator: "\n")
    }
    
    
    /// The notes about a reply that was not completely clear.
    private var notes: [String] {
        let unclearLines = reply.unclearLines.isEmpty
            ? nil
            : (["Automail did not understand these lines of the reply:"] + reply.unclearLines.map { "  \($0)" })
                .joined(separator: "\n")
        let repeatedNumbers = reply.repeatedNumbers.isEmpty
            ? nil
            : "The reply names these messages more than one time: \(Self.list(reply.repeatedNumbers))."
        let undecidedNumbers = undecidedNumbers.isEmpty
            ? nil
            : "These messages have no clear decision, so they stay in the inbox: \(Self.list(undecidedNumbers))."
        
        return [unclearLines, repeatedNumbers, undecidedNumbers].compactMap { $0 }
    }
    
    
    /// A number and a noun, e.g. `"1 message"` or `"2 messages"`.
    private static func count(_ count: Int, _ noun: String) -> String {
        "\(count) \(noun)\((1 == count) ? "" : "s")"
    }
    
    
    /// The verb for messages that stay in the inbox, e.g. `"stays in the inbox"`.
    private static func stay(_ count: Int) -> String {
        "\((1 == count) ? "stays" : "stay") in the inbox"
    }
    
    
    /// A list of numbers, e.g. `"4, 9, 12"`.
    private static func list(_ numbers: [Int]) -> String {
        numbers.map(String.init).joined(separator: ", ")
    }
}



private extension TriageAction {
    
    /// The name of this action at the start of a group in a preview, e.g. `"Archive"`, or `"Move (receipts)"` for `move:receipts`.
    var title: String {
        switch self {
        case .alert, .keep, .archive, .junk, .trash:
            word.prefix(1).uppercased() + word.dropFirst()
            
        case .move(mailboxKey: let mailboxKey):
            "Move (\(mailboxKey))"
        }
    }
}



private extension BatchEntry {
    
    /// The lines that show this message in a preview: its number and sender, then its subject.
    func previewLines(numberWidth: Int) -> String {
        let number = String(number)
        let padding = String(repeating: " ", count: max(0, numberWidth - number.count))
        let indentation = String(repeating: " ", count: numberWidth + 4)
        
        let subjectText = subject
            ?? hiddenReason.map { "(subject hidden: \($0.rawValue))" }
            ?? "(no subject)"
        
        return "  \(padding)\(number)  \(from ?? "(no sender)")\n\(indentation)\(subjectText)"
    }
}



// MARK: - Planned move

/// Messages that go from the inbox to one mailbox.
public struct PlannedMove: Sendable, Equatable {
    
    /// The action that moves the messages.
    public let action: TriageAction
    
    /// The name of the mailbox that receives the messages.
    public let mailbox: String
    
    /// The messages, in the order of the batch.
    public let ids: [MessageId]
    
    
    /// Creates a planned move.
    public init(action: TriageAction, mailbox: String, ids: [MessageId]) {
        self.action = action
        self.mailbox = mailbox
        self.ids = ids
    }
}
