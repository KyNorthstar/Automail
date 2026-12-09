import Testing

@testable import AutomailCore



/// Protects the line numbers that ``TomlKeyLocator`` gives, which error messages show to the user.
struct TomlKeyLocatorTests {
    
    @Test
    func tablesAndKeysHaveTheirLines() {
        let locator = TomlKeyLocator("""
            # Comment
            
            [server]
            host = "imap.mail.me.com" # Comment
              port=993
            
            [batch]
            size = 50
            """)
        
        #expect(3 == locator.line(of: ["server"]))
        #expect(4 == locator.line(of: ["server", "host"]))
        #expect(5 == locator.line(of: ["server", "port"]))
        #expect(8 == locator.line(of: ["batch", "size"]))
        #expect(nil == locator.line(of: ["text"]))
        #expect(nil == locator.line(of: []))
    }
    
    
    @Test
    func unknownKeyInAKnownTableGivesTheLineOfTheTable() {
        let locator = TomlKeyLocator("[batch]\nsize = 50\n")
        
        #expect(1 == locator.line(of: ["batch", "sizee"]))
    }
    
    
    @Test
    func dottedKeysDefineTheirTables() {
        let locator = TomlKeyLocator("""
            server.username = "ky"
            a . b . c = 1
            """)
        
        #expect(1 == locator.line(of: ["server"]))
        #expect(1 == locator.line(of: ["server", "username"]))
        #expect(2 == locator.line(of: ["a", "b"]))
        #expect(2 == locator.line(of: ["a", "b", "c"]))
    }
    
    
    @Test
    func quotedKeysHaveTheirText() {
        let locator = TomlKeyLocator(#"""
            "quoted key" = 1
            'literal key' = 2
            "escAped" = 3
            [ "my table" . 'sub' ]
            key = 4
            """#)
        
        #expect(1 == locator.line(of: ["quoted key"]))
        #expect(2 == locator.line(of: ["literal key"]))
        #expect(3 == locator.line(of: ["escAped"]))
        #expect(5 == locator.line(of: ["my table", "sub", "key"]))
    }
    
    
    @Test
    func multiLineValuesDoNotHideLaterLinesOrMakeKeys() {
        let locator = TomlKeyLocator(#"""
            text = """
            fake = 1
            [fake]
            """
            literal = '''
            fake2 = 2 '''
            list = [
              "a]", # comment ]
              'b', """c
            """,
            ]
            table = { a = 1, b = [1,
              2] }
            last = 1
            """#)
        
        #expect(1 == locator.line(of: ["text"]))
        #expect(nil == locator.line(of: ["fake"]))
        #expect(5 == locator.line(of: ["literal"]))
        #expect(nil == locator.line(of: ["fake2"]))
        #expect(7 == locator.line(of: ["list"]))
        #expect(12 == locator.line(of: ["table"]))
        #expect(12 == locator.line(of: ["table", "a"]))
        #expect(14 == locator.line(of: ["last"]))
    }
    
    
    @Test
    func arrayOfTablesHasTheLineOfItsFirstHeader() {
        let locator = TomlKeyLocator("[[item]]\nname = 1\n[[item]]\nname = 2\n")
        
        #expect(1 == locator.line(of: ["item"]))
        #expect(2 == locator.line(of: ["item", "name"]))
    }
    
    
    @Test
    func windowsLineBreaksAndByteOrderMarkAreRead() {
        let locator = TomlKeyLocator("\u{FEFF}[batch]\r\n\r\nsize = 50\r\n")
        
        #expect(1 == locator.line(of: ["batch"]))
        #expect(3 == locator.line(of: ["batch", "size"]))
    }
}
