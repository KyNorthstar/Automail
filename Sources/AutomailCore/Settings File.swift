//
//  Settings File.swift
//  Automail
//
//  Created by Ky directing Claude Opus 5.5 on 2026-12-08.
//

import Foundation



/// The settings file of Automail, e.g. `automail.toml`.
///
/// At the first run, the file does not exist. Automail then creates it with the default settings and their comments, and stops, so that the user can write the user name in it.
/// Automail never changes a file that exists.
///
/// ```swift
/// switch try SettingsFile(url: url).load() {
/// case .created:
///     // Tell the user to edit the file.
/// case .loaded(configuration: let configuration):
///     // Use the settings.
/// }
/// ```
public struct SettingsFile: Sendable {
    
    /// The location of the file.
    public let url: URL
    
    
    /// Uses the file at the given location.
    public init(url: URL) {
        self.url = url
    }
    
    
    /// Reads the settings, or creates the file with the default settings if it does not exist.
    ///
    /// - Throws: ``SettingsFileError`` if Automail cannot read or create the file, and ``ConfigurationError`` if a setting in the file is not valid
    public func load() throws -> LoadResult {
        if FileManager.default.fileExists(atPath: url.path) {
            let text: String
            
            do {
                text = try String(contentsOf: url, encoding: .utf8)
            }
            catch {
                throw SettingsFileError.unreadable(path: url.path, reason: error.localizedDescription)
            }
            
            return .loaded(configuration: try Configuration(tomlText: text))
        }
        else {
            do {
                try Data(Configuration.defaultFileText.utf8).write(to: url, options: .withoutOverwriting)
            }
            catch {
                throw SettingsFileError.notCreated(path: url.path, reason: error.localizedDescription)
            }
            
            return .created
        }
    }
    
    
    
    /// What ``load()`` found.
    public enum LoadResult: Equatable, Sendable {
        
        /// The file did not exist, so Automail created it with the default settings. The user must edit it before Automail can connect.
        case created
        
        /// The file exists, and its settings are valid.
        case loaded(configuration: Configuration)
    }
}



/// A problem with the settings file itself, and not with a setting in it.
public enum SettingsFileError: Error, Equatable, Sendable, CustomStringConvertible {
    
    /// The file exists, but Automail cannot read it as UTF-8 text.
    case unreadable(path: String, reason: String)
    
    /// The file did not exist, and Automail could not create it.
    case notCreated(path: String, reason: String)
    
    
    public var description: String {
        switch self {
        case .unreadable(path: let path, reason: let reason):
            "Automail could not read its settings file \(path): \(reason)"
            
        case .notCreated(path: let path, reason: let reason):
            "Automail could not create its settings file \(path): \(reason)"
        }
    }
}
