import Testing

import AutomailCore



/// Protects the words of the actions, which are part of the batch format: Claude copies them, and Automail reads them back.
struct TriageActionTests {
    
    @Test
    func eachWordReadsBackAsItsAction() {
        let actions = TriageAction.builtIns + [.move(mailboxKey: "receipts"), .move(mailboxKey: "Job_Search-2")]
        
        #expect(["alert", "keep", "archive", "junk", "trash", "move:receipts", "move:Job_Search-2"] == actions.map(\.word))
        #expect(actions == actions.compactMap { TriageAction(word: $0.word) })
    }
    
    
    @Test(arguments: [
        "",
        "Archive",
        "delete",
        "move",
        "move:",
        "move:my receipts",
        "move:receipts:2026",
        "move:Quittungen-ä",
        "Move:receipts",
        " keep",
    ])
    func otherWordIsNotAnAction(word: String) {
        #expect(nil == TriageAction(word: word))
    }
    
    
    @Test
    func onlyStayingActionsKeepTheMessageInTheInbox() {
        #expect([false, false, true, true, true, true] == (TriageAction.builtIns + [.move(mailboxKey: "receipts")]).map(\.movesMessage))
    }
}
