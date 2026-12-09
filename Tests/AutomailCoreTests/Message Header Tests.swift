import Testing

import AutomailCore



/// Protects ``MessageHeader``: it reads the fields that Claude sees from real, unusual, and damaged headers, and it never fails.
struct MessageHeaderTests {
    
    /// A header made from lines, with CRLF line breaks and the empty line at the end.
    private func header(_ lines: String...) -> MessageHeader {
        MessageHeader(parsing: Array((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8))
    }
    
    
    /// An address with a display name.
    private func address(_ name: String?, _ address: String?) -> MailAddress {
        MailAddress(name: name.map { Array($0.utf8) }, address: address)
    }
    
    
    // MARK: Fields
    
    @Test
    func readsTheThreeFields() {
        let header = header("From: dbrand <hello@dbrand.com>",
                            "To: ky@icloud.com",
                            "Subject: =?UTF-8?Q?Robot_camo?= is back")
        
        #expect([address("dbrand", "hello@dbrand.com")] == header.from)
        #expect([address(nil, "ky@icloud.com")] == header.to)
        #expect(Array("=?UTF-8?Q?Robot_camo?= is back".utf8) == header.subject)
    }
    
    
    @Test
    func missingFieldsAreEmpty() {
        let header = header("X-Other: value")
        
        #expect([] == header.from)
        #expect([] == header.to)
        #expect(nil == header.subject)
    }
    
    
    @Test
    func emptySubjectIsNotMissing() {
        #expect([] == header("Subject:").subject)
        #expect([] == header("Subject:   ").subject)
    }
    
    
    @Test
    func foldedFieldsAreUnfolded() {
        let header = header("Subject: =?UTF-8?B?SGk=?=",
                            "\t=?UTF-8?B?IHRoZXJl?= and",
                            "  more",
                            "To: Ky",
                            " <ky@example.com>,",
                            "\tSam <sam@example.com>")
        
        #expect(Array("=?UTF-8?B?SGk=?=\t=?UTF-8?B?IHRoZXJl?= and  more".utf8) == header.subject)
        #expect([address("Ky", "ky@example.com"), address("Sam", "sam@example.com")] == header.to)
    }
    
    
    @Test
    func fieldNamesIgnoreCaseAndSpaceBeforeTheColon() {
        let header = header("SUBJECT : Hi", "fRoM:a@example.com", "to\t: b@example.com")
        
        #expect(Array("Hi".utf8) == header.subject)
        #expect([address(nil, "a@example.com")] == header.from)
        #expect([address(nil, "b@example.com")] == header.to)
    }
    
    
    @Test
    func repeatedFieldsAddAddressesButKeepTheFirstSubject() {
        let header = header("Subject: First", "To: a@example.com", "Subject: Second", "To: b@example.com")
        
        #expect(Array("First".utf8) == header.subject)
        #expect([address(nil, "a@example.com"), address(nil, "b@example.com")] == header.to)
    }
    
    
    @Test
    func lineFeedsWithoutCarriageReturnsWork() {
        let header = MessageHeader(parsing: Array("Subject: Hi\n there\nFrom: a@example.com\n\nTo: body@example.com\n".utf8))
        
        #expect(Array("Hi there".utf8) == header.subject)
        #expect([address(nil, "a@example.com")] == header.from)
        #expect([] == header.to)
    }
    
    
    @Test
    func headerWithoutAnEndAndDamagedLinesStillWorks() {
        let header = MessageHeader(parsing: Array(" stray continuation\r\nnot a field\r\nSubject: Cut off".utf8))
        
        #expect(Array("Cut off".utf8) == header.subject)
        #expect(MessageHeader(parsing: []) == MessageHeader(parsing: Array("\r\n".utf8)))
    }
    
    
    // MARK: Addresses
    
    @Test(arguments: [
        ("Ky <ky@example.com>", [("Ky", "ky@example.com")]),
        ("\"Ky N.\" <ky@example.com>", [("Ky N.", "ky@example.com")]),
        ("\"Say \\\"hi\\\"\" <ky@example.com>", [("Say \"hi\"", "ky@example.com")]),
        ("John Q. Public <jqp@example.com>", [("John Q. Public", "jqp@example.com")]),
        ("Dr.Who <who@example.com>", [("Dr.Who", "who@example.com")]),
        ("=?UTF-8?B?7ZWc6rWt7Ja0?= <ko@example.com>", [("=?UTF-8?B?7ZWc6rWt7Ja0?=", "ko@example.com")]),
        ("한국어 <ko@example.com>", [("한국어", "ko@example.com")]),
        ("<ky@example.com>", [(nil, "ky@example.com")]),
        ("ky.n@example.com", [(nil, "ky.n@example.com")]),
        ("ky@example.com (Ky N)", [("Ky N", "ky@example.com")]),
        ("(Ky) ky@example.com", [("Ky", "ky@example.com")]),
        ("Ky (work) <ky@example.com> (ignored)", [("Ky", "ky@example.com")]),
        ("ky@example.com (outer (inner) end)", [("outer (inner) end", "ky@example.com")]),
        ("\"ky n\"@example.com", [(nil, "\"ky n\"@example.com")]),
        ("ky@[192.0.2.1]", [(nil, "ky@[192.0.2.1]")]),
        ("ky . n @ example . com", [(nil, "ky.n@example.com")]),
        ("<@relay.example,@other.example:ky@example.com>", [(nil, "ky@example.com")]),
        ("postmaster <>", [("postmaster", nil)]),
        ("MAILER-DAEMON", [("MAILER-DAEMON", nil)]),
        ("<postmaster>", [(nil, "postmaster")]),
        ("Ky ky@example.com", [("Ky", "ky@example.com")]),
        ("ky@café.example", [(nil, "ky@café.example")]),
    ] as [(String, [(String?, String?)])])
    func addressForms(field: String, expected: [(String?, String?)]) {
        #expect(expected.map(address) == header("To: \(field)").to)
    }
    
    
    @Test
    func listsAndGroups() {
        let header = header("To: a@example.com, B <b@example.com>, Team: c@example.com, \"D\" <d@example.com>;, e@example.com",
                            "From: undisclosed-recipients:;")
        
        #expect([
            address(nil, "a@example.com"),
            address("B", "b@example.com"),
            address(nil, "c@example.com"),
            address("D", "d@example.com"),
            address(nil, "e@example.com"),
        ] == header.to)
        #expect([address("undisclosed-recipients", nil)] == header.from)
    }
    
    
    @Test
    func emptyPartsAreSkipped() {
        #expect([address(nil, "a@example.com"), address(nil, "b@example.com")] == header("To: , ,a@example.com,, b@example.com ,").to)
        #expect([] == header("To: ").to)
        #expect([] == header("To: :;").to)
    }
    
    
    @Test
    func damagedPartsDoNotHideTheOthers() {
        #expect([address(nil, "b@example.com")] == header("To: <<<, b@example.com").to)
        #expect([address("A", "a@example.com"), address(nil, "b@example.com")] == header("To: A <a@example.com, b@example.com").to)
        #expect([address(nil, "a@example.com"), address(nil, "c@example.com")] == header("To: a@example.com junk <x>, c@example.com").to)
        #expect([address(nil, "a@example.com")] == header("To: a@example.com; b@example.com").to)
    }
    
    
    @Test(arguments: [
        "To: \"unclosed <a@example.com>",
        "To: (unclosed comment a@example.com",
        "To: <unclosed",
        "To: a@[unclosed",
        "To: Team: a@example.com",
        "To: @@@:::;;;<<<>>>,,,...",
        "To: \\",
        "To: \"\\",
    ])
    func damagedFieldsNeverFail(field: String) {
        _ = header(field)
    }
    
    
    @Test
    func unclosedQuoteTakesTheRestAsTheName() {
        #expect([address("unclosed <a@example.com>", nil)] == header("To: \"unclosed <a@example.com>").to)
    }
    
    
    @Test
    func manyRecipientsAllCount() {
        let recipients = (1...1000).map { "Person \($0) <person\($0)@example.com>" }.joined(separator: ",\r\n ")
        let header = header("To: \(recipients)")
        
        #expect(1000 == header.to.count)
        #expect(address("Person 1000", "person1000@example.com") == header.to.last)
    }
}
