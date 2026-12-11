import Foundation
import Testing

import AutomailCore



/// Protects ``TriagePlan``: which messages move where, which stay, and what the user sees before approval.
struct TriagePlanTests {
    
    /// The mailboxes of iCloud Mail.
    private let mailboxes = Configuration.default.mailboxes
    
    
    /// A plan for 6 messages with the given accepted actions and reply lines.
    private func plan(accepting acceptedActions: [TriageAction] = TriageAction.builtIns, _ replyLines: String...) throws -> TriagePlan {
        let batch = Batch(entries: (1...6).map { BatchEntry.sample(number: $0) },
                          acceptedActions: acceptedActions,
                          createdAt: Date(timeIntervalSince1970: 1_796_767_500),
                          timeZone: TimeZone(identifier: "America/Denver") ?? .gmt)
        let reply = try TriageReply(parsing: (["automail/1.1.0 \(batch.id)"] + replyLines + ["end"]).joined(separator: "\n"),
                                    for: batch)
        return TriagePlan(batch: batch, reply: reply)
    }
    
    
    @Test
    func messagesMoveToTheirMailboxesInTheOrderOfTheActions() throws {
        let plan = try plan("1 trash", "2 archive", "3 junk", "4 archive", "5 keep", "6 alert")
        
        #expect([
            PlannedMove(action: .archive, mailbox: "Archive", ids: [2, 4].map { MessageId(rawValue: $0) }),
            PlannedMove(action: .junk, mailbox: "Junk", ids: [MessageId(rawValue: 3)]),
            PlannedMove(action: .trash, mailbox: "Deleted Messages", ids: [MessageId(rawValue: 1)]),
        ] == plan.moves(mailboxes: mailboxes))
    }
    
    
    @Test
    func moveActionsComeAfterTheBuiltInActionsInTheirAcceptedOrder() throws {
        var mailboxes = mailboxes
        mailboxes.custom = ["receipts": "Receipts", "jobs": "Job Search"]
        let plan = try plan(accepting: TriageAction.builtIns + [.move(mailboxKey: "jobs"), .move(mailboxKey: "receipts")],
                            "1 move:receipts", "2 archive", "3 move:jobs", "4 move:receipts", "5 trash", "6 keep")
        
        #expect([
            PlannedMove(action: .archive, mailbox: "Archive", ids: [MessageId(rawValue: 2)]),
            PlannedMove(action: .trash, mailbox: "Deleted Messages", ids: [MessageId(rawValue: 5)]),
            PlannedMove(action: .move(mailboxKey: "jobs"), mailbox: "Job Search", ids: [MessageId(rawValue: 3)]),
            PlannedMove(action: .move(mailboxKey: "receipts"), mailbox: "Receipts", ids: [1, 4].map { MessageId(rawValue: $0) }),
        ] == plan.moves(mailboxes: mailboxes))
        #expect([MessageId(rawValue: 6)] == plan.keptIds)
        #expect("""
            Claude's plan for 6 messages:
            
            Archive: 1 message moves to "Archive"
              2  dbrand <hello@dbrand.com>
                 Robot camo is back
            
            Trash: 1 message moves to "Deleted Messages"
              5  dbrand <hello@dbrand.com>
                 Robot camo is back
            
            Move (jobs): 1 message moves to "Job Search"
              3  dbrand <hello@dbrand.com>
                 Robot camo is back
            
            Move (receipts): 2 messages move to "Receipts"
              1  dbrand <hello@dbrand.com>
                 Robot camo is back
              4  dbrand <hello@dbrand.com>
                 Robot camo is back
            
            Keep: 1 message stays in the inbox
            """ == plan.preview(mailboxes: mailboxes))
    }
    
    
    @Test
    func messagesWithoutAClearDecisionStayAndAreNotRemembered() throws {
        let plan = try plan("1 archive", "2 keep", "3 alert", "4 junk", "4 trash", "5 delete")
        
        #expect([4, 5, 6] == plan.undecidedNumbers)
        #expect([.archive, .keep, .alert, .keep, .keep, .keep] == plan.batch.entries.map(plan.action(for:)))
        #expect([2, 3].map { MessageId(rawValue: $0) } == plan.keptIds)
        #expect([PlannedMove(action: .archive, mailbox: "Archive", ids: [MessageId(rawValue: 1)])] == plan.moves(mailboxes: mailboxes))
    }
    
    
    @Test
    func previewShowsImportantMessagesFirstAndEachMove() throws {
        let plan = try plan("1 archive", "2 alert", "3 archive", "4 keep", "5 keep", "6 keep")
        
        #expect("""
            Claude's plan for 6 messages:
            
            Alert: 1 message stays in the inbox
              2  dbrand <hello@dbrand.com>
                 Robot camo is back
            
            Archive: 2 messages move to "Archive"
              1  dbrand <hello@dbrand.com>
                 Robot camo is back
              3  dbrand <hello@dbrand.com>
                 Robot camo is back
            
            Keep: 3 messages stay in the inbox
            """ == plan.preview(mailboxes: mailboxes))
    }
    
    
    @Test
    func previewExplainsAReplyThatIsNotClear() throws {
        let plan = try plan("1 junk", "1 trash", "2 delete", "3 trash")
        
        #expect("""
            Claude's plan for 6 messages:
            
            Trash: 1 message moves to "Deleted Messages"
              3  dbrand <hello@dbrand.com>
                 Robot camo is back
            
            Keep: 5 messages stay in the inbox
            
            Automail did not understand these lines of the reply:
              2 delete
            
            The reply names these messages more than one time: 1.
            
            These messages have no clear decision, so they stay in the inbox: 1, 2, 4, 5, 6.
            """ == plan.preview(mailboxes: mailboxes))
    }
    
    
    @Test
    func previewShowsWhyASubjectIsHidden() throws {
        let entries = [
            BatchEntry(number: 1, id: MessageId(rawValue: 1), received: nil, from: nil, to: [], recipientCount: 0,
                       subject: nil, hiddenReason: .loginCode),
            BatchEntry(number: 10, id: MessageId(rawValue: 2), received: nil, from: "a@example.com", to: [],
                       recipientCount: 0, subject: nil, hiddenReason: nil),
        ]
        let batch = Batch(entries: entries, acceptedActions: TriageAction.builtIns,
                          createdAt: Date(timeIntervalSince1970: 0), timeZone: .gmt)
        let reply = try TriageReply(parsing: "automail/1.1.0 \(batch.id)\n1 junk\n10 junk\nend", for: batch)
        
        #expect("""
            Claude's plan for 2 messages:
            
            Junk: 2 messages move to "Junk"
               1  (no sender)
                  (subject hidden: login-code)
              10  a@example.com
                  (no subject)
            """ == TriagePlan(batch: batch, reply: reply).preview(mailboxes: mailboxes))
    }
}
