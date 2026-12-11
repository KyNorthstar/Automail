//
//  Triage Reply.swift
//  Automail
//
//  Created by Ky directing Claude Opus 5.5 on 2026-12-08.
//

import Foundation



/// Claude's decisions for one batch.
///
/// Claude replies in this format. Text before the first line and after the `end` line does not matter.
///
/// ```
/// automail/1.1.0 2026-12-08T150500-0700
/// 1 junk
/// 2 archive
/// end
/// ```
///
/// Each message without one clear decision stays in the inbox.
/// That includes a message that the reply does not name, a message that the reply names more than one time, and a message on a line that Automail does not understand.
public struct TriageReply: Sendable, Equatable {
    
    /// The action for each message number that has exactly one clear decision.
    public let decisions: [Int : TriageAction]
    
    /// The lines between the first line and `end` that Automail did not understand, without the white space at their ends.
    public let unclearLines: [String]
    
    /// The message numbers that the reply names more than one time, from small to large.
    public let repeatedNumbers: [Int]
    
    
    /// Reads Claude's reply to a batch.
    ///
    /// - Parameters:
    ///   - text: All of the text that the user copied from Claude
    ///   - batch: The batch that the reply is for
    ///
    /// - Throws: ``TriageReplyError`` if the text has no complete reply for this batch
    public init(parsing text: String, for batch: Batch) throws {
        let lines = text
            .split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: Self.ignoredEdgeCharacters) }
        
        guard let headerIndex = lines.firstIndex(where: { $0.hasPrefix("automail/") }) else {
            throw TriageReplyError.noReply
        }
        
        let headerWords = lines[headerIndex].split(whereSeparator: \.isWhitespace)
        let foundFormat = String(headerWords.first ?? "")
        let foundBatchId = headerWords.dropFirst().joined(separator: " ")
        
        guard Batch.format == foundFormat else {
            throw TriageReplyError.unknownFormat(found: foundFormat)
        }
        
        guard batch.id == foundBatchId else {
            throw TriageReplyError.otherBatch(found: foundBatchId)
        }
        
        let body = lines[(headerIndex + 1)...]
        guard let endLineIndex = body.firstIndex(of: "end") else {
            throw TriageReplyError.missingEnd
        }
        
        let numbers = Set(batch.entries.map(\.number))
        let acceptedActions = Set(batch.acceptedActions)
        let readDecisions = body[..<endLineIndex]
            .filter { false == $0.isEmpty }
            .map { line in (line: line, decision: Decision(line, numbers: numbers, acceptedActions: acceptedActions)) }
        let clearDecisions = readDecisions.compactMap(\.decision)
        let timesNamed = Dictionary(clearDecisions.map { ($0.number, 1) }, uniquingKeysWith: +)
        
        self.decisions = Dictionary(uniqueKeysWithValues: clearDecisions
            .filter { 1 == timesNamed[$0.number] }
            .map { ($0.number, $0.action) })
        self.unclearLines = readDecisions
            .filter { nil == $0.decision }
            .map(\.line)
        self.repeatedNumbers = timesNamed
            .filter { 1 < $0.value }
            .map(\.key)
            .sorted()
    }
    
    
    /// The characters that Automail removes from the start and end of each line: white space, and the backticks of Markdown code.
    private static let ignoredEdgeCharacters = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "`"))
}



/// One clear line of a reply, e.g. `"12 archive"`.
private struct Decision {
    
    /// The number of the message in its batch.
    let number: Int
    
    /// The action for the message.
    let action: TriageAction
    
    
    /// Reads one line of a reply, or gives `nil` if the line is not clear.
    ///
    /// A clear line has two words: a message number of the batch, written without a sign or extra zeros, and an action that the batch accepts.
    ///
    /// - Parameters:
    ///   - line: One line of the reply, without white space at its ends
    ///   - numbers: The message numbers of the batch
    ///   - acceptedActions: The actions that the batch accepts
    init?(_ line: String, numbers: Set<Int>, acceptedActions: Set<TriageAction>) {
        let words = line.split(whereSeparator: \.isWhitespace)
        
        guard
            2 == words.count,
            let number = Int(words[0]),
            String(number) == words[0],
            numbers.contains(number),
            let action = TriageAction(word: String(words[1])),
            acceptedActions.contains(action)
            else {
                return nil
        }
        
        self.number = number
        self.action = action
    }
}



/// Why Automail did not accept a reply.
public enum TriageReplyError: Error, Equatable, CustomStringConvertible {
    
    /// The text has no line that starts with `automail/`, e.g. because the user did not copy the reply yet.
    case noReply
    
    /// The reply is in a format that this version of Automail does not know, e.g. `automail/2.0.0`.
    case unknownFormat(found: String)
    
    /// The reply is for a different batch, e.g. an earlier one.
    case otherBatch(found: String)
    
    /// The reply has no `end` line, e.g. because the user did not copy all of it.
    case missingEnd
    
    
    public var description: String {
        switch self {
        case .noReply:
            "The clipboard has no reply from Claude. A reply starts with the line `\(Batch.format)` and the batch."
            
        case .unknownFormat(found: let found):
            "The reply uses the format `\(found)`, but Automail can only read `\(Batch.format)`."
            
        case .otherBatch(found: let found):
            found.isEmpty
                ? "The reply does not name a batch."
                : "The reply is for batch `\(found)`, which is not the batch that Automail is waiting for."
            
        case .missingEnd:
            "The reply has no `end` line. Copy all of Claude's reply."
        }
    }
}
