//
//  Automail Program.swift
//  automail
//
//  Created by Ky directing Claude Opus 5.5 on 2026-12-08.
//

import AutomailCore
import AutomailImap
import AutomailPlatform
import Foundation



/// The commands of Automail, with the real mail server, clipboard, password store, and terminal.
///
/// The settings file (`automail.toml`) and the record of kept messages (`automail state.json`) are in the current directory.
/// Thus, one directory is one account. The repository ignores these two files.
struct AutomailProgram {
    
    /// The terminal of the user.
    private let console = TerminalConsole()
    
    /// The settings file.
    private let settingsUrl: URL
    
    /// The record of the messages that Claude kept, which Automail reads at each run.
    private let stateUrl: URL
    
    
    /// Uses the files in the given directory.
    private init(directory: URL) {
        settingsUrl = directory.appendingPathComponent("automail.toml")
        stateUrl = directory.appendingPathComponent("automail state.json")
    }
    
    
    /// Runs the command in the arguments of the program, and gives the exit status.
    ///
    /// - Parameter arguments: All arguments of the program, with the name of the program first, e.g. `CommandLine.arguments`
    static func run(arguments: [String]) async -> ExitStatus {
        let program = Self(directory: URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
        return await program.run(AutomailCommand(arguments: Array(arguments.dropFirst())))
    }
    
    
    /// Runs one command. Each problem becomes a message on the standard error.
    private func run(_ command: AutomailCommand) async -> ExitStatus {
        do {
            switch command {
            case .triage:
                if let configuration = try loadSettings() {
                    return try await triage(with: configuration)
                }
                else {
                    return .success
                }
                
            case .savePassword:
                if let configuration = try loadSettings() {
                    return try savePassword(with: configuration)
                }
                else {
                    return .success
                }
                
            case .help:
                console.write(AutomailCommand.usage)
                return .success
                
            case .unknown(arguments: let arguments):
                console.writeError("Automail does not know the command \"\(arguments)\".\n\n\(AutomailCommand.usage)")
                return .usage
            }
        }
        catch let error as ConfigurationError {
            console.writeError("The settings in \(settingsUrl.path) have problems:\n\(error)")
            return .failure
        }
        catch {
            console.writeError("\(error)")
            return .failure
        }
    }
}



// MARK: - Commands

private extension AutomailProgram {
    
    /// Gives a batch to Claude, and moves messages after Claude replies and the user approves.
    ///
    /// It finds the clipboard before it gets the password, so that a missing clipboard tool does not open the password store.
    func triage(with configuration: Configuration) async throws -> ExitStatus {
        let clipboard = try SystemClipboard.current()
        let password = try PasswordStore.current().password(for: configuration.server.account)
        let session = TriageSession(configuration: configuration,
                                    provider: ImapMailProvider(server: configuration.server, password: password),
                                    clipboard: clipboard,
                                    console: console,
                                    keptStore: KeptMessagesFile(url: stateUrl))
        
        switch try await session.run() {
        case .noMessages, .stoppedByUser:
            return .success
            
        case .done(report: let report):
            return report.isComplete ? .success : .failure
        }
    }
    
    
    /// Saves the password of the account. The tool of the password store asks the user for it.
    func savePassword(with configuration: Configuration) throws -> ExitStatus {
        let account = configuration.server.account
        let store = try PasswordStore.current()
        console.write("""
            Type the password for \(account).
            For iCloud Mail, this is an app-specific password. The password store of the system reads it, so Automail never sees it.
            """)
        try store.savePassword(for: account)
        console.write("Automail saved the password for \(account).")
        return .success
    }
    
    
    /// The settings, or `nil` if the settings file did not exist.
    ///
    /// Then Automail created the file, and tells the user to edit it. The default settings have no user name, so Automail cannot continue.
    func loadSettings() throws -> Configuration? {
        switch try SettingsFile(url: settingsUrl).load() {
        case .created:
            console.write("""
                Automail created its settings file: \(settingsUrl.path)
                1. Write your user name in it, e.g. "name@icloud.com".
                2. Run `automail password` to save the password of the account.
                3. Run `automail` again.
                """)
            return nil
            
        case .loaded(configuration: let configuration):
            return configuration
        }
    }
}



/// The exit status of Automail.
enum ExitStatus: Int32 {
    
    /// Automail did what the user asked, or the user stopped it.
    case success = 0
    
    /// A problem stopped Automail, or a move failed.
    case failure = 1
    
    /// The arguments are not valid. The number is `EX_USAGE` of `sysexits.h`.
    case usage = 64
}
