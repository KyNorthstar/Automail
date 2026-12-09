//
//  Terminal Console.swift
//  Automail
//
//  Created by Ky directing Claude Opus 5.5 on 2026-12-08.
//

import AutomailCore
import Foundation



/// The terminal where the user runs Automail.
///
/// It writes directly to the standard output, without a buffer, so each line is visible before Automail waits for the user.
public struct TerminalConsole: Console {
    
    /// Uses the standard input, output, and error of the program.
    public init() {}
    
    
    public func write(_ text: String) {
        try? FileHandle.standardOutput.write(contentsOf: Data((text + "\n").utf8))
    }
    
    
    /// Shows a problem to the user, on the standard error, with a line break after it.
    public func writeError(_ text: String) {
        try? FileHandle.standardError.write(contentsOf: Data((text + "\n").utf8))
    }
    
    
    public func readLine() -> String? {
        Swift.readLine()
    }
}
