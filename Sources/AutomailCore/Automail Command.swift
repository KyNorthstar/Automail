//
//  Automail Command.swift
//  Automail
//
//  Created by Ky directing Claude Opus 5.5 on 2026-12-08.
//



/// What the user asks for on the command line.
///
/// ```swift
/// let command = AutomailCommand(arguments: Array(CommandLine.arguments.dropFirst()))
/// ```
public enum AutomailCommand: Equatable, Sendable {
    
    /// `automail`: give a batch to Claude, and move messages after Claude replies and the user approves.
    case triage
    
    /// `automail password`: save the password of the mail account.
    case savePassword
    
    /// `automail help`, `automail -h`, or `automail --help`: show the usage.
    case help
    
    /// Arguments that Automail does not know.
    case unknown(arguments: String)
    
    
    /// The command for the arguments after the name of the program.
    public init(arguments: [String]) {
        switch arguments {
        case []:
            self = .triage
            
        case ["password"]:
            self = .savePassword
            
        case ["help"], ["-h"], ["--help"]:
            self = .help
            
        default:
            self = .unknown(arguments: arguments.joined(separator: " "))
        }
    }
    
    
    /// How to use Automail, for `automail help`.
    public static let usage = """
        Usage:
          automail            Gives the headers of the newest messages in the inbox to Claude, through the clipboard.
                              Then it reads Claude's reply from the clipboard, and moves messages after you approve.
          automail password   Saves the password of the mail account in the password store of the system.
          automail help       Shows this text.
        
        Automail reads its settings from automail.toml in the current directory.
        If the file does not exist, Automail creates it with the default settings.
        """
}
