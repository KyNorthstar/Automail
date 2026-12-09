//
//  External Tool.swift
//  Automail
//
//  Created by Ky directing Claude Opus 5.5 on 2026-12-08.
//

import Foundation

#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif



/// A command-line tool of the system that Automail runs, e.g. `pbcopy` or `secret-tool`.
///
/// Automail uses the tools of the system for the clipboard and the password store.
/// Thus, it needs no compiled library for them, and the same code works on macOS and Linux.
/// The arguments go to the tool as a list, without a shell, so no text in them can become a command.
///
/// The program must ignore `SIGPIPE` (`main.swift` does this). Then a tool that ends before it reads all of its input causes an error, and does not stop Automail.
/// The tool itself gets the default action for `SIGPIPE`.
struct ExternalTool: Sendable {
    
    /// The executable file.
    let executable: URL
    
    /// The arguments for the tool.
    let arguments: [String]
    
    /// Variables to set in the environment of the tool. The tool also gets the environment of Automail.
    let environment: [String : String]
    
    
    /// Describes how to run a tool.
    init(_ executable: URL, _ arguments: [String] = [], environment: [String : String] = [:]) {
        self.executable = executable
        self.arguments = arguments
        self.environment = environment
    }
    
    
    /// The name of the tool in messages to the user, e.g. `"wl-copy"`.
    var name: String {
        executable.lastPathComponent
    }
    
    
    /// The executable file with the given name in the directories of a `PATH` value, or `nil` if no directory has it.
    ///
    /// Only absolute directories count. An empty or relative entry (e.g. `.`) can point into the current directory, which can contain files from anyone.
    static func locate(_ name: String, searchPath: String?) -> URL? {
        (searchPath ?? "")
            .split(separator: ":")
            .lazy
            .filter { $0.hasPrefix("/") }
            .map { URL(fileURLWithPath: String($0)).appendingPathComponent(name) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }
    
    
    /// Runs the tool, writes `input` to its standard input, and waits for the tool to end.
    ///
    /// The standard output of the tool goes to the null device.
    /// A tool that copies to the clipboard (e.g. `wl-copy` or `xclip`) can leave a process in the background that keeps the output open.
    /// Automail waits only for the tool, and not for that process.
    ///
    /// - Throws: ``SystemToolError`` if the tool cannot start, does not read all of the input, or ends with an error
    func run(input: Data) throws {
        let inputPipe = try Self.makePipe(for: name)
        let processId: pid_t
        
        do {
            processId = try spawn(standardInput: .descriptor(inputPipe.readEnd), standardOutput: .nullDevice)
        }
        catch {
            close(inputPipe.readEnd)
            close(inputPipe.writeEnd)
            throw error
        }
        
        close(inputPipe.readEnd)
        let isInputComplete = Self.writeAll(input, to: inputPipe.writeEnd)
        close(inputPipe.writeEnd)
        let termination = Self.waitForTermination(of: processId)
        
        guard isInputComplete else {
            throw SystemToolError.inputRefused(tool: name)
        }
        
        try check(termination)
    }
    
    
    /// Runs the tool, and gives its standard output after the tool ends.
    ///
    /// The standard input of the tool is the null device, so the tool cannot wait for the user.
    ///
    /// - Throws: ``SystemToolError`` if the tool cannot start or ends with an error
    func output() throws -> Data {
        let outputPipe = try Self.makePipe(for: name)
        let processId: pid_t
        
        do {
            processId = try spawn(standardInput: .nullDevice, standardOutput: .descriptor(outputPipe.writeEnd))
        }
        catch {
            close(outputPipe.readEnd)
            close(outputPipe.writeEnd)
            throw error
        }
        
        close(outputPipe.writeEnd)
        let output = Self.readAll(from: outputPipe.readEnd)
        close(outputPipe.readEnd)
        try check(Self.waitForTermination(of: processId))
        
        guard let output else {
            throw SystemToolError.unreadableOutput(tool: name)
        }
        
        return output
    }
    
    
    /// Runs the tool on the terminal of Automail, so that the tool can ask the user a question, e.g. for a password.
    ///
    /// - Throws: ``SystemToolError`` if the tool cannot start or ends with an error
    func runOnTerminal() throws {
        let processId = try spawn(standardInput: .inherited, standardOutput: .inherited)
        try check(Self.waitForTermination(of: processId))
    }
}



// MARK: - Processes

// Automail starts tools with `posix_spawn` and waits for them with `waitpid`. It does not use `Foundation.Process`.
// On Linux, `Process` gives a socket to the tool, and sees the end of the tool when no process has that socket open.
// A process that the tool leaves in the background also has the socket, so `Process.waitUntilExit()` waits for that process too
// (https://github.com/swiftlang/swift-corelibs-foundation/issues/4795).
// `wl-copy` leaves such a process until the user copies something new, so `Process` stopped Automail after it copied the batch.
// `waitpid` waits only for the tool.

private extension ExternalTool {
    
    /// What a standard stream of a tool connects to.
    enum ChildStream {
        
        /// The same stream as Automail.
        case inherited
        
        /// `/dev/null`.
        case nullDevice
        
        /// A file descriptor of Automail, e.g. one end of a pipe.
        case descriptor(Int32)
    }
    
    
    /// How a tool ended.
    enum Termination: Equatable {
        
        /// The tool ended normally, with this status.
        case exited(status: Int32)
        
        /// A signal stopped the tool.
        case signaled(signal: Int32)
        
        /// `waitpid` failed, so Automail does not know.
        case unknown
    }
    
    
    /// Starts the tool, and gives its process identifier.
    ///
    /// The standard error of the tool is always the standard error of Automail, so the user sees the messages of the tool.
    ///
    /// - Throws: ``SystemToolError/cannotStart(tool:reason:)``
    func spawn(standardInput: ChildStream, standardOutput: ChildStream) throws -> pid_t {
        #if canImport(Darwin)
        var actions: posix_spawn_file_actions_t?
        var attributes: posix_spawnattr_t?
        #else
        var actions = posix_spawn_file_actions_t()
        var attributes = posix_spawnattr_t()
        #endif
        
        try requireSuccess(posix_spawn_file_actions_init(&actions))
        defer {
            posix_spawn_file_actions_destroy(&actions)
        }
        
        try requireSuccess(posix_spawnattr_init(&attributes))
        defer {
            posix_spawnattr_destroy(&attributes)
        }
        
        for (stream, target, mode) in [(standardInput, STDIN_FILENO, O_RDONLY), (standardOutput, STDOUT_FILENO, O_WRONLY)] {
            switch stream {
            case .inherited:
                break
                
            case .nullDevice:
                try requireSuccess(posix_spawn_file_actions_addopen(&actions, target, "/dev/null", mode, 0))
                
            case .descriptor(let descriptor):
                try requireSuccess(posix_spawn_file_actions_adddup2(&actions, descriptor, target))
            }
        }
        
        var defaultSignals = sigset_t()
        sigemptyset(&defaultSignals)
        sigaddset(&defaultSignals, SIGPIPE)
        try requireSuccess(posix_spawnattr_setsigdefault(&attributes, &defaultSignals))
        try requireSuccess(posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSIGDEF)))
        
        let environmentEntries = ProcessInfo.processInfo.environment
            .merging(environment) { _, toolValue in toolValue }
            .map { "\($0.key)=\($0.value)" }
        let argumentPointers = ([executable.path] + arguments).map { strdup($0) } + [nil]
        let environmentPointers = environmentEntries.map { strdup($0) } + [nil]
        defer {
            argumentPointers.forEach { free($0) }
            environmentPointers.forEach { free($0) }
        }
        
        var processId = pid_t()
        try requireSuccess(posix_spawn(&processId, executable.path, &actions, &attributes, argumentPointers, environmentPointers))
        return processId
    }
    
    
    /// Throws ``SystemToolError/cannotStart(tool:reason:)`` if a `posix_spawn` function gave an error number.
    func requireSuccess(_ result: Int32) throws {
        guard 0 == result else {
            throw SystemToolError.cannotStart(tool: name, reason: String(cString: strerror(result)))
        }
    }
    
    
    /// Throws ``SystemToolError/failed(tool:status:)`` if the tool did not end normally with the status `0`.
    ///
    /// A tool that a signal stopped gets the status `128` + the signal number, as in a shell.
    func check(_ termination: Termination) throws {
        switch termination {
        case .exited(status: 0):
            return
            
        case .exited(status: let status):
            throw SystemToolError.failed(tool: name, status: status)
            
        case .signaled(signal: let signal):
            throw SystemToolError.failed(tool: name, status: 128 + signal)
            
        case .unknown:
            throw SystemToolError.failed(tool: name, status: -1)
        }
    }
    
    
    /// Creates a pipe whose two ends close when a tool starts. Thus, a tool has only the end that it gets as a standard stream.
    ///
    /// A tool that also had the write end of its own input would never see the end of its input.
    ///
    /// - Parameter toolName: The tool, for the error message
    /// - Throws: ``SystemToolError/cannotStart(tool:reason:)``
    static func makePipe(for toolName: String) throws -> (readEnd: Int32, writeEnd: Int32) {
        var descriptors: [Int32] = [-1, -1]
        
        guard 0 == pipe(&descriptors) else {
            throw SystemToolError.cannotStart(tool: toolName, reason: String(cString: strerror(errno)))
        }
        
        guard
            -1 != fcntl(descriptors[0], F_SETFD, FD_CLOEXEC),
            -1 != fcntl(descriptors[1], F_SETFD, FD_CLOEXEC)
            else {
                let reason = String(cString: strerror(errno))
                close(descriptors[0])
                close(descriptors[1])
                throw SystemToolError.cannotStart(tool: toolName, reason: reason)
        }
        
        return (readEnd: descriptors[0], writeEnd: descriptors[1])
    }
    
    
    /// Writes all of the data to a file descriptor, and gives `false` if the other end closed first, or if writing failed.
    static func writeAll(_ data: Data, to descriptor: Int32) -> Bool {
        data.withUnsafeBytes { bytes in
            var offset = 0
            
            while offset < bytes.count {
                let count = write(descriptor, bytes.baseAddress?.advanced(by: offset), bytes.count - offset)
                
                if 0 < count {
                    offset += count
                }
                else if -1 == count, EINTR == errno {
                    continue
                }
                else {
                    return false
                }
            }
            
            return true
        }
    }
    
    
    /// Reads from a file descriptor until its end, or gives `nil` if reading failed.
    static func readAll(from descriptor: Int32) -> Data? {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 65_536)
        
        while true {
            let count = buffer.withUnsafeMutableBytes { read(descriptor, $0.baseAddress, $0.count) }
            
            if 0 < count {
                data.append(contentsOf: buffer[..<count])
            }
            else if 0 == count {
                return data
            }
            else if EINTR != errno {
                return nil
            }
        }
    }
    
    
    /// Waits for a tool to end, and gives how it ended.
    ///
    /// On Linux and on macOS, the status from `waitpid` has the signal in its low 7 bits, and the exit status in the next 8 bits.
    static func waitForTermination(of processId: pid_t) -> Termination {
        var status: Int32 = 0
        
        while true {
            if processId == waitpid(processId, &status, 0) {
                let signal = status & 0x7F
                return 0 == signal ? .exited(status: (status >> 8) & 0xFF) : .signaled(signal: signal)
            }
            else if EINTR != errno {
                return .unknown
            }
        }
    }
}



/// A problem with a tool of the system: the clipboard or the password store.
public enum SystemToolError: Error, Equatable, Sendable, CustomStringConvertible {
    
    /// No clipboard tool is available.
    case noClipboard
    
    /// No password store tool is available.
    case noPasswordStore
    
    /// The clipboard contains no text.
    case noTextOnClipboard
    
    /// The password store has no password for the account, or the store did not give it.
    case missingPassword(account: String)
    
    /// The tool could not start.
    case cannotStart(tool: String, reason: String)
    
    /// The tool ended before it read all of its input.
    case inputRefused(tool: String)
    
    /// Automail could not read the output of the tool.
    case unreadableOutput(tool: String)
    
    /// The tool ended with an error.
    case failed(tool: String, status: Int32)
    
    /// The tool gave bytes that are not UTF-8 text.
    case notText(tool: String)
    
    
    public var description: String {
        switch self {
        case .noClipboard:
            """
            Automail cannot find a clipboard tool. On Linux with Wayland, install the package wl-clipboard. \
            On Linux with X11, install the package xclip.
            """
            
        case .noPasswordStore:
            "Automail cannot find secret-tool. On Linux, install the package that contains it, e.g. libsecret on Arch Linux."
            
        case .noTextOnClipboard:
            "The clipboard contains no text. Copy the reply of Claude, then try again."
            
        case .missingPassword(account: let account):
            "Automail could not get the password for \(account). If you did not save it yet, run `automail password`."
            
        case .cannotStart(tool: let tool, reason: let reason):
            "Automail could not start \(tool): \(reason)"
            
        case .inputRefused(tool: let tool):
            "\(tool) ended before it read all of the text from Automail."
            
        case .unreadableOutput(tool: let tool):
            "Automail could not read the output of \(tool)."
            
        case .failed(tool: let tool, status: let status):
            "\(tool) ended with an error (status \(status))."
            
        case .notText(tool: let tool):
            "\(tool) gave data that is not UTF-8 text."
        }
    }
}
