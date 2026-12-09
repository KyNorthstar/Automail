import AutomailCore
import Foundation
import Testing

@testable import AutomailPlatform



/// Protects how Automail runs the tools of the system: the right tool, the right arguments, UTF-8 text, and no wait for background processes.
///
/// Each test runs small shell scripts in place of the real tools. The scripts record what Automail gives them.
///
/// The tests run one at a time. If a test writes a script while a different test starts a process, the new process can have the script open for writing, and then the script cannot run ("Text file busy").
@Suite(.serialized)
struct SystemToolsTests {
    
    /// The account in the password tests.
    private let account = "ky@icloud.com at imap.mail.me.com"
    
    
    // MARK: Clipboard
    
    @Test
    func macOSClipboardUsesUtf8() throws {
        let toolbox = try FakeToolbox()
        let clipboard = SystemClipboard(kind: .macOS(pbcopy: try toolbox.copyTool("pbcopy"),
                                                     pbpaste: try toolbox.pasteTool("pbpaste", output: "한국어 ✓")))
        
        try clipboard.copy("한국어 ✓\nline two")
        
        #expect(Data("한국어 ✓\nline two".utf8) == (try toolbox.input(of: "pbcopy")))
        #expect([] == (try toolbox.arguments(of: "pbcopy")))
        #expect("en_US.UTF-8" == (try toolbox.locale(of: "pbcopy")))
        #expect("한국어 ✓" == (try clipboard.paste()))
        #expect("en_US.UTF-8" == (try toolbox.locale(of: "pbpaste")))
    }
    
    
    @Test
    func waylandClipboardOffersAndPrefersUtf8Text() throws {
        let toolbox = try FakeToolbox()
        let wlPaste = try toolbox.tool("wl-paste", """
            if [ "$1" = "--list-types" ]; then
                printf 'text/html\\ntext/plain;charset=UTF-8\\nUTF8_STRING\\n'
            else
                printf '%s\\n' "$@" > "$dir/wl-paste.arguments"
                printf 'automail/1 reply'
            fi
            """)
        let clipboard = SystemClipboard(kind: .wayland(wlCopy: try toolbox.copyTool("wl-copy"), wlPaste: wlPaste))
        
        try clipboard.copy("batch")
        
        #expect(["--type", "text/plain;charset=utf-8"] == (try toolbox.arguments(of: "wl-copy")))
        #expect(Data("batch".utf8) == (try toolbox.input(of: "wl-copy")))
        #expect("automail/1 reply" == (try clipboard.paste()))
        #expect(["--no-newline", "--type", "text/plain;charset=UTF-8"] == (try toolbox.arguments(of: "wl-paste")))
    }
    
    
    @Test
    func waylandClipboardWithoutPlainTextIsAnError() throws {
        let toolbox = try FakeToolbox()
        let wlPaste = try toolbox.tool("wl-paste", #"printf 'text/html\nimage/png\n'"#)
        let clipboard = SystemClipboard(kind: .wayland(wlCopy: try toolbox.copyTool("wl-copy"), wlPaste: wlPaste))
        
        #expect(throws: SystemToolError.noTextOnClipboard) {
            try clipboard.paste()
        }
    }
    
    
    @Test(arguments: [
        (["text/plain;charset=utf-8", "text/plain"], "text/plain;charset=utf-8"),
        (["TEXT", "text/plain"], "text/plain"),
        (["text/plain; charset=UTF-8"], "text/plain; charset=UTF-8"),
        (["STRING", "UTF8_STRING"], "UTF8_STRING"),
        (["text/html", "text/x-moz-url"], nil),
    ] as [([String], String?)])
    func waylandTextTypeChoice(offered: [String], expected: String?) {
        #expect(expected == SystemClipboard.bestWaylandTextType(in: offered))
    }
    
    
    @Test
    func x11ClipboardUsesXclip() throws {
        let toolbox = try FakeToolbox()
        let xclip = try toolbox.tool("xclip", """
            printf '%s\\n' "$@" > "$dir/xclip.arguments"
            if [ "$5" = "-in" ]; then cat > "$dir/xclip.input"; else printf 'reply'; fi
            """)
        let clipboard = SystemClipboard(kind: .x11(xclip: xclip))
        
        try clipboard.copy("batch")
        
        #expect(["-selection", "clipboard", "-target", "UTF8_STRING", "-in"] == (try toolbox.arguments(of: "xclip")))
        #expect(Data("batch".utf8) == (try toolbox.input(of: "xclip")))
        #expect("reply" == (try clipboard.paste()))
        #expect(["-selection", "clipboard", "-target", "UTF8_STRING", "-out"] == (try toolbox.arguments(of: "xclip")))
    }
    
    
    @Test
    func copyDoesNotWaitForABackgroundProcess() throws {
        let toolbox = try FakeToolbox()
        let wlCopy = try toolbox.tool("wl-copy", """
            cat > "$dir/wl-copy.input"
            sleep 20 2> /dev/null &
            """)
        let clipboard = SystemClipboard(kind: .wayland(wlCopy: wlCopy, wlPaste: wlCopy))
        
        let duration = try ContinuousClock().measure {
            try clipboard.copy("batch")
        }
        
        #expect(duration < .seconds(10))
        #expect(Data("batch".utf8) == (try toolbox.input(of: "wl-copy")))
    }
    
    
    @Test(.timeLimit(.minutes(1)))
    func toolThatEndsBeforeItReadsIsAnError() throws {
        signal(SIGPIPE, SIG_IGN)
        let toolbox = try FakeToolbox()
        let clipboard = SystemClipboard(kind: .x11(xclip: try toolbox.tool("xclip", "exit 0")))
        
        #expect(throws: SystemToolError.inputRefused(tool: "xclip")) {
            try clipboard.copy(String(repeating: "x", count: 4_194_304))
        }
    }
    
    
    @Test
    func failedToolIsAnError() throws {
        let toolbox = try FakeToolbox()
        let clipboard = SystemClipboard(kind: .x11(xclip: try toolbox.tool("xclip", "cat > /dev/null; exit 3")))
        
        #expect(throws: SystemToolError.failed(tool: "xclip", status: 3)) {
            try clipboard.copy("batch")
        }
    }
    
    
    @Test
    func outputThatIsNotUtf8IsAnError() throws {
        let toolbox = try FakeToolbox()
        let clipboard = SystemClipboard(kind: .x11(xclip: try toolbox.tool("xclip", #"printf '\377\376'"#)))
        
        #expect(throws: SystemToolError.notText(tool: "xclip")) {
            try clipboard.paste()
        }
    }
    
    
    @Test
    func linuxPrefersWaylandThenX11() throws {
        let toolbox = try FakeToolbox()
        let wayland = try FakeToolbox()
        _ = try wayland.copyTool("wl-copy")
        _ = try wayland.copyTool("wl-paste")
        let x11 = try FakeToolbox()
        let xclip = try x11.copyTool("xclip")
        try Data().write(to: toolbox.directory.appendingPathComponent("wl-copy"))
        
        let bothPaths = "\(wayland.directory.path):\(x11.directory.path)"
        let both = try SystemClipboard.linux(environment: ["WAYLAND_DISPLAY": "wayland-0", "DISPLAY": ":0", "PATH": bothPaths])
        let x11Only = try SystemClipboard.linux(environment: ["DISPLAY": ":0", "PATH": bothPaths])
        let notExecutable = try SystemClipboard.linux(environment: ["WAYLAND_DISPLAY": "wayland-0",
                                                                    "DISPLAY": ":0",
                                                                    "PATH": "\(toolbox.directory.path):\(x11.directory.path)"])
        
        #expect(.wayland(wlCopy: wayland.directory.appendingPathComponent("wl-copy"),
                         wlPaste: wayland.directory.appendingPathComponent("wl-paste")) == both.kind)
        #expect(.x11(xclip: xclip) == x11Only.kind)
        #expect(.x11(xclip: xclip) == notExecutable.kind)
    }
    
    
    @Test(arguments: [
        [:],
        ["WAYLAND_DISPLAY": "wayland-0", "DISPLAY": ":0", "PATH": "/nonexistent"],
        ["WAYLAND_DISPLAY": "wayland-0", "DISPLAY": ":0", "PATH": ".:relative/bin:"],
    ])
    func linuxWithoutClipboardToolsIsAnError(environment: [String : String]) {
        #expect(throws: SystemToolError.noClipboard) {
            try SystemClipboard.linux(environment: environment)
        }
    }
    
    
    // MARK: Passwords
    
    @Test
    func keychainGivesThePasswordWithoutTheLineBreak() throws {
        let toolbox = try FakeToolbox()
        let store = PasswordStore(kind: .keychain(security: try toolbox.pasteTool("security", output: "app specific\\n")))
        
        #expect("app specific" == (try store.password(for: account)))
        #expect(["find-generic-password", "-s", "automail", "-a", account, "-w"] == (try toolbox.arguments(of: "security")))
    }
    
    
    @Test
    func secretServiceGivesThePassword() throws {
        let toolbox = try FakeToolbox()
        let store = PasswordStore(kind: .secretService(secretTool: try toolbox.pasteTool("secret-tool", output: "app-specific")))
        
        #expect("app-specific" == (try store.password(for: account)))
        #expect(["lookup", "service", "automail", "account", account] == (try toolbox.arguments(of: "secret-tool")))
    }
    
    
    @Test(arguments: ["exit 1", "exit 44", "printf ''", #"printf '\n'"#])
    func missingPasswordIsAnError(script: String) throws {
        let toolbox = try FakeToolbox()
        let store = PasswordStore(kind: .secretService(secretTool: try toolbox.tool("secret-tool", script)))
        
        #expect(throws: SystemToolError.missingPassword(account: account)) {
            try store.password(for: account)
        }
    }
    
    
    @Test
    func savingRunsTheToolWithTheRightArguments() throws {
        let toolbox = try FakeToolbox()
        let keychain = PasswordStore(kind: .keychain(security: try toolbox.tool("security")))
        let secretService = PasswordStore(kind: .secretService(secretTool: try toolbox.tool("secret-tool")))
        
        try keychain.savePassword(for: account)
        try secretService.savePassword(for: account)
        
        #expect(["add-generic-password", "-U", "-s", "automail", "-a", account, "-w"] == (try toolbox.arguments(of: "security")))
        #expect(["store", "--label=Automail password for \(account)", "service", "automail", "account", account]
                == (try toolbox.arguments(of: "secret-tool")))
    }
}



/// A temporary directory with shell scripts in place of the tools of the system.
///
/// Each script records its arguments, its standard input, and its `LC_ALL` in files next to it. The directory name has spaces, so the tests also show that paths with spaces work.
private final class FakeToolbox {
    
    /// The directory of the scripts and the records.
    let directory: URL
    
    
    /// Creates an empty directory.
    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("automail tools \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
    
    
    deinit {
        try? FileManager.default.removeItem(at: directory)
    }
    
    
    /// Creates a script that records its arguments and its `LC_ALL`, then runs `body`. In `body`, `$dir` is the directory.
    func tool(_ name: String, _ body: String = "") throws -> URL {
        let url = directory.appendingPathComponent(name)
        let script = """
            #!/bin/sh
            dir='\(directory.path)'
            printf '%s\\n' "$@" > "$dir/\(name).arguments"
            printf '%s' "$LC_ALL" > "$dir/\(name).locale"
            \(body)
            
            """
        try Data(script.utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }
    
    
    /// Creates a script that records its standard input.
    func copyTool(_ name: String) throws -> URL {
        try tool(name, #"cat > "$dir/\#(name).input""#)
    }
    
    
    /// Creates a script that writes the given text, without a line break after it. `printf` reads escapes in the text, e.g. `\\n`.
    func pasteTool(_ name: String, output: String) throws -> URL {
        try tool(name, "printf '\(output)'")
    }
    
    
    /// The arguments of the last run of a script.
    func arguments(of name: String) throws -> [String] {
        let text = try String(contentsOf: directory.appendingPathComponent("\(name).arguments"), encoding: .utf8)
        return "\n" == text ? [] : text.split(separator: "\n", omittingEmptySubsequences: false).dropLast().map(String.init)
    }
    
    
    /// The standard input of the last run of a script.
    func input(of name: String) throws -> Data {
        try Data(contentsOf: directory.appendingPathComponent("\(name).input"))
    }
    
    
    /// The `LC_ALL` of the last run of a script.
    func locale(of name: String) throws -> String {
        try String(contentsOf: directory.appendingPathComponent("\(name).locale"), encoding: .utf8)
    }
}
