//
//  Kept Messages.swift
//  Automail
//
//  Created by Ky directing Claude Opus 5.5 on 2026-12-08.
//

import Foundation



/// The messages that Claude decided to leave in the inbox, so that Automail does not send them to Claude again.
///
/// Without this record, each batch would contain the kept messages again. Then a full inbox could fill each batch with messages that Claude already saw.
/// A message without a clear decision is not in this record, so it goes into a later batch again.
///
/// The record belongs to one account and one ``InboxListing/version``. For a different account or version, it is empty.
public struct KeptMessages: Codable, Sendable, Equatable {
    
    /// The account of the messages, from ``Configuration/Server/account``.
    public let account: String
    
    /// The ``InboxListing/version`` of the inbox when Automail saved this record.
    public let inboxVersion: UInt32
    
    /// The messages that Claude decided to leave in the inbox.
    public let ids: Set<MessageId>
    
    
    /// Creates a record.
    public init(account: String, inboxVersion: UInt32, ids: Set<MessageId>) {
        self.account = account
        self.inboxVersion = inboxVersion
        self.ids = ids
    }
    
    
    /// The record that applies to an account and its inbox now.
    ///
    /// This is the saved record without the messages that are no longer in the inbox. If the saved record is for a different account or inbox version, this is an empty record.
    ///
    /// - Parameters:
    ///   - saved: The record from an earlier run, or `nil` if there is none
    ///   - account: The account now, from ``Configuration/Server/account``
    ///   - listing: All messages in the inbox now
    public static func current(saved: Self?, account: String, listing: InboxListing) -> Self {
        let savedIds = saved
            .filter { account == $0.account && listing.version == $0.inboxVersion }
            .map(\.ids)
            ?? []
        
        return Self(account: account, inboxVersion: listing.version, ids: savedIds.intersection(listing.ids))
    }
    
    
    /// The newest messages in the inbox that are not in this record, from newest to oldest.
    ///
    /// - Parameters:
    ///   - count: The largest number of messages to give
    ///   - listing: All messages in the inbox
    public func newestUnkept(_ count: Int, in listing: InboxListing) -> [MessageId] {
        Array(listing.ids
            .filter { false == ids.contains($0) }
            .sorted(by: >)
            .prefix(max(0, count)))
    }
    
    
    /// This record with more kept messages.
    public func adding(_ newIds: some Sequence<MessageId>) -> Self {
        Self(account: account, inboxVersion: inboxVersion, ids: ids.union(newIds))
    }
    
    
    /// Writes the identifiers from small to large, so that the same record always gives the same file.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(account, forKey: .account)
        try container.encode(inboxVersion, forKey: .inboxVersion)
        try container.encode(ids.sorted(), forKey: .ids)
    }
}



private extension Optional {
    
    /// This value if it obeys a condition, or `nil`.
    func filter(_ isIncluded: (Wrapped) -> Bool) -> Self {
        flatMap { isIncluded($0) ? $0 : nil }
    }
}



// MARK: - Storage

/// Keeps the ``KeptMessages`` record between runs of Automail.
public protocol KeptMessagesStore: Sendable {
    
    /// The saved record, or `nil` if there is none.
    ///
    /// - Throws: An error if a record exists but cannot be read
    func load() throws -> KeptMessages?
    
    /// Saves a record, and replaces the record from before.
    func save(_ kept: KeptMessages) throws
}



/// Keeps the ``KeptMessages`` record in a JSON file.
///
/// The file contains the account name and numbers, but no text from messages.
public struct KeptMessagesFile: KeptMessagesStore {
    
    /// The location of the file.
    public let url: URL
    
    
    /// Uses the file at the given location. The file does not need to exist.
    public init(url: URL) {
        self.url = url
    }
    
    
    public func load() throws -> KeptMessages? {
        if FileManager.default.fileExists(atPath: url.path) {
            return try JSONDecoder().decode(KeptMessages.self, from: Data(contentsOf: url))
        }
        else {
            return nil
        }
    }
    
    
    public func save(_ kept: KeptMessages) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(kept).write(to: url, options: .atomic)
    }
}
