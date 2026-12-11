import Testing

import AutomailCore



/// Protects the promises of ``Configuration``: a missing setting has its default value, and each mistake is an error that names its line.
struct ConfigurationTests {
    
    /// The smallest valid settings file.
    private let minimalText = """
        [server]
        username = "ky@icloud.com"
        """
    
    
    @Test
    func defaultFileGivesTheDefaultsAfterTheUserGivesAUsername() throws {
        let text = Configuration.defaultFileText.replacingOccurrences(of: #"username = """#,
                                                                         with: #"username = "ky@icloud.com""#)
        var expected = Configuration.default
        expected.server.username = "ky@icloud.com"
        
        #expect(expected == (try Configuration(tomlText: text)))
    }
    
    
    @Test
    func defaultFileAsksForTheUsernameOnItsLine() {
        let error = #expect(throws: ConfigurationError.self) {
            try Configuration(tomlText: Configuration.defaultFileText)
        }
        
        #expect([9] == error?.problems.map(\.line))
        #expect(true == error?.problems.first?.message.hasPrefix("`server.username` must be your user name"))
    }
    
    
    @Test
    func missingSettingsHaveTheirDefaults() throws {
        let configuration = try Configuration(tomlText: minimalText)
        
        #expect("imap.mail.me.com" == configuration.server.host)
        #expect(993 == configuration.server.port)
        #expect(50 == configuration.batchSize)
        #expect(200 == configuration.maximumTextLength)
        #expect(TriageAction.builtIns == configuration.acceptedActions)
        #expect(Configuration.default.mailboxes == configuration.mailboxes)
    }
    
    
    @Test
    func emptyFileAsksForTheUsernameWithoutALine() {
        let error = #expect(throws: ConfigurationError.self) {
            try Configuration(tomlText: "")
        }
        
        #expect([nil] == error?.problems.map(\.line))
    }
    
    
    @Test
    func settingsCanUseDottedKeysAndInlineTables() throws {
        let configuration = try Configuration(tomlText: """
            server.username = "ky@icloud.com"
            batch = { size = 10 }
            mailboxes.trash = "Trash"
            """)
        
        #expect(10 == configuration.batchSize)
        #expect("Trash" == configuration.mailboxes.trash)
    }
    
    
    @Test(arguments: [
        ("[batch]\nsizee = 5", 2, "`batch.sizee` is not a setting of Automail."),
        ("[serverr]\nhost = \"x\"", 1, "`serverr` is not a setting of Automail."),
        ("debug = true", 1, "`debug` is not a setting of Automail."),
        ("batch = 5", 1, "`batch` must be a table, e.g. `[batch]`."),
        ("[server]\nport = \"993\"", 2, "`server.port` must be a whole number from 1 to 65535."),
        ("[server]\nport = 70000", 2, "`server.port` must be a whole number from 1 to 65535."),
        ("[server]\nhost = 5", 2, "`server.host` must be text in quotes."),
        ("[server]\nhost = \"\"", 2, "`server.host` must be a host name, e.g. `\"imap.mail.me.com\"`, and not an IP address."),
        ("[server]\nhost = \"192.0.2.1\"", 2, "`server.host` must be a host name, e.g. `\"imap.mail.me.com\"`, and not an IP address."),
        ("[server]\nhost = \"::1\"", 2, "`server.host` must be a host name, e.g. `\"imap.mail.me.com\"`, and not an IP address."),
        ("[batch]\nsize = 0", 2, "`batch.size` must be a whole number from 1 to 500."),
        ("[batch]\nsize = 501", 2, "`batch.size` must be a whole number from 1 to 500."),
        ("[batch]\nsize = 5.0", 2, "`batch.size` must be a whole number from 1 to 500."),
        ("[text]\nmax_length = 9", 2, "`text.max_length` must be a whole number from 10 to 1000."),
        ("[mailboxes]\njunk = \"inbox\"", 2,
         "`mailboxes.junk` must be the name of a mailbox, which is not empty, not INBOX, and has no control characters."),
        ("[mailboxes]\ntrash = \"\"", 2,
         "`mailboxes.trash` must be the name of a mailbox, which is not empty, not INBOX, and has no control characters."),
        ("[actions]\naccept = \"keep\"", 2, "`actions.accept` must be a list of actions in quotes, e.g. `[\"keep\", \"archive\"]`."),
        ("[actions]\naccept = [\"keep\", 1]", 2, "`actions.accept` must be a list of actions in quotes, e.g. `[\"keep\", \"archive\"]`."),
        ("[actions]\naccept = [\"keep\", \"delete\"]", 2,
         "`actions.accept` contains `\"delete\"`, which is not an action. The actions are: alert, keep, archive, junk, trash, "
            + "and `move:` with the key of a mailbox in `[mailboxes]`, e.g. `move:receipts`."),
        ("[actions]\naccept = [\"keep\", \"move:receipts\"]", 2,
         "`actions.accept` contains `\"move:receipts\"`, but `[mailboxes]` has no key `receipts`."),
        ("[actions]\naccept = [\"keep\", \"move:archive\"]", 2,
         "`actions.accept` contains `\"move:archive\"`. Write `\"archive\"` in its place."),
        ("[actions]\naccept = [\"keep\", \"move:\"]", 2,
         "`actions.accept` contains `\"move:\"`, which is not an action. After `move:`, write the key of a mailbox in `[mailboxes]`, e.g. `move:receipts`."),
        ("[mailboxes]\nreceipts = \"Receipts\"\n[actions]\naccept = [\"keep\", \"move:receipts\", \"move:receipts\"]", 4,
         "`actions.accept` contains `\"move:receipts\"` more than one time."),
        ("[mailboxes]\nreceipts = \"INBOX\"", 2,
         "`mailboxes.receipts` must be the name of a mailbox, which is not empty, not INBOX, and has no control characters."),
        ("[mailboxes]\nreceipts = 5", 2, "`mailboxes.receipts` must be text in quotes."),
        ("[mailboxes]\n\"my receipts\" = \"Receipts\"", 2,
         "`mailboxes.my receipts` is not a valid key for a mailbox. A key can have only the letters A to Z and a to z, the digits 0 to 9, `-`, and `_`."),
        ("[actions]\naccept = [\"keep\", \"junk\", \"junk\"]", 2, "`actions.accept` contains `\"junk\"` more than one time."),
        ("[actions]\naccept = [\"archive\"]", 2,
         "`actions.accept` must contain `\"keep\"`, because each message without a clear decision stays in the inbox."),
        ("batch = { size = 10, extra = 1 }", 1, "`batch.extra` is not a setting of Automail."),
    ])
    func mistakeIsAnErrorOnItsLine(text: String, line: Int, message: String) {
        let textWithUsername = text.hasPrefix("[server]")
            ? text + "\nusername = \"ky@icloud.com\""
            : text + "\n[server]\nusername = \"ky@icloud.com\""
        let error = #expect(throws: ConfigurationError.self) {
            try Configuration(tomlText: textWithUsername)
        }
        
        #expect([.init(line: line, message: message)] == error?.problems)
    }
    
    
    @Test(arguments: [
        "-ky@icloud.com",
        "ky @icloud.com",
        "",
        "ky\u{7}@icloud.com",
    ])
    func usernameThatToolsCanMisreadIsAnError(username: String) {
        let error = #expect(throws: ConfigurationError.self) {
            try Configuration(tomlText: "[server]\nusername = \"\(username.unicodeScalars.map { $0.escapedForToml }.joined())\"")
        }
        
        #expect([2] == error?.problems.map(\.line))
    }
    
    
    @Test
    func syntaxErrorNamesItsLine() {
        let error = #expect(throws: ConfigurationError.self) {
            try Configuration(tomlText: minimalText + "\n[batch\nsize = 5")
        }
        
        #expect([3] == error?.problems.map(\.line))
        #expect(true == error?.problems.first?.message.hasPrefix("The text is not valid TOML"))
    }
    
    
    @Test
    func eachProblemIsReportedInTheOrderOfTheLines() {
        let error = #expect(throws: ConfigurationError.self) {
            try Configuration(tomlText: """
                [text]
                max_length = 1
                
                [batch]
                size = 0
                
                [server]
                username = ""
                """)
        }
        
        #expect([2, 5, 8] == error?.problems.map(\.line))
        #expect(true == error?.description.hasPrefix("line 2: `text.max_length`"))
    }
    
    
    @Test
    func acceptedBuiltInActionsHaveTheirFixedOrder() throws {
        let configuration = try Configuration(tomlText: minimalText + "\n[actions]\naccept = [\"trash\", \"keep\"]")
        
        #expect([.keep, .trash] == configuration.acceptedActions)
    }
    
    
    @Test
    func acceptedMoveActionsComeLastInTheOrderOfTheList() throws {
        let configuration = try Configuration(tomlText: minimalText + """
            
            [mailboxes]
            receipts = "Receipts"
            Job_Search-2 = "Job Search"
            
            [actions]
            accept = ["move:Job_Search-2", "keep", "move:receipts", "archive"]
            """)
        
        #expect([.keep, .archive, .move(mailboxKey: "Job_Search-2"), .move(mailboxKey: "receipts")] == configuration.acceptedActions)
        #expect(["receipts": "Receipts", "Job_Search-2": "Job Search"] == configuration.mailboxes.custom)
    }
    
    
    @Test
    func mailboxThatNoActionAcceptsDoesNothing() throws {
        let configuration = try Configuration(tomlText: minimalText + "\n[mailboxes]\nreceipts = \"Receipts\"")
        
        #expect(TriageAction.builtIns == configuration.acceptedActions)
        #expect(["receipts": "Receipts"] == configuration.mailboxes.custom)
    }
    
    
    @Test
    func mailboxNamesBelongToTheirActions() {
        var mailboxes = Configuration.default.mailboxes
        mailboxes.custom = ["receipts": "Receipts"]
        
        #expect([nil, nil, "Archive", "Junk", "Deleted Messages"] == TriageAction.builtIns.map(mailboxes.name(for:)))
        #expect("Receipts" == mailboxes.name(for: .move(mailboxKey: "receipts")))
        #expect(nil == mailboxes.name(for: .move(mailboxKey: "jobs")))
    }
}



private extension Unicode.Scalar {
    
    /// This scalar as it appears in a basic TOML string.
    var escapedForToml: String {
        .control == properties.generalCategory
            ? String(format: "\\u%04X", value)
            : String(self)
    }
}
