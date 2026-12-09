//
//  Inbox.swift
//  Automail
//
//  Created by Ky directing Claude Opus 5.5 on 2026-12-08.
//

import Foundation



/// The number that identifies a message in the inbox, e.g. an IMAP UID.
///
/// The server keeps this number for the message while the inbox has the same ``InboxListing/version``.
/// A newer message has a larger number.
public struct MessageId: RawRepresentable, Hashable, Comparable, Codable, Sendable {
    
    /// The number from the server.
    public let rawValue: UInt32
    
    
    /// Wraps a number from the server.
    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }
    
    
    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}



/// The messages in the inbox at one time.
public struct InboxListing: Sendable, Equatable {
    
    /// A number that changes when the server gives new identifiers to all messages, e.g. the IMAP UIDVALIDITY.
    ///
    /// If this number changes, all ``MessageId`` values from before are not valid.
    public var version: UInt32
    
    /// The identifiers of all messages in the inbox.
    public var ids: [MessageId]
    
    
    /// Creates a listing.
    public init(version: UInt32, ids: [MessageId]) {
        self.version = version
        self.ids = ids
    }
}



/// The header fields of one message, as the server gives them.
///
/// The text fields are raw bytes, because Automail must decode, sanitize, and filter them before it shows them.
/// ``HeaderPresenter`` does those steps.
public struct InboxMessage: Sendable, Equatable {
    
    /// The identifier of this message in the inbox.
    public var id: MessageId
    
    /// When the server received the message, or `nil` if the server did not say.
    ///
    /// This comes from the server, not from the sender, so a sender cannot change it.
    public var received: Date?
    
    /// The addresses in the `From` field.
    public var from: [MailAddress]
    
    /// The addresses in the `To` field.
    public var to: [MailAddress]
    
    /// The raw bytes of the `Subject` field, or `nil` if the message has no subject.
    public var subject: [UInt8]?
    
    
    /// Creates a message from the fields that the server gives.
    public init(id: MessageId, received: Date?, from: [MailAddress], to: [MailAddress], subject: [UInt8]?) {
        self.id = id
        self.received = received
        self.from = from
        self.to = to
        self.subject = subject
    }
}



/// One address from a header field, e.g. `Ky <ky@example.com>`.
public struct MailAddress: Sendable, Equatable {
    
    /// The raw bytes of the display name, e.g. `"Ky"`, or `nil` if the address has no name.
    public var name: [UInt8]?
    
    /// The address, e.g. `"ky@example.com"`, or `nil` if there is no address (e.g. an empty group).
    public var address: String?
    
    
    /// Creates an address from the parts that the server gives.
    public init(name: [UInt8]?, address: String?) {
        self.name = name
        self.address = address
    }
}
