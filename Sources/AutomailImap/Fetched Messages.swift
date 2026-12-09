//
//  Fetched Messages.swift
//  Automail
//
//  Created by Ky directing Claude Opus 5.5 on 2026-12-08.
//

import AutomailCore
import Foundation
import IMAPCommands
import NIOIMAP



/// Collects the parts of `FETCH` responses into messages.
///
/// The IMAP library gives each `FETCH` response in parts: a start, the attributes, the bytes of the header, and an end.
/// Give each response to ``add(_:)``, then read ``messages``.
struct FetchedMessages {
    
    /// The largest number of header bytes that Automail keeps for one message.
    ///
    /// The header of a real message is much smaller. This limit stops a message with a very large header from using too much memory.
    /// The fields in the bytes after the limit are lost.
    static let maximumHeaderLength = 131_072
    
    /// The messages that Automail asked for. A response about a different message, e.g. a change of flags by a different program, is ignored.
    private let requested: UIDSet
    
    /// The parts of the response that is in progress.
    private var current: FetchedParts?
    
    /// The parts of each message, from complete responses.
    private var partsById: [MessageId : FetchedParts] = [:]
    
    
    /// Starts to collect the responses about the given messages.
    init(requested: UIDSetNonEmpty) {
        self.requested = requested.set
    }
    
    
    /// Adds one response. A response that is not a part of a `FETCH` response is ignored.
    mutating func add(_ response: Response) {
        if case .fetch(let part) = response {
            add(part)
        }
    }
    
    
    /// The messages that the server gave, with the fields of their headers.
    var messages: [MessageId : InboxMessage] {
        partsById.reduce(into: [:]) { messages, element in
            let header = MessageHeader(parsing: element.value.header ?? [])
            messages[element.key] = InboxMessage(id: element.key,
                                                 received: element.value.received,
                                                 from: header.from,
                                                 to: header.to,
                                                 subject: header.subject)
        }
    }
    
    
    /// Adds one part of a `FETCH` response.
    private mutating func add(_ part: FetchResponse) {
        switch part {
        case .start(_):
            current = FetchedParts()
            
        case .startUID(let uid):
            current = FetchedParts(uid: uid)
            
        case .simpleAttribute(.uid(let uid)):
            current?.uid = uid
            
        case .simpleAttribute(.internalDate(let date)):
            current?.received = Date(serverDate: date)
            
        case .simpleAttribute(.nilBody(_)), .streamingBegin(kind: _, byteCount: _):
            current?.startHeader()
            
        case .simpleAttribute(_), .streamingEnd:
            break
            
        case .streamingBytes(let bytes):
            current?.appendHeader(bytes.readableBytesView)
            
        case .finish:
            if let parts = current, let uid = parts.uid, requested.contains(uid) {
                let id = MessageId(rawValue: uid.rawValue)
                partsById[id] = partsById[id].map { $0.merging(parts) } ?? parts
            }
            
            current = nil
        }
    }
}



/// The parts of one message from one or more `FETCH` responses.
private struct FetchedParts {
    
    /// The UID of the message, or `nil` if the response did not give it.
    var uid: UID?
    
    /// The `INTERNALDATE` of the message.
    var received: Date?
    
    /// The raw bytes of the header, or `nil` if the response did not give the header.
    var header: [UInt8]?
    
    
    /// Records that the response has a header, also if it is empty.
    mutating func startHeader() {
        header = header ?? []
    }
    
    
    /// Adds bytes of the header, up to ``FetchedMessages/maximumHeaderLength``.
    mutating func appendHeader(_ bytes: some Collection<UInt8>) {
        var header = self.header ?? []
        header += bytes.prefix(max(0, FetchedMessages.maximumHeaderLength - header.count))
        self.header = header
    }
    
    
    /// These parts, with the parts of a later response about the same message where these have none.
    func merging(_ later: Self) -> Self {
        Self(uid: uid ?? later.uid, received: received ?? later.received, header: header ?? later.header)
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
