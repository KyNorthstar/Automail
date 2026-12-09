//
//  System Clipboard.swift
//  Automail
//
//  Created by Ky directing Claude Opus 5.5 on 2026-12-08.
//

import AutomailCore
import Foundation



/// The clipboard of the computer, through the command-line tools of the system.
///
/// - macOS: `pbcopy` and `pbpaste`, which are part of macOS.
/// - Linux with Wayland: `wl-copy` and `wl-paste`, from the package `wl-clipboard`.
/// - Linux with X11: `xclip`.
///
/// ```swift
/// let clipboard = try SystemClipboard.current()
/// try clipboard.copy(batch.text)
/// ```
public struct SystemClipboard: Clipboard {
    
    /// The tools of the clipboard.
    let kind: Kind
    
    
    /// Uses the given tools.
    init(kind: Kind) {
        self.kind = kind
    }
    
    
    /// The clipboard of this computer.
    ///
    /// On Linux, this uses Wayland if `WAYLAND_DISPLAY` is set and `wl-copy` and `wl-paste` are in `PATH`.
    /// If not, it uses X11 if `DISPLAY` is set and `xclip` is in `PATH`.
    ///
    /// - Throws: ``SystemToolError/noClipboard`` if no clipboard tool is available
    public static func current() throws -> Self {
        #if os(macOS)
        return Self(kind: .macOS)
        #else
        return try linux(environment: ProcessInfo.processInfo.environment)
        #endif
    }
    
    
    /// The clipboard of Linux for the given environment variables.
    ///
    /// - Throws: ``SystemToolError/noClipboard`` if no clipboard tool is available
    static func linux(environment: [String : String]) throws -> Self {
        let searchPath = environment["PATH"]
        
        if nil != environment["WAYLAND_DISPLAY"],
           let wlCopy = ExternalTool.locate("wl-copy", searchPath: searchPath),
           let wlPaste = ExternalTool.locate("wl-paste", searchPath: searchPath) {
            return Self(kind: .wayland(wlCopy: wlCopy, wlPaste: wlPaste))
        }
        else if nil != environment["DISPLAY"], let xclip = ExternalTool.locate("xclip", searchPath: searchPath) {
            return Self(kind: .x11(xclip: xclip))
        }
        else {
            throw SystemToolError.noClipboard
        }
    }
    
    
    public func copy(_ text: String) throws {
        switch kind {
        case .macOS(pbcopy: let pbcopy, pbpaste: _):
            try ExternalTool(pbcopy, environment: Self.macOSEnvironment).run(input: Data(text.utf8))
            
        case .wayland(wlCopy: let wlCopy, wlPaste: _):
            try ExternalTool(wlCopy, ["--type", Self.waylandTextTypes[0]]).run(input: Data(text.utf8))
            
        case .x11(xclip: let xclip):
            try ExternalTool(xclip, ["-selection", "clipboard", "-target", "UTF8_STRING", "-in"]).run(input: Data(text.utf8))
        }
    }
    
    
    public func paste() throws -> String {
        let tool: ExternalTool
        
        switch kind {
        case .macOS(pbcopy: _, pbpaste: let pbpaste):
            tool = ExternalTool(pbpaste, environment: Self.macOSEnvironment)
            
        case .wayland(wlCopy: _, wlPaste: let wlPaste):
            let offeredTypes = try Self.text(from: ExternalTool(wlPaste, ["--list-types"]))
                .split(whereSeparator: \.isNewline)
                .map(String.init)
            
            guard let type = Self.bestWaylandTextType(in: offeredTypes) else {
                throw SystemToolError.noTextOnClipboard
            }
            
            tool = ExternalTool(wlPaste, ["--no-newline", "--type", type])
            
        case .x11(xclip: let xclip):
            tool = ExternalTool(xclip, ["-selection", "clipboard", "-target", "UTF8_STRING", "-out"])
        }
        
        return try Self.text(from: tool)
    }
}



// MARK: - Tools

extension SystemClipboard {
    
    /// The tools of one kind of clipboard.
    enum Kind: Equatable, Sendable {
        
        /// `pbcopy` and `pbpaste` of macOS.
        case macOS(pbcopy: URL, pbpaste: URL)
        
        /// `wl-copy` and `wl-paste` for Wayland.
        case wayland(wlCopy: URL, wlPaste: URL)
        
        /// `xclip` for X11.
        case x11(xclip: URL)
        
        
        /// The tools of macOS, which are always at the same place.
        static let macOS = Self.macOS(pbcopy: URL(fileURLWithPath: "/usr/bin/pbcopy"),
                                      pbpaste: URL(fileURLWithPath: "/usr/bin/pbpaste"))
    }
    
    
    /// The environment for `pbcopy` and `pbpaste`.
    ///
    /// They convert text with the encoding of the locale. A terminal can have a locale that is not UTF-8, and then text such as `한국어` changes.
    static let macOSEnvironment = ["LC_ALL": "en_US.UTF-8"]
    
    
    /// The types of text on Wayland that Automail accepts, from the best to the worst.
    ///
    /// The first one is also the type that Automail offers when it copies, because applications accept it for UTF-8 text.
    /// `text/html` is not here, because the reply must be plain text.
    static let waylandTextTypes = ["text/plain;charset=utf-8", "text/plain", "UTF8_STRING", "STRING", "TEXT"]
    
    
    /// The best type of text in the types that the clipboard offers, as the clipboard writes it, or `nil` if it offers no plain text.
    ///
    /// The comparison ignores case and spaces, e.g. `text/plain; charset=UTF-8` is the same as `text/plain;charset=utf-8`.
    static func bestWaylandTextType(in offeredTypes: [String]) -> String? {
        let normalized = { (type: String) in type.lowercased().filter { false == $0.isWhitespace } }
        
        return waylandTextTypes.lazy
            .compactMap { wanted in offeredTypes.first { normalized(wanted) == normalized($0) } }
            .first
    }
    
    
    /// Runs a tool, and gives its output as text.
    ///
    /// - Throws: ``SystemToolError/notText(tool:)`` if the output is not UTF-8, and each error of the tool
    static func text(from tool: ExternalTool) throws -> String {
        guard let text = String(data: try tool.output(), encoding: .utf8) else {
            throw SystemToolError.notText(tool: tool.name)
        }
        
        return text
    }
}
