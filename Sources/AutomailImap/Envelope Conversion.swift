//
//  Envelope Conversion.swift
//  Automail
//
//  Created by Ky directing Claude Opus 5.5 on 2026-12-08.
//

import AutomailCore
import Foundation
import NIOCore
import NIOIMAP



extension InboxMessage {
    
    /// The message that the attributes of a `FETCH` response describe, or `nil` if they have no UID.
    ///
    /// The text fields stay raw bytes. ``HeaderPresenter`` decodes and examines them later.
    init?(attributes: [MessageAttribute]) {
        var uid: UID?
        var received: Date?
        var envelope: Envelope?
        
        for attribute in attributes {
            switch attribute {
            case .uid(let value):
                uid = value
                
            case .internalDate(let value):
                received = Date(serverDate: value)
                
            case .envelope(let value):
                envelope = value
                
            default:
                break
            }
        }
        
        guard let uid else {
            return nil
        }
        
        self.init(id: MessageId(rawValue: uid.rawValue),
                  received: received,
                  from: envelope?.from.mailAddresses ?? [],
                  to: envelope?.to.mailAddresses ?? [],
                  subject: envelope?.subject.map(\.bytes))
    }
}



private extension Date {
    
    /// The time of an IMAP `INTERNALDATE`, or `nil` if it is not a real time.
    init?(serverDate: ServerMessageDate) {
        let parts = serverDate.components
        
        guard
            let timeZone = TimeZone(secondsFromGMT: parts.zoneMinutes * 60),
            let date = DateComponents(calendar: Calendar(identifier: .gregorian),
                                      timeZone: timeZone,
                                      year: parts.year,
                                      month: parts.month,
                                      day: parts.day,
                                      hour: parts.hour,
                                      minute: parts.minute,
                                      second: parts.second).date
            else {
                return nil
        }
        
        self = date
    }
}



private extension Array<EmailAddressListElement> {
    
    /// The addresses of this list. A group gives its members, or its name if it has no members.
    var mailAddresses: [MailAddress] {
        flatMap { element in
            switch element {
            case .singleAddress(let address):
                [MailAddress(address)]
                
            case .group(let group):
                group.children.isEmpty
                    ? [MailAddress(name: group.groupName.bytes, address: nil)]
                    : group.children.map(MailAddress.init)
            }
        }
    }
}



private extension MailAddress {
    
    /// An address from an `ENVELOPE`.
    ///
    /// The server gives the start of a group that it did not close as an address without a host. Its mailbox part is the name of the group.
    init(_ address: EmailAddress) {
        let name = address.personName?.bytes
        
        switch (address.mailbox, address.host) {
        case (.some(let mailbox), .some(let host)):
            self.init(name: name, address: mailbox.text + "@" + host.text)
            
        case (.some(let mailbox), nil):
            self.init(name: name ?? mailbox.bytes, address: nil)
            
        case (nil, _):
            self.init(name: name, address: nil)
        }
    }
}



private extension ByteBuffer {
    
    /// The readable bytes.
    var bytes: [UInt8] {
        Array(readableBytesView)
    }
    
    
    /// The readable bytes as UTF-8 text. A byte that is not UTF-8 becomes `�`, which ``TextSanitizer`` keeps visible.
    var text: String {
        String(decoding: readableBytesView, as: UTF8.self)
    }
}
