import Foundation
import NIOCore
import NIOExtras
import NIOPosix



/// An IMAP server on a UNIX domain socket, which answers each command from a script and records each command.
///
/// Tests use it to see the exact commands that Automail sends, without a network or a real account.
/// It does not support literals (`{12}`), so the tests use user names and passwords that do not need them.
final class FakeImapServer: Sendable {
    
    /// The path of the socket, for `IMAPConnection.Configuration.Endpoint.unixDomainSocket(path:)`.
    let socketPath: String
    
    /// The listening channel.
    private let channel: any Channel
    
    /// The commands that the server received, without their tags, in the order they came.
    private let receivedCommands: CommandLog
    
    
    /// Starts a server, runs `body`, and stops the server.
    ///
    /// - Parameters:
    ///   - greeting: The first line that the server sends
    ///   - script: Gives the response lines to a command without its tag. In each line, `TAG` becomes the tag of the command
    ///   - body: The test, which can read ``commands`` while the server runs
    @discardableResult
    static func withServer<Result>(greeting: String = "* OK Fake IMAP ready",
                                   script: @escaping @Sendable (String) -> [String],
                                   _ body: (FakeImapServer) async throws -> Result) async throws -> Result {
        let server = try await FakeImapServer(greeting: greeting, script: script)
        
        do {
            let result = try await body(server)
            try await server.close()
            return result
        }
        catch {
            try? await server.close()
            throw error
        }
    }
    
    
    /// Stops listening, and removes the socket file.
    private func close() async throws {
        defer {
            try? FileManager.default.removeItem(atPath: socketPath)
        }
        
        try await channel.close()
    }
    
    
    /// Starts to listen on a new socket.
    private init(greeting: String, script: @escaping @Sendable (String) -> [String]) async throws {
        let socketPath = "/tmp/automail-\(UUID().uuidString.prefix(8)).sock"
        let receivedCommands = CommandLog()
        
        self.channel = try await ServerBootstrap(group: MultiThreadedEventLoopGroup.singleton)
            .childChannelInitializer { channel in
                channel.eventLoop.makeCompletedFuture {
                    try channel.pipeline.syncOperations.addHandler(ByteToMessageHandler(LineBasedFrameDecoder()))
                    try channel.pipeline.syncOperations.addHandler(ScriptHandler(greeting: greeting,
                                                                                 script: script,
                                                                                 log: receivedCommands))
                }
            }
            .bind(unixDomainSocketPath: socketPath, cleanupExistingSocketFile: true)
            .get()
        self.socketPath = socketPath
        self.receivedCommands = receivedCommands
    }
    
    
    /// The commands that the server received, without their tags.
    var commands: [String] {
        receivedCommands.commands
    }
}



/// The commands that a ``FakeImapServer`` received.
private final class CommandLog: @unchecked Sendable {
    
    /// Protects ``unsafeCommands``.
    private let lock = NSLock()
    
    /// The commands without the lock. Use ``commands`` instead.
    private var unsafeCommands: [String] = []
    
    
    /// The commands, in the order they came.
    var commands: [String] {
        lock.withLock { unsafeCommands }
    }
    
    
    /// Records one command.
    func append(_ command: String) {
        lock.withLock { unsafeCommands.append(command) }
    }
}



/// Answers the lines of one client from the script.
private final class ScriptHandler: ChannelInboundHandler {
    
    typealias InboundIn = ByteBuffer
    typealias OutboundOut = ByteBuffer
    
    
    /// The first line to send.
    private let greeting: String
    
    /// Gives the responses to each command.
    private let script: @Sendable (String) -> [String]
    
    /// Records each command.
    private let log: CommandLog
    
    
    /// Creates a handler for one client.
    init(greeting: String, script: @escaping @Sendable (String) -> [String], log: CommandLog) {
        self.greeting = greeting
        self.script = script
        self.log = log
    }
    
    
    func channelActive(context: ChannelHandlerContext) {
        write([greeting], context: context)
    }
    
    
    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let line = String(buffer: unwrapInboundIn(data))
        let parts = line.split(separator: " ", maxSplits: 1)
        let tag = String(parts.first ?? "")
        let command = parts.count > 1 ? String(parts[1]) : ""
        log.append(command)
        
        if "LOGOUT" == command.uppercased() {
            write(["* BYE Logging out", "\(tag) OK LOGOUT completed"], context: context)
            context.close(promise: nil)
        }
        else {
            write(script(command).map { $0.replacingOccurrences(of: "TAG", with: tag) }, context: context)
        }
    }
    
    
    /// Sends lines to the client.
    private func write(_ lines: [String], context: ChannelHandlerContext) {
        let text = lines.map { $0 + "\r\n" }.joined()
        context.writeAndFlush(wrapOutboundOut(ByteBuffer(string: text)), promise: nil)
    }
}
