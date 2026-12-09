import Foundation
import Testing

import AutomailCore



/// Protects the first run and the promise that Automail never changes a settings file that exists.
struct SettingsFileTests {
    
    /// A new, empty directory, with a space in its name.
    private func makeDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("automail settings \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
    
    
    @Test
    func firstRunCreatesTheDefaultFile() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("automail.toml")
        
        #expect(.created == (try SettingsFile(url: url).load()))
        #expect(Configuration.defaultFileText == (try String(contentsOf: url, encoding: .utf8)))
    }
    
    
    @Test
    func defaultFileNeedsAUserName() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("automail.toml")
        _ = try SettingsFile(url: url).load()
        
        #expect(throws: ConfigurationError.self) {
            try SettingsFile(url: url).load()
        }
    }
    
    
    @Test
    func existingFileIsReadAndNotChanged() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("automail.toml")
        let text = "[server]\nusername = \"ky@icloud.com\"\n"
        try Data(text.utf8).write(to: url)
        
        let result = try SettingsFile(url: url).load()
        
        #expect(.loaded(configuration: try Configuration(tomlText: text)) == result)
        #expect(text == (try String(contentsOf: url, encoding: .utf8)))
    }
    
    
    @Test
    func fileThatIsNotUtf8IsAnError() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("automail.toml")
        try Data([0xFF, 0xFE, 0x00]).write(to: url)
        
        #expect(throws: SettingsFileError.self) {
            try SettingsFile(url: url).load()
        }
    }
    
    
    @Test
    func missingDirectoryIsAnError() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("automail-missing-\(UUID().uuidString)/automail.toml")
        
        #expect(throws: SettingsFileError.self) {
            try SettingsFile(url: url).load()
        }
    }
}



/// Protects the command-line interface.
struct AutomailCommandTests {
    
    @Test(arguments: [
        ([], AutomailCommand.triage),
        (["password"], .savePassword),
        (["help"], .help),
        (["-h"], .help),
        (["--help"], .help),
        (["Password"], .unknown(arguments: "Password")),
        (["password", "extra"], .unknown(arguments: "password extra")),
        (["--delete-everything"], .unknown(arguments: "--delete-everything")),
    ] as [([String], AutomailCommand)])
    func arguments(arguments: [String], expected: AutomailCommand) {
        #expect(expected == AutomailCommand(arguments: arguments))
    }
}
