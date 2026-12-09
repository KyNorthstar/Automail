//
//  Header Presenter.swift
//  Automail
//
//  Created by Ky directing Claude Opus 5.5 on 2026-12-08.
//

import Foundation



/// Prepares the header fields of messages for Claude.
///
/// For each text field, it decodes the field, removes hidden characters, hides text that can contain a secret, and limits the length.
/// Use it for all header text that leaves the computer, so that all fields obey the same rules.
///
/// ```swift
/// let presenter = HeaderPresenter(maximumTextLength: 200)
/// let entries = presenter.entries(for: messages)
/// ```
public struct HeaderPresenter: Sendable {
    
    /// The largest number of recipients that one entry shows. A message to more people shows the first ones and the total count.
    public static let maximumRecipientCount = 10
    
    /// The largest number of characters that the secret filter examines in one field.
    ///
    /// This is much larger than the text that Claude sees. Thus, the filter also sees the text after the cut, e.g. the rest of a code.
    private static let examinedLength: UInt = 10_000
    
    /// Prepares the text that Claude sees.
    private let shownSanitizer: TextSanitizer
    
    /// Prepares the text that the secret filter examines.
    private let examinedSanitizer = TextSanitizer(maximumLength: examinedLength)
    
    /// Finds text that can contain a secret.
    private let filter = SecretFilter()
    
    
    /// Creates a presenter with the given length limit.
    ///
    /// - Parameter maximumTextLength: The largest number of characters in each name, address, or subject. Must be at least `1`
    public init(maximumTextLength: Int) {
        self.shownSanitizer = TextSanitizer(maximumLength: UInt(max(1, maximumTextLength)))
    }
    
    
    /// The entries for a batch, numbered from `1` in the order of the messages.
    public func entries(for messages: [InboxMessage]) -> [BatchEntry] {
        messages.enumerated().map { offset, message in
            entry(number: offset + 1, for: message)
        }
    }
    
    
    /// The entry with the given number for one message.
    public func entry(number: Int, for message: InboxMessage) -> BatchEntry {
        let senders = message.from.compactMap(text(of:))
        let recipients = message.to.compactMap(text(of:))
        let subject = message.subject.map(presented)
        
        return BatchEntry(number: number,
                          id: message.id,
                          received: message.received,
                          from: senders.isEmpty ? nil : senders.joined(separator: ", "),
                          to: Array(recipients.prefix(Self.maximumRecipientCount)),
                          recipientCount: recipients.count,
                          subject: subject?.shownText,
                          hiddenReason: subject?.hiddenReason)
    }
    
    
    /// The text that Claude sees for one address, e.g. `"Ky <ky@example.com>"`, or `nil` if the address has no usable part.
    ///
    /// A display name that can contain a secret, or that cannot be decoded, does not appear. The address stays.
    private func text(of address: MailAddress) -> String? {
        let name = address.name.map(presented)?.shownText.flatMap(\.nonEmpty)
        let mailAddress = address.address.flatMap { shownSanitizer.sanitizing($0).nonEmpty }
        
        switch (name, mailAddress) {
        case (.some(let name), .some(let mailAddress)):
            return "\(name) <\(mailAddress)>"
            
        case (.some(let name), nil):
            return name
            
        case (nil, .some(let mailAddress)):
            return mailAddress
            
        case (nil, nil):
            return nil
        }
    }
    
    
    /// The text that Claude sees for one raw header field, or the reason to hide it.
    private func presented(_ bytes: [UInt8]) -> PresentedText {
        guard let decoded = String(headerField: bytes) else {
            return .hidden(reason: .undecodable)
        }
        
        let examined = examinedSanitizer.sanitizing(decoded)
        
        if let reason = filter.reasonToHide(examined) {
            return .hidden(reason: reason)
        }
        else {
            return .shown(text: shownSanitizer.sanitizing(examined))
        }
    }
}



/// The text of one header field after ``HeaderPresenter`` examined it.
private enum PresentedText {
    
    /// Claude can see this text.
    case shown(text: String)
    
    /// Claude cannot see the field, for this reason.
    case hidden(reason: HiddenReason)
    
    
    /// The text that Claude can see, or `nil` if the field is hidden.
    var shownText: String? {
        switch self {
        case .shown(text: let text):
            text
            
        case .hidden(reason: _):
            nil
        }
    }
    
    
    /// Why the field is hidden, or `nil` if it is not.
    var hiddenReason: HiddenReason? {
        switch self {
        case .shown(text: _):
            nil
            
        case .hidden(reason: let reason):
            reason
        }
    }
}



private extension String {
    
    /// This text, or `nil` if it is empty.
    var nonEmpty: String? {
        isEmpty ? nil : self
    }
}



// MARK: - Batch entry

/// One message as Claude sees it: decoded, sanitized, and without secrets.
public struct BatchEntry: Sendable, Equatable {
    
    /// The number of this message in its batch, from `1`. Claude's reply uses this number.
    public let number: Int
    
    /// The identifier of the message in the inbox.
    public let id: MessageId
    
    /// When the server received the message, or `nil` if the server did not say.
    public let received: Date?
    
    /// The sender, e.g. `"dbrand <hello@dbrand.com>"`, or `nil` if the message names no sender.
    public let from: String?
    
    /// The recipients in the `To` field. If there are more than ``HeaderPresenter/maximumRecipientCount``, this has only the first ones.
    public let to: [String]
    
    /// The number of all recipients in the `To` field, which can be more than the number in ``to``.
    public let recipientCount: Int
    
    /// The subject, or `nil` if the message has no subject or Automail hid it.
    public let subject: String?
    
    /// Why Automail hid the subject, or `nil` if it did not.
    public let hiddenReason: HiddenReason?
    
    
    /// Creates an entry. Use ``HeaderPresenter`` to make entries from messages.
    public init(number: Int,
                id: MessageId,
                received: Date?,
                from: String?,
                to: [String],
                recipientCount: Int,
                subject: String?,
                hiddenReason: HiddenReason?) {
        self.number = number
        self.id = id
        self.received = received
        self.from = from
        self.to = to
        self.recipientCount = recipientCount
        self.subject = subject
        self.hiddenReason = hiddenReason
    }
}
