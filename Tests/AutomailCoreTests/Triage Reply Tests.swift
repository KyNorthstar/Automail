import Foundation
import Testing

import AutomailCore



/// Protects the rules for Claude's reply: a reply for the wrong batch is refused, and each unclear decision keeps its message in the inbox.
struct TriageReplyTests {
    
    /// A batch of 50 messages that accepts all actions except `trash`.
    private let batch = Batch(entries: (1...50).map { BatchEntry.sample(number: $0) },
                              acceptedActions: [.alert, .keep, .archive, .junk],
                              createdAt: Date(timeIntervalSince1970: 1_796_767_500),
                              timeZone: TimeZone(identifier: "America/Denver") ?? .gmt)
    
    
    @Test
    func clearReplyGivesEachDecision() throws {
        let reply = try TriageReply(parsing: """
            automail/1.1.0 \(batch.id)
            1 junk
            2 archive
            3 alert
            4 keep
            end
            """, for: batch)
        
        #expect([1: .junk, 2: .archive, 3: .alert, 4: .keep] == reply.decisions)
        #expect([] == reply.unclearLines)
        #expect([] == reply.repeatedNumbers)
    }
    
    
    @Test(arguments: [
        "Here is my triage:\n\n```\nautomail/1.1.0 ID\n1 junk\nend\n```\n\nLet me know!",
        "`automail/1.1.0 ID`\n`1 junk`\n`end`",
        "automail/1.1.0 ID\r\n1 junk\r\nend\r\n",
        "   automail/1.1.0    ID   \n\t1\tjunk  \n\n   end   ",
        "automail/1.1.0 ID\n1 junk\nend\nautomail/1.1.0 OTHER\n1 archive\nend",
    ])
    func textAroundTheReplyDoesNotMatter(text: String) throws {
        let reply = try TriageReply(parsing: text.replacingOccurrences(of: "ID", with: batch.id), for: batch)
        
        #expect([1: .junk] == reply.decisions)
        #expect([] == reply.unclearLines)
    }
    
    
    @Test
    func unclearLinesAreReportedAndDecideNothing() throws {
        let unclearLines = [
            "5 delete", "6 junk because it is spam", "07 junk", "+8 junk", "0 junk", "51 junk",
            "x junk", "junk 9", "10 JUNK", "11 trash", "12", "- 13 junk",
        ]
        let reply = try TriageReply(parsing: (["automail/1.1.0 \(batch.id)"] + unclearLines + ["end"]).joined(separator: "\n"),
                                    for: batch)
        
        #expect([:] == reply.decisions)
        #expect(unclearLines == reply.unclearLines)
    }
    
    
    @Test
    func moveActionCountsOnlyIfTheBatchAcceptsIt() throws {
        let moveBatch = Batch(entries: batch.entries,
                              acceptedActions: [.keep, .move(mailboxKey: "receipts")],
                              createdAt: batch.createdAt,
                              timeZone: batch.timeZone)
        let unclearLines = ["2 move:jobs", "3 move:Receipts", "4 move: receipts", "5 receipts", "6 move:archive"]
        let reply = try TriageReply(parsing: (["automail/1.1.0 \(moveBatch.id)", "1 move:receipts"] + unclearLines + ["end"])
                                        .joined(separator: "\n"),
                                    for: moveBatch)
        
        #expect([1: .move(mailboxKey: "receipts")] == reply.decisions)
        #expect(unclearLines == reply.unclearLines)
    }
    
    
    @Test
    func repeatedNumbersDecideNothing() throws {
        let reply = try TriageReply(parsing: """
            automail/1.1.0 \(batch.id)
            2 junk
            1 junk
            1 junk
            2 archive
            3 keep
            end
            """, for: batch)
        
        #expect([3: .keep] == reply.decisions)
        #expect([1, 2] == reply.repeatedNumbers)
    }
    
    
    @Test(arguments: [
        ("Thanks, I will look now.", TriageReplyError.noReply),
        ("automail/2 ID\n1 junk\nend", .unknownFormat(found: "automail/2")),
        ("automail/1 ID\n1 junk\nend", .unknownFormat(found: "automail/1")),
        ("automail/1.0.0 ID\n1 junk\nend", .unknownFormat(found: "automail/1.0.0")),
        ("automail/1.1.0 2026-12-08T140000-0700\n1 junk\nend", .otherBatch(found: "2026-12-08T140000-0700")),
        ("automail/1.1.0\n1 junk\nend", .otherBatch(found: "")),
        ("automail/1.1.0 ID extra\n1 junk\nend", .otherBatch(found: "ID extra")),
        ("automail/1.1.0 ID\n1 junk\n2 archive", .missingEnd),
        ("automail/1.1.0 ID\n1 junk\nend.", .missingEnd),
    ])
    func incompleteOrWrongReplyIsRefused(text: String, expected: TriageReplyError) {
        let error = #expect(throws: TriageReplyError.self) {
            try TriageReply(parsing: text.replacingOccurrences(of: "ID", with: batch.id), for: batch)
        }
        
        #expect(expected.description.replacingOccurrences(of: "ID", with: batch.id) == error?.description)
    }
    
    
    @Test
    func emptyBatchAcceptsNoDecision() throws {
        let emptyBatch = Batch(entries: [], acceptedActions: [.keep], createdAt: batch.createdAt, timeZone: batch.timeZone)
        let reply = try TriageReply(parsing: "automail/1.1.0 \(emptyBatch.id)\n1 keep\nend", for: emptyBatch)
        
        #expect([:] == reply.decisions)
        #expect(["1 keep"] == reply.unclearLines)
    }
}
