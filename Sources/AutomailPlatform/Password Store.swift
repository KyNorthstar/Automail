//
//  Password Store.swift
//  Automail
//
//  Created by Ky directing Claude Opus 5.5 on 2026-12-08.
//

import Foundation



/// The place where the system keeps the password of the mail account: the keychain of macOS, or the Secret Service of Linux.
///
/// The settings file of Automail never contains the password.
/// The system keeps it encrypted, and can ask the user before it gives it to a program.
///
/// - macOS: the login keychain, through `security`, which is part of macOS.
/// - Linux: the Secret Service (e.g. GNOME Keyring or KDE Wallet), through `secret-tool`, from the package `libsecret` on Arch Linux.
///
/// The item has the service `automail` and the account from ``AutomailCore/Configuration/Server/account``,
/// e.g. `ky@icloud.com at imap.mail.me.com`.
///
/// ```swift
/// let store = try PasswordStore.current()
/// let password = try store.password(for: configuration.server.account)
/// ```
public struct PasswordStore: Sendable {
    
    /// The tool of the store.
    let kind: Kind
    
    
    /// Uses the given tool.
    init(kind: Kind) {
        self.kind = kind
    }
    
    
    /// The password store of this computer.
    ///
    /// - Throws: ``SystemToolError/noPasswordStore`` on Linux if `secret-tool` is not in `PATH`
    public static func current() throws -> Self {
        #if os(macOS)
        return Self(kind: .keychain)
        #else
        if let secretTool = ExternalTool.locate("secret-tool", searchPath: ProcessInfo.processInfo.environment["PATH"]) {
            return Self(kind: .secretService(secretTool: secretTool))
        }
        else {
            throw SystemToolError.noPasswordStore
        }
        #endif
    }
    
    
    /// The saved password of the account.
    ///
    /// - Parameter account: The account, from ``AutomailCore/Configuration/Server/account``
    /// - Throws: ``SystemToolError/missingPassword(account:)`` if the store has no password for the account, or does not give it
    public func password(for account: String) throws -> String {
        let output: Data
        
        do {
            output = try lookupTool(for: account).output()
        }
        catch SystemToolError.failed(tool: _, status: _) {
            throw SystemToolError.missingPassword(account: account)
        }
        
        guard let text = String(data: output, encoding: .utf8) else {
            throw SystemToolError.notText(tool: lookupTool(for: account).name)
        }
        
        let password = text.hasSuffix("\n") ? String(text.dropLast()) : text
        
        guard false == password.isEmpty else {
            throw SystemToolError.missingPassword(account: account)
        }
        
        return password
    }
    
    
    /// Asks the user for the password on the terminal, and saves it. It replaces a saved password of the same account.
    ///
    /// The tool of the system asks for the password, so Automail never sees what the user types.
    ///
    /// - Parameter account: The account, from ``AutomailCore/Configuration/Server/account``
    /// - Throws: ``SystemToolError`` if the tool cannot save the password
    public func savePassword(for account: String) throws {
        try saveTool(for: account).runOnTerminal()
    }
}



// MARK: - Tools

extension PasswordStore {
    
    /// The tools of one kind of password store.
    enum Kind: Equatable, Sendable {
        
        /// The keychain of macOS, through `security`.
        case keychain(security: URL)
        
        /// The Secret Service of Linux, through `secret-tool`.
        case secretService(secretTool: URL)
        
        
        /// The keychain of macOS. `security` is always at the same place.
        static let keychain = Self.keychain(security: URL(fileURLWithPath: "/usr/bin/security"))
    }
    
    
    /// The service name of the item, which the keychain and the Secret Service show.
    static let serviceName = "automail"
    
    
    /// The tool that gives the saved password.
    ///
    /// `security … -w` writes only the password, with a line break. `secret-tool lookup` writes only the password, without a line break if its output is not a terminal.
    func lookupTool(for account: String) -> ExternalTool {
        switch kind {
        case .keychain(security: let security):
            ExternalTool(security, ["find-generic-password", "-s", Self.serviceName, "-a", account, "-w"])
            
        case .secretService(secretTool: let secretTool):
            ExternalTool(secretTool, ["lookup", "service", Self.serviceName, "account", account])
        }
    }
    
    
    /// The tool that asks the user for the password, and saves it.
    ///
    /// `security add-generic-password` asks for the password because `-w` is the last argument, and `-U` replaces a saved password.
    /// `secret-tool store` asks for the password because its input is the terminal.
    func saveTool(for account: String) -> ExternalTool {
        switch kind {
        case .keychain(security: let security):
            ExternalTool(security, ["add-generic-password", "-U", "-s", Self.serviceName, "-a", account, "-w"])
            
        case .secretService(secretTool: let secretTool):
            ExternalTool(secretTool, ["store", "--label=Automail password for \(account)", "service", Self.serviceName, "account", account])
        }
    }
}
