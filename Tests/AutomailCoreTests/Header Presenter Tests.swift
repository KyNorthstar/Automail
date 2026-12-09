import Foundation
import Testing

import AutomailCore



/// Protects the promises of ``HeaderPresenter``: Claude sees decoded, clean, and short text, and no secrets.
struct HeaderPresenterTests {
    
    /// A presenter with the default limit of the configuration.
    private let presenter = HeaderPresenter(maximumTextLength: 200)
    
    
    @Test
    func subjectIsDecodedAndSanitized() {
        let entry = presenter.entry(number: 1, for: .sample(subject: "=?UTF-8?Q?Robot_camo?=\r\n is\u{200B} back"))
        
        #expect("Robot camo is back" == entry.subject)
        #expect(nil == entry.hiddenReason)
    }
    
    
    @Test(arguments: [
        ("482913 is your code", HiddenReason.loginCode),
        ("Session 8f14e45fceea167a5a36dedd4bea2543", .secretToken),
        ("Reset: https://example.com/r?t=4f7k", .link),
        ("=?EUC-KR?B?vsiz5w==?=", .undecodable),
        ("4\u{200B}8\u{FE0F}2\u{2060}9\u{200D}1\u{AD}3", .loginCode),
    ])
    func secretSubjectIsHidden(subject: String, reason: HiddenReason) {
        let entry = presenter.entry(number: 1, for: .sample(subject: subject))
        
        #expect(nil == entry.subject)
        #expect(reason == entry.hiddenReason)
    }
    
    
    @Test
    func missingSubjectIsNotHidden() {
        let entry = presenter.entry(number: 1, for: .sample(subject: nil))
        
        #expect(nil == entry.subject)
        #expect(nil == entry.hiddenReason)
    }
    
    
    @Test
    func longSubjectIsCut() {
        let entry = HeaderPresenter(maximumTextLength: 10).entry(number: 1, for: .sample(subject: "Robot camo is back"))
        
        #expect("Robot cam…" == entry.subject)
    }
    
    
    @Test
    func secretAfterTheCutIsStillFound() {
        let presenter = HeaderPresenter(maximumTextLength: 20)
        let entry = presenter.entry(number: 1, for: .sample(subject: "Your login code is in this email: 482913"))
        
        #expect(nil == entry.subject)
        #expect(.loginCode == entry.hiddenReason)
    }
    
    
    @Test(arguments: [
        (MailAddress(name: Array("dbrand".utf8), address: "hello@dbrand.com"), "dbrand <hello@dbrand.com>"),
        (MailAddress(name: nil, address: "hello@dbrand.com"), "hello@dbrand.com"),
        (MailAddress(name: Array("undisclosed-recipients".utf8), address: nil), "undisclosed-recipients"),
        (MailAddress(name: Array("=?UTF-8?B?7JWI64WV?=".utf8), address: "a@example.com"), "안녕 <a@example.com>"),
        (MailAddress(name: Array("Code 482913".utf8), address: "a@example.com"), "a@example.com"),
        (MailAddress(name: Array("=?EUC-KR?B?vsiz5w==?=".utf8), address: "a@example.com"), "a@example.com"),
        (MailAddress(name: Array(" \u{202E} ".utf8), address: "a\u{200B}@example.com"), "a@example.com"),
    ])
    func addressIsPresented(address: MailAddress, expected: String) {
        let entry = presenter.entry(number: 1, for: .sample(from: [address]))
        
        #expect(expected == entry.from)
    }
    
    
    @Test
    func messageWithoutUsableSenderHasNoSender() {
        let entry = presenter.entry(number: 1, for: .sample(from: [MailAddress(name: nil, address: nil)]))
        
        #expect(nil == entry.from)
    }
    
    
    @Test
    func manySendersAreJoined() {
        let entry = presenter.entry(number: 1, for: .sample(from: [
            MailAddress(name: nil, address: "a@example.com"),
            MailAddress(name: nil, address: "b@example.com"),
        ]))
        
        #expect("a@example.com, b@example.com" == entry.from)
    }
    
    
    @Test
    func manyRecipientsShowTheFirstOnesAndTheCount() {
        let recipients = (1...12).map { MailAddress(name: nil, address: "r\($0)@example.com") }
        let entry = presenter.entry(number: 1, for: .sample(to: recipients))
        
        #expect(HeaderPresenter.maximumRecipientCount == entry.to.count)
        #expect("r1@example.com" == entry.to.first)
        #expect(12 == entry.recipientCount)
    }
    
    
    @Test
    func entriesAreNumberedFromOneInOrder() {
        let messages = [7, 3, 9].map { InboxMessage.sample(id: $0) }
        let entries = presenter.entries(for: messages)
        
        #expect([1, 2, 3] == entries.map(\.number))
        #expect([7, 3, 9].map { MessageId(rawValue: $0) } == entries.map(\.id))
    }
}



extension InboxMessage {
    
    /// A message for tests, with simple values in the fields that a test does not give.
    static func sample(id: UInt32 = 1,
                       received: Date? = Date(timeIntervalSince1970: 1_796_763_731),
                       from: [MailAddress] = [MailAddress(name: Array("dbrand".utf8), address: "hello@dbrand.com")],
                       to: [MailAddress] = [MailAddress(name: nil, address: "ky@example.com")],
                       subject: String? = "Robot camo is back") -> Self {
        InboxMessage(id: MessageId(rawValue: id),
                     received: received,
                     from: from,
                     to: to,
                     subject: subject.map { Array($0.utf8) })
    }
}
