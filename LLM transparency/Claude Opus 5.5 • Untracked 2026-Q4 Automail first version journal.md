# Untracked 2026-Q4: the first complete version of Automail

**Model:** Claude Opus 5.5
**Initial Director:** Ky
**Branch base:** `production`. `CONTRIBUTING.md` names a `nightly` branch, but that branch does not exist.

Ky asked for a complete first version of Automail, and said that Ky would not review the code. Thus, this journal gives more detail than usual.

The design of the airgap format and the configuration file comes from a planning conversation with Ky on 2026-12-08. A part that is not from that plan has the label **Added**, with the reason for it.

There is no issue for this work. A maintainer must create one, and then rename this file.



## 2026-12-08 — Core logic in `AutomailCore`

**Model:** Claude Opus 5.5
**Director:** Ky

**Confidence:** I built the package and ran all tests with Swift 6.4.3 on Ubuntu 24.04 (x86_64). 75 tests in 11 suites pass. I did not build on macOS. Each external fact below has its source.


### `String.init?(headerField:)`, in `Header Field Decoding.swift`

- **Purpose:** the server gives subjects and display names as raw bytes. Many contain encoded words (RFC 2047), e.g. `=?UTF-8?B?7JWI64WV?=`.
- **Design:** the initializer decodes each encoded word, and reads all other bytes as strict UTF-8. It ignores white space between two adjacent encoded words, as RFC 2047 section 6.2 says. If a part cannot be decoded, the result is `nil`. The caller then hides the text.
- **Design:** Automail decodes 4 character sets itself: UTF-8 (which also reads US-ASCII), ISO-8859-1, ISO-8859-15, and Windows-1252. The Windows-1252 bytes without a character stay control characters, as in the WHATWG Encoding Standard.
- **Evidence:** `Header Field Decoding Tests.swift`.
- **Rejected alternatives:**
    - `String(bytes:encoding:)` of Foundation, for more character sets. On Linux with Swift 6.4.3, it gave `nil` for the EUC-JP bytes `A4 A2` (`あ`), and `±` for the Mac Roman byte `0x8E`, which is `é`. Its results are different on macOS and Linux, and the tests run on Linux.
    - Show an encoded word that cannot be decoded in its raw form. Base64 can carry a code past `SecretFilter`, and Claude can decode Base64.
- **Limits:** a subject in a different character set, e.g. EUC-KR or ISO-2022-JP, is hidden with the reason `undecodable`. A display name in such a character set does not appear, but its address does.


### `SecretFilter` and `HiddenReason`

- **Purpose:** Ky does not trust Anthropic with login codes and reset tokens. Some senders put a code in the subject.
- **Design:** the filter looks for 4 signs, in this order:
    1. `://` or `www.`: a link can contain a token. Reason: `link`.
    2. A token of 16 or more characters with letters and digits. Reason: `secret-token`.
    3. A word that usually comes near a code (e.g. `code`, `verify`, `sign in`, `인증`, `código`), together with 4 or more digits or a token with the shape of a code. Reason: `login-code`.
    4. Text that is only a code, e.g. `482 913` or `X7K9P2`. Reason: `login-code`.

    It counts digits of all scripts (`Character.isWholeNumber`), e.g. full-width digits.
- **Evidence:** `Secret Filter Tests.swift` has the codes that it must hide, and ordinary subjects that it must show.
- **Limits:** this is a heuristic. It hides some subjects without a secret: promo codes (`Use code FALL25`), tracking numbers, IP addresses after `login`, and a subject that is only `2026`. It can miss a code without digits and without a keyword. Claude then decides from the sender, which is usually enough.


### `HeaderPresenter` and `BatchEntry`

- **Purpose:** one type prepares all header text that leaves the computer. Thus, all fields obey the same rules.
- **Design:** for each subject and display name: decode, sanitize up to 10,000 characters, examine with `SecretFilter`, then cut to `max_length`. Addresses are sanitized and cut, but not filtered, because an address is not where a login code goes.
- **Design (changed from the plan):** the plan said "cap length, then secret filter". The filter examines the text before the cut instead. If the cut came first, a code that crosses the cut would show in part, and a keyword after the cut would not be found. `secretAfterTheCutIsStillFound` is the test. The limit of 10,000 characters only keeps the work small for a hostile subject. It is much larger than the largest `max_length` (1000).
- **Added:** an entry shows at most 10 recipients (`HeaderPresenter.maximumRecipientCount`), and `"to-count"` gives the total. Spam can name hundreds of recipients, which would fill the clipboard and Claude's context.
- **Evidence:** `Header Presenter Tests.swift`.


### `Batch`: the text for Claude

- **Purpose:** the format that the plan defined: a JSON header line, and one JSON line for each message.
- **Added:** a first line of instructions. It gives Claude the reply format and the accepted actions, and it tells Claude to treat header text as data. Without it, a new chat with Claude has no way to know the reply format. A sender can write a subject that looks like an instruction.
- **Design:** Automail writes the JSON itself (`JsonField`, `JsonValue`). The order of the keys is part of the format, and `JSONEncoder` does not keep an order on all platforms. Each JSON string escapes quotes, backslashes, and all control characters, so each object stays on one line even without the sanitizer.
- **Design:** `TimeParts` makes the time text with the Gregorian calendar. A `DateFormatter` can use the calendar and the 12-hour clock of the user.
- **Evidence:** `Batch Tests.swift` compares exact lines, and parses each line with `JSONSerialization`.


### `TriageReply`: Claude's reply

- **Purpose:** the reply rules from the plan. A reply with a wrong format, a wrong batch, or no `end` line is refused. A message without one clear decision stays in the inbox. Text outside the reply does not matter.
- **Design:** only the first line that starts with `automail/` counts. A clear line has exactly 2 words: a message number of the batch, written without a sign or extra zeros, and an accepted action. A number named two times has no decision, even if both lines agree.
- **Added:** backticks at the ends of a line do not matter, because Claude can format a reply as Markdown code.
- **Problem it prevents:** `1...batch.entries.count` traps for an empty batch. The parser uses a set of the numbers instead. `emptyBatchAcceptsNoDecision` is the test.
- **Evidence:** `Triage Reply Tests.swift`.


### `TriagePlan` and `PlannedMove`

- **Purpose:** combine a batch and a reply into the moves, and show a preview for the user to approve.
- **Design:** the preview shows `alert` messages first, as the plan said. Each message that moves has its own lines. Kept messages only have a count, because nothing happens to them. Notes explain each unclear line, each repeated number, and each message without a decision.
- **Design:** `keptIds` contains only explicit `keep` and `alert` decisions. A message without a clear decision goes into a later batch again.
- **Evidence:** `Triage Plan Tests.swift` compares exact preview text.


### `Configuration` and `TomlKeyLocator`

- **Purpose:** the configuration from the plan: TOML, a missing setting has its default value, an unknown setting or a value that is not valid stops Automail with its line, and `accept` can only remove actions.
- **Design:** `TOMLDecoder` of swift-toml gives a `TOMLValue` tree. `SettingsReader` reads each known setting, records each problem, and then reports each key that it did not read. Automail reports all problems at one time, in the order of their lines.
- **Design:** swift-toml gives a line only for syntax errors. `TomlKeyLocator` finds the line of other keys. It reads table headers and keys, and skips values, including multi-line strings and arrays. For a key in an inline table, it gives the line of the table.
- **Added:** `[mailboxes]`, with the names that iCloud Mail uses. iCloud does not advertise `SPECIAL-USE` (RFC 6154), so Automail cannot ask the server which mailbox is the archive. Evidence: the capability lines from imap.mail.me.com in [MailKit issue #970](https://github.com/jstedfast/MailKit/issues/970) and [Mozilla bug 1388461](https://bugzilla.mozilla.org/show_bug.cgi?id=1388461), and the iCloud column in the [SwiftMail README](https://github.com/Cocoanetics/SwiftMail). The first two are from 2017 to 2019. I could not connect to iCloud to confirm the current list.
- **Added:** `accept` must contain `keep`, because Automail keeps each message without a clear decision.
- **Design:** the user name and host must not start with `-`. Automail gives the user name to the password tool of the system as an argument, and a tool can read such an argument as an option.
- **Limits:** the ranges of `batch.size` (1 to 500) and `text.max_length` (10 to 1000) are my judgment, not a server limit.
- **Evidence:** `Configuration Tests.swift`, `TOML Key Locator Tests.swift`, and `defaultFileGivesTheDefaultsAfterTheUserGivesAUsername`, which makes sure that `defaultFileText` and `Configuration.default` agree.


### `KeptMessages` and `KeptMessagesFile`

- **Added. Problem:** without this record, each batch takes the newest messages in the inbox. The messages that Claude kept stay there. For example, with batches of 50, if Claude keeps 10 messages in each run, the fifth run has only kept messages, and Automail cannot reach older mail.
- **Design:** the record holds the kept messages for one account and one inbox version (IMAP `UIDVALIDITY`). Each run removes messages that left the inbox. Only explicit `keep` and `alert` decisions go in. Automail saves the record after it applies a plan, or when the plan moves nothing. It does not save the record when the user stops.
- **Design:** the file is JSON with sorted numbers, so the same record always makes the same file. It contains the account name and message numbers, but no text from messages. Automail ignores a damaged file with a message, because a lost record only makes Claude see some messages again.
- **Evidence:** `Kept Messages Tests.swift`, and `damagedRecordIsIgnored` in `Triage Session Tests.swift`.


### `MailProvider`, `InboxRead`, `MoveReport`, and `MailError`

- **Purpose:** a boundary between the steps of a run and the server, so that tests can run the steps without a server.
- **Design:** one session reads the batch, and a different session moves messages. The user can talk with Claude for a long time between the two, and a server can close an idle connection after 30 minutes ([RFC 3501, section 5.4](https://datatracker.ietf.org/doc/html/rfc3501#section-5.4)).
- **Design:** `move(_:inboxVersion:)` must examine all mailboxes and the inbox version before it moves a message. If a later move fails, the report gives the failure, and the other moves continue.


### `TriageSession`, `Clipboard`, and `Console`

- **Purpose:** the steps of one run, from the plan: read, copy to the clipboard, wait for the user, read the reply from the clipboard, preview, and move after approval.
- **Design:** only `y` or `yes` (in any case) approves. Return alone, other text, or the end of the input stops without a change. If the clipboard has no valid reply, Automail says why and waits again, because the user can press Return before they copy the reply.
- **Evidence:** `Triage Session Tests.swift` uses test doubles for the server, the clipboard, the terminal, and the record.


### `Package.swift` and `Package.resolved`

- **Design:** the package depends on [swift-toml](https://github.com/mattt/swift-toml) 2.3.1 by Mattt, which Ky chose in the plan. Its CI tests Linux.
- **Design:** `Package.resolved` is in the repository. Thus, each build uses the same versions of the dependencies.



## 2026-12-08 — IMAP in `AutomailImap`

**Model:** Claude Opus 5.5
**Director:** Ky

**Confidence:** I built the package and ran all tests with Swift 6.4.3 on Ubuntu 24.04 (x86_64). The 15 IMAP tests run against a fake server on a UNIX domain socket. I could not connect to a real IMAP server from my environment, so no test used iCloud Mail.


### The library: `IMAPCommands` of swift-nio-imap 0.5.0

- **Purpose:** an IMAP client on macOS and Linux, with TLS.
- **Design:** [swift-nio-imap](https://github.com/apple/swift-nio-imap) is Apple's IMAP package. Its `IMAPCommands` module gives an `async` connection (`IMAPConnection`), which does TLS with SwiftNIO SSL and verifies the certificate of the server. Automail depends on `.upToNextMinor(from: "0.5.0")`, because a 0.x version can change its API in a minor version.
- **Design:** the platform minimum is now macOS 15, because swift-nio-imap needs it. `CONTRIBUTING.md` asks for macOS 27, so this changes nothing for the maintainer.
- **Rejected alternatives:**
    - Foundation or Network.framework: Foundation has no TLS socket on Linux, and Network.framework is only on Apple platforms.
    - [SwiftMail](https://github.com/Cocoanetics/SwiftMail): it is also on swift-nio-imap, but it can also send mail, set flags, and expunge a whole mailbox. A smaller set of commands is easier to make safe.
- **Limits:** swift-nio-imap brings many packages (e.g. swift-nio-ssl, swift-nio-extras, swift-crypto). Its README says that it is not ready for production systems yet.


### `SafeCommand`

- **Purpose:** the promises from the plan: Automail never deletes a message permanently, never sends mail, never reads a body, and never marks a message as read.
- **Design:** `ImapSession` can send only the cases of `SafeCommand`, so these promises are visible in one list. Reading uses `EXAMINE`, which opens the inbox as read-only, and `UID FETCH` asks only for `UID INTERNALDATE ENVELOPE`. None of these sets `\Seen` (RFC 3501, section 6.4.5).
- **Design:** there is no case for `EXPUNGE` without `UID`. That command removes every message with `\Deleted` in the mailbox, also messages that a different program marked.
- **Evidence:** each test in `Imap Mail Provider Tests.swift` compares the exact command lines that the server received, e.g. `UID FETCH 5,9 (UID INTERNALDATE ENVELOPE)`.


### `MoveMethod`

- **Purpose:** move messages without a risk to other messages.
- **Design:** `UID MOVE` (RFC 6851) if the server has `MOVE`. Otherwise, `UID COPY`, then `UID STORE +FLAGS.SILENT (\Deleted)`, then `UID EXPUNGE` of the same messages (RFC 4315), if the server has `UIDPLUS`. Otherwise, Automail refuses before it changes anything.
- **Evidence for iCloud:** iCloud Mail has `UIDPLUS` but not `MOVE`, in the capability lines of [MailKit issue #970](https://github.com/jstedfast/MailKit/issues/970) and [Mozilla bug 1388461](https://bugzilla.mozilla.org/show_bug.cgi?id=1388461), and in the [SwiftMail README](https://github.com/Cocoanetics/SwiftMail). Thus, iCloud uses `copyThenExpunge`. `moveWithUidplusExpungesOnlyTheCopiedMessages` is the test.
- **Design:** `STORE` and `EXPUNGE` come only after `COPY` succeeded. If one of them fails, the error says that the messages are in both mailboxes. No message is lost in each case: an interruption at any point leaves the message in the inbox, in the destination, or in both. `failedRemovalAfterCopySaysWhereTheMessagesAre` is the test.
- **Rejected alternatives:** the copy method of the swift-nio-imap example tool, which ends with `EXPUNGE` of the whole mailbox.


### `ImapMailProvider.move(_:inboxVersion:)`

- **Design:** before the first change, it checks the move method, finds each destination mailbox with `LIST`, and compares the `UIDVALIDITY` of the inbox with the version from when Automail read it. If a check fails, nothing moves. The tests `serverWithoutMoveOrUidplusChangesNothing`, `missingMailboxChangesNothing`, and `changedInboxChangesNothing` compare the commands, and no command after the failed check changes the server.
- **Design:** if one move fails, the next moves continue, and `MoveReport` gives each result. `failedMoveDoesNotStopTheOthers` is the test.
- **Design:** a mailbox from the settings matches a `LIST` entry by its bytes, or by its decoded name with the separator of the server, e.g. `Entw&APw-rfe` for `Entwürfe`, and `[Gmail]/Spam`. A mailbox with `\Noselect` or `\NonExistent`, and `INBOX`, cannot receive messages.
- **Evidence for the iCloud names:** recent iCloud logs in [Mozilla bug 1908529](https://bugzilla.mozilla.org/show_bug.cgi?id=1908529) show `* LIST () "/" "Archive"` without `\Archive`, and `* LIST (\Trash) "/" "Deleted Messages"`. [Mozilla bug 1975456](https://bugzilla.mozilla.org/show_bug.cgi?id=1975456) shows `* LIST () "/" "Junk"`. These are the default names in `automail.toml`.


### `ImapMailProvider.readInbox(choosing:)`

- **Design:** `EXAMINE`, `UID SEARCH ALL`, then `UID FETCH` of only the chosen messages. It skips `FETCH` if no message is chosen. It ignores `FETCH` responses for messages that it did not ask for, e.g. flag changes from other programs. `readingUsesOnlyCommandsThatChangeNothing` and `emptyInboxNeedsNoFetch` are the tests.
- **Design (`Envelope Conversion.swift`):** the subject and the display names stay raw bytes for `HeaderPresenter`. A group without members (e.g. `undisclosed-recipients:;`) gives its name. A message date comes from `INTERNALDATE`, which the server sets, not from the `Date` field, which the sender sets.


### Sessions and errors

- **Design:** each method opens its own session, and logs out also after an error. Each problem becomes a `MailError` with a sentence for the user. The `LOGIN` uses `IMAPConnection.Configuration.Logging.noLogging`, so the password does not go to a log.
- **Limits:** Automail uses only TLS on connect (usually port 993). It does not support `STARTTLS` or a connection without encryption.
- **Limits:** there is no time limit on a command. If a server stops answering, the user can stop Automail with Control-C. Each point of an interruption is safe, as the `MoveMethod` section says.


### `FakeImapServer` (tests)

- **Purpose:** test the real IMAP code and swift-nio-imap without a network.
- **Design:** a SwiftNIO server on a UNIX domain socket in `/tmp`. The path is short, because a socket path has a limit of about 104 bytes on macOS. Each test gives a script of responses, and compares the commands that the server received.
- **Limits:** it does not support IMAP literals, so the test user name and password do not need them.



## 2026-12-08 — Header fields as raw text, and the list of messages with `FETCH`

**Model:** Claude Opus 5.5
**Director:** Ky

**Confidence:** high for the limits and for the new design, because tests against the fake server show each of them. I could not test with iCloud Mail, so I do not know which of the two header requests iCloud Mail accepts.


### The problem with `ENVELOPE` and `UID SEARCH ALL`

The first version asked for `ENVELOPE`, and listed the inbox with `UID SEARCH ALL`. These have a defect for large data:

- `IMAPConnection` of swift-nio-imap 0.5.0 creates `IMAPClientHandler()` with its default limits. It keeps at most 8,192 bytes of a response that it did not parse yet (`IMAPDefaults.lineLengthLimit`), and a literal can have at most 4,096 bytes (`IMAPDefaults.literalSizeLimit`). `IMAPConnection.Configuration` cannot change these limits.
- An `ENVELOPE` is one attribute, so the library must keep all of it. A temporary test with an `ENVELOPE` of 300 recipients (about 15 KB) failed with `PayloadTooLargeError`, and the connection closed.
- A temporary test with a subject of 5,000 bytes, sent as a literal, failed with `ExceededLiteralSizeLimitError(actualCount: 5000, maximumCount: 4096)`.
- A temporary test of `UID SEARCH ALL` with 200,000 UIDs failed with `PayloadTooLargeError`. With 3,000 UIDs it worked. I did not find the exact limit, which can depend on how the bytes arrive.

Thus, one message from any sender could stop all reads. Automail shows the newest messages first, so the same message comes back at each run.


### Header fields as raw text

- **Design:** `UID FETCH` asks for `BODY.PEEK[HEADER.FIELDS (FROM TO SUBJECT)]`. The library gives a body section in parts of any size (`streamingBytes`), so its limits do not apply. In a temporary test, 22,588 bytes of header arrived whole. `largeHeadersDoNotStopTheRead` (600 recipients and a subject of 5,000 bytes) is the permanent test.
- **Design:** `MessageHeader` in `AutomailCore` reads `From`, `To`, and `Subject` from the raw text: address lists of RFC 5322 (section 3.4), with the obsolete forms of its section 4.4 (e.g. routes, and spaces around periods) and the UTF-8 of RFC 6532. The senders write this text, so the parser never fails. After a part that it cannot read, it continues at the next comma. `Message Header Tests.swift` has the tests, with damaged headers.
- **Design:** the library sends the field names as quoted strings: `HEADER.FIELDS ("FROM" "TO" "SUBJECT")`. RFC 3501 allows this (`header-fld-name = astring`). But servers have refused unusual forms of this section before, e.g. imap.mail.ru in [Geary bug 714902](https://bugzilla.gnome.org/show_bug.cgi?id=714902). Thus, if the server answers `BAD`, Automail asks for the whole header (`BODY.PEEK[HEADER]`), and reads the same three fields from it. `serverThatRefusesTheFieldListGivesTheWholeHeader` is the test. If the server answers `NO`, Automail stops with an error.
- **Design:** a body section with `PEEK` does not set `\Seen` (RFC 3501, section 6.4.5), and the header is not the body. Thus, the promises in `SafeCommand` do not change.
- **Limits:** Automail keeps at most 131,072 bytes of header for each message (`FetchedMessages.maximumHeaderLength`), so a message with a very large header cannot use much memory. The fields after the limit are lost (`headerAfterTheLimitIsCut`). With the whole header, a message whose `From` comes after 131,072 bytes of other fields shows no sender. I expect real headers to be much smaller, but I did not measure this.


### The list of messages

- **Design:** `UID FETCH 1:* (UID)` gives one short response for each message. A temporary test with 200,000 messages passed. It took 49 s in a debug build in my environment, which includes the time of the fake server, so this number is not the time with a real server. `largeInboxIsListed` (5,000 messages) is the permanent test.
- **Design:** if the inbox is empty (`EXISTS` is `0`), Automail sends no `FETCH` (`emptyInboxNeedsNoFetch`).
- **Limits:** the responses of other commands still have the limits of the library, e.g. a mailbox name longer than 4,096 bytes in the response to `LIST`. I expect that no real server sends one.


### Rejected alternatives

- Larger limits in the IMAP library: `IMAPConnection` creates its handler itself. A fork of swift-nio-imap is a large dependency to maintain.
- `ENVELOPE`, with a new connection that skips each message that fails: after the error, the connection is closed, and Automail does not know which message caused it.
- `ESEARCH` (RFC 4731), which gives the UIDs as ranges: it needs a capability that I could not confirm for iCloud Mail, so Automail needs `FETCH` anyway.
- Only `BODY.PEEK[HEADER]`: each server accepts it, but the server then sends all header fields, e.g. the `Received` lines. Automail asks for less data first.


### Other changes in this commit

- A `PREAUTH` greeting means that the server logged in before Automail sent the user name. Automail refuses it, because it must use only the account in its settings (`greetingThatLogsInForAutomailIsRefused`).
- `move(_:inboxVersion:)` with an empty plan does not connect (`emptyPlanDoesNotConnect`).
- Each response goes to a handler and is not kept, so a large response uses little memory.
- `Configuration.Server.port` is now `UInt16`. Before, the provider used `UInt16(clamping:)`, which can change an invalid port into a different valid port without an error.
- `FakeImapServer` removes its socket file when it stops.



## 2026-12-08 — Clipboard and password store in `AutomailPlatform`

**Model:** Claude Opus 5.5
**Director:** Ky

**Confidence:** high on Linux, where 15 tests run this code with shell scripts in place of the real tools. I could not build it on macOS. The parts that only macOS compiles are the two `#if os(macOS)` branches and the two declarations in `#if canImport(Darwin)`. I compiled the first two on Linux with the condition reversed. The declarations have the same form as `stdlib/private/SwiftPrivateLibcExtras/Subprocess.swift` in the Swift repository, which uses `posix_spawn_file_actions_t?` on Apple platforms and `posix_spawn_file_actions_t` on Linux.


### Tools of the system

- **Purpose:** copy the batch, paste the reply, and keep the password out of the settings file.
- **Design:** Automail runs the command-line tools of the system. On macOS: `pbcopy`, `pbpaste`, and `security`, at their fixed paths in `/usr/bin`, so a `PATH` entry cannot replace them. On Linux: `wl-copy` and `wl-paste` (Wayland), `xclip` (X11), and `secret-tool` (Secret Service), from absolute `PATH` entries only. The arguments go to the tool as a list, without a shell.
- **Rejected alternatives:**
    - `NSPasteboard` and the Security framework: they exist only on macOS, so Linux needs a second design anyway.
    - libsecret or a clipboard library as a C module: a compiled dependency, with build setup on each Linux system.


### Clipboard

- **Design (Wayland):** `wl-copy --type text/plain;charset=utf-8`. Without `--type`, `wl-copy` guesses the type with `xdg-mime`, and its [man page](https://man.archlinux.org/man/wl-paste.1.en) gives `--type` as the fix for wrong guesses. Applications on Wayland accept this type for UTF-8 text, e.g. [KDE](https://api.kde.org/frameworks/kguiaddons/html/wlrwaylandclipboard_8cpp_source.html) offers it so that GTK applications accept a copy.
- **Design (Wayland):** to paste, Automail asks `wl-paste --list-types`, then uses `wl-paste --no-newline --type` with the best plain text type. A reply that the user copies from a browser can also have the type `text/html`. The generic type `text` of `wl-paste` can choose any type that matches `text`, so Automail does not use it.
- **Design (X11):** `xclip -selection clipboard -target UTF8_STRING`, with `-in` or `-out`.
- **Design (macOS):** `LC_ALL=en_US.UTF-8`, because `pbcopy` and `pbpaste` convert text with the encoding of the locale.
- **Design (Linux):** Wayland if `WAYLAND_DISPLAY` is set and the two tools are in `PATH`. If not, X11 if `DISPLAY` is set and `xclip` is in `PATH`. If not, an error that names the packages.


### Password store

- **Design:** one item with the service `automail` and the account `<user name> at <host>`, e.g. `ky@icloud.com at imap.mail.me.com`.
- **Design:** `automail password` runs the tool on the terminal, and the tool asks for the password. Automail never sees what the user types.
- **Design:** if the lookup fails for any reason, the error says that Automail could not get the password, and tells the user to run `automail password`. I did not find a documented status for "not found" in `security`, so Automail does not depend on one. The tool writes its own message to the terminal, so a different problem (e.g. a locked keyring) is visible too.
- **Design:** the lookup removes one line break at the end, because `security … -w` writes one.


### `posix_spawn` instead of `Foundation.Process`

- **Problem:** on Linux, `Foundation.Process` gives a socket to the tool, and sees the end of the tool only when no process has that socket open ([swift-corelibs-foundation issue #4795](https://github.com/swiftlang/swift-corelibs-foundation/issues/4795)). A process that the tool leaves in the background also has the socket. My first version used `Process`, and the test with a fake `wl-copy` that leaves `sleep 20` in the background took 20.0 s. The real `wl-copy` stays in the background until the user copies something new, so Automail would stop after it copied the batch.
- **Design:** `ExternalTool` starts tools with `posix_spawn`, and waits only for the tool with `waitpid`. The two ends of each pipe close when a tool starts (`FD_CLOEXEC`), so a tool never has the write end of its own input. The tool gets the default action for `SIGPIPE`, which Automail ignores. A stream that the tool does not need is `/dev/null`, and its standard error is the terminal.
- **Evidence:** `copyDoesNotWaitForABackgroundProcess` now passes in less than 1 s. `toolThatEndsBeforeItReadsIsAnError` shows that a tool that ends early gives an error, and does not stop Automail.
- **Limits:** the program must ignore `SIGPIPE`. `output()` waits for the end of the output, so a tool that leaves a background process with its output open would block it. The tools that Automail reads from do not stay in the background, as far as I know.
- **Rejected alternatives:** the swift-subprocess package: a new dependency, and I did not check how it waits for a process on Linux.


### Tests

- **Design:** the suite runs one test at a time. In one run, a test could not start its script ("Text file busy"): a different test started a process while the first test wrote the script, and that process had the script open for writing.



## 2026-12-08 — The `automail` command

**Model:** Claude Opus 5.5
**Director:** Ky

**Confidence:** high for the parts with tests. The program itself (`Automail Program.swift` and `main.swift`) has no automatic tests, because it uses the real tools of the system. I ran it by hand on Linux, as the evidence below shows. I could not run it on macOS, or with a real mail server.


### Commands

- **Design:** `automail` reads a batch and continues with the reply, `automail password` saves the password, and `automail help` (also `-h` and `--help`) shows the usage. `AutomailCommand` reads the arguments. Each other argument is an error with the exit status 64 (`EX_USAGE` of `sysexits.h`), and nothing runs.
- **Design:** the exit status is 0 if Automail did what the user asked or the user stopped it, and 1 if a problem stopped it or a move failed.
- **Design:** `main.swift` ignores `SIGPIPE`, as `ExternalTool` needs.


### Files

- **Design:** the settings (`automail.toml`) and the record of kept messages (`automail state.json`) are in the current directory, so one directory is one account. `.gitignore` contains both names. Ky asked for a settings file that the repository ignores, and that Automail creates at the first run.
- **Design:** `SettingsFile` creates the file only if it does not exist, with `Data.WritingOptions.withoutOverwriting`, and then Automail stops and tells the user to edit it. It never changes a file that exists. `Settings File Tests.swift` has the tests.
- **Design:** the default file has no user name, so it is not valid. This makes the user read the file before the first connection.


### Order of the steps

- **Design:** `automail` reads the settings, then finds the clipboard tool, then gets the password, then connects. Thus, a missing clipboard tool does not open the password store.
- **Design:** `server.host` cannot be an IP address. The TLS library refuses an IP address as the server name. My manual run with `host = "127.0.0.1"` failed with `NIOSSLExtraError.cannotUseIPAddressInSNI` at the connection, so the settings now refuse it with a clear message.


### Changes in `TriageSession`

- **Design:** if the clipboard cannot give its text (e.g. it contains only an image), the user can copy again, as for a reply that is not valid. Before, this error stopped the run. Nothing changed at that point, so a new attempt is safe. `clipboardThatCannotPasteAsksAgain` is the test.
- **Design:** `run()` is now in steps (`readReply(for:)` and `apply(_:inbox:savedKept:)`), with `if` for the choices of the user. Ky's style uses `guard` only for a bad state, and a user who stops is not one.


### Evidence: a manual run on Linux

In a new directory with a space in its name, with fake `secret-tool`, `wl-copy`, and `wl-paste` scripts:

1. `automail --help` showed the usage, with the status 0.
2. `automail frobnicate` showed an error and the usage, with the status 64.
3. The first `automail` created `automail.toml` and gave the three next steps, with the status 0.
4. The second `automail` gave `line 9: server.username must be your user name …`, with the status 1.
5. `automail password` without `secret-tool` in `PATH` said which package to install, with the status 1. With the fake `secret-tool`, it ran `secret-tool store --label=Automail password for ky@icloud.com at 127.0.0.1 service automail account ky@icloud.com at 127.0.0.1`.
6. `automail` without `WAYLAND_DISPLAY` and `DISPLAY` said which packages to install, with the status 1.
7. `automail` with `WAYLAND_DISPLAY` got the password with `secret-tool lookup`, and tried to connect.



## 2026-12-08 — Documentation, and notes for the maintainers

**Model:** Claude Opus 5.5
**Director:** Ky

**Confidence:** high for the facts in the new parts of `README.md`, which I checked against the code and against the sources below. I wrote them in the style of ASD-STE100, but I could not run the checker of the STE word list, because the reference files are in a different Claude Project. Thus, the vocabulary is not verified.


### `README.md`

- **Purpose:** tell a user what Automail does, what it never does, and how to set it up and use it.
- **Design:** new sections: "What Automail does", "Safety", "Requirements", "Setup", "Use", and "Settings". The text of Ky above and below them did not change.
- **Evidence for the commands:**
    - `pacman`: `--sync`, `--refresh`, `--sysupgrade`, and `--needed` are in the [pacman man page](https://man.archlinux.org/man/pacman.8.en.html). The man page says that `--refresh` "should typically be used each time you use `--sysupgrade`".
    - Packages: `secret-tool` is in the package [libsecret](https://archlinux.org/packages/core/x86_64/libsecret/files/), and [xclip](https://archlinux.org/packages/extra/x86_64/xclip) and wl-clipboard are packages in the Arch Linux repository "extra".
    - KDE Wallet supports the Secret Service since KDE Frameworks 5.97.0, says the [ArchWiki](https://wiki.archlinux.org/title/KDE_Wallet).
    - `swift run --configuration release`: from `swift run --help` of Swift 6.4.3.
    - App-specific passwords: [Apple Support 102654](https://support.apple.com/102654).


### `LLM transparency/README.md`

- **Design:** two new lines in the list of models: Sonnet 5.5 for `TextSanitizer`, and Opus 5.5 for this work.


### Notes for the maintainers

I did not change these, because they are not part of this work, or because only Ky can decide:

1. This journal and the journal of `TextSanitizer` are "Untracked". Please create an issue for each, and rename each file with its issue number.
2. `CONTRIBUTING.md` asks for PRs to the `nightly` branch, but the repository has no `nightly` branch. I used `production` as the base.
3. `CONTRIBUTING.md` says to open the `.xcodeproj` file, but the repository has no `.xcodeproj`. Xcode can open `Package.swift` directly.
4. `LLM transparency/README.md` says "Deadass Simple Media Player" in place of "Automail". Its lines "5 Opus" and "5 Sonnet" can be from that project too.
5. `README.md` says "wrote the some of it", which can be a typo for "wrote some of it".
6. `README.md` says that Ky reviewed all of the code. If this work goes into `production` without a review, that sentence is not true for it. `LLM transparency/README.md` already says that some code was accepted without a review.
7. Nothing in this work ran on macOS, or with a real mail server. The first real run is the first test of these parts: the TLS connection, the response of iCloud Mail to `BODY.PEEK[HEADER.FIELDS ("FROM" "TO" "SUBJECT")]`, the keychain, and `pbcopy` and `pbpaste`.



## 2026-12-08 — Constants first in two test comparisons

**Model:** Claude Opus 5.5
**Director:** Ky

- **Problem:** two comparisons in the tests had the constant on the right of `==`: one in `Configuration Tests.swift`, and one in `Fake Imap Server.swift`. I found them with a search of all changed Swift files for `== .`, `== "`, and similar patterns.
- **Design:** the style of the repository puts literals and constants on the left of `==`, e.g. `.control == properties.generalCategory`. No behavior changed.
- **Evidence:** all 135 tests pass.
