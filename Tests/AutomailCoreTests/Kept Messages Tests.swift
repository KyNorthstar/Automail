import Foundation
import Testing

import AutomailCore



/// Protects the record of kept messages: Claude does not see a kept message again, but sees each message without a clear decision again.
struct KeptMessagesTests {
    
    /// An inbox with messages 1 to 10.
    private let listing = InboxListing(version: 7, ids: (1...10).map { MessageId(rawValue: $0) })
    
    
    @Test
    func newestUnkeptMessagesComeFirstAndKeptOnesAreSkipped() {
        let kept = KeptMessages(account: "a", inboxVersion: 7, ids: Set([10, 8].map { MessageId(rawValue: $0) }))
        
        #expect([9, 7, 6].map { MessageId(rawValue: $0) } == kept.newestUnkept(3, in: listing))
        #expect(8 == kept.newestUnkept(50, in: listing).count)
        #expect([] == kept.newestUnkept(0, in: listing))
    }
    
    
    @Test
    func savedRecordAppliesOnlyToItsAccountAndInboxVersion() {
        let saved = KeptMessages(account: "a", inboxVersion: 7, ids: [MessageId(rawValue: 3)])
        
        #expect([MessageId(rawValue: 3)] == KeptMessages.current(saved: saved, account: "a", listing: listing).ids)
        #expect([] == KeptMessages.current(saved: saved, account: "b", listing: listing).ids)
        #expect([] == KeptMessages.current(saved: saved, account: "a",
                                           listing: InboxListing(version: 8, ids: listing.ids)).ids)
        #expect([] == KeptMessages.current(saved: nil, account: "a", listing: listing).ids)
    }
    
    
    @Test
    func messagesThatLeftTheInboxAreForgotten() {
        let saved = KeptMessages(account: "a", inboxVersion: 7, ids: Set([3, 42].map { MessageId(rawValue: $0) }))
        let current = KeptMessages.current(saved: saved, account: "a", listing: listing)
        
        #expect([MessageId(rawValue: 3)] == current.ids)
        #expect(7 == current.inboxVersion)
    }
    
    
    @Test
    func addingKeepsTheOldAndTheNewMessages() {
        let kept = KeptMessages(account: "a", inboxVersion: 7, ids: [MessageId(rawValue: 3)])
            .adding([MessageId(rawValue: 5)])
        
        #expect([3, 5].map { MessageId(rawValue: $0) } == kept.ids.sorted())
    }
    
    
    @Test
    func fileKeepsTheRecordWithSortedNumbers() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("automail tests \(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: directory)
        }
        
        let file = KeptMessagesFile(url: directory.appendingPathComponent("automail state.json"))
        let kept = KeptMessages(account: "ky@icloud.com at imap.mail.me.com", inboxVersion: 7,
                                ids: Set([9, 2, 5].map { MessageId(rawValue: $0) }))
        
        #expect(nil == (try file.load()))
        
        try file.save(kept)
        
        #expect(kept == (try file.load()))
        #expect(#"{"account":"ky@icloud.com at imap.mail.me.com","ids":[2,5,9],"inboxVersion":7}"#
                == (try String(contentsOf: file.url, encoding: .utf8)))
    }
    
    
    @Test
    func damagedFileIsAnError() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("automail state \(UUID()).json")
        try Data("{not json".utf8).write(to: url)
        defer {
            try? FileManager.default.removeItem(at: url)
        }
        
        #expect(throws: (any Error).self) {
            try KeptMessagesFile(url: url).load()
        }
    }
}
