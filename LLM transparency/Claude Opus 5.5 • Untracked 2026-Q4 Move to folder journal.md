# Untracked 2026-Q4 — Move messages to mailboxes from the settings

**Model:** Claude Opus 5.5
**Initial Director:** Ky
**Branch base:** `feature/Claude/automail-first-version` (`dbf38cd` on GitHub)

Ky wants to tell Claude "send all receipts to the Receipts mailbox". Before this change, Automail could only move messages to the archive, junk, and trash mailboxes.

This change adds `move:` actions, e.g. `move:receipts`, for mailboxes that the user adds in the settings. It also changes the version of the batch format to `automail/1.1.0`, and adds `CHANGELOG.md` for the format.



## 2026-12-10 — Design, before the code

**Model:** Claude Sonnet 5.5, then Claude Opus 5.5
**Director:** Ky

The design came from a discussion in chat. These decisions are Ky's, and the code follows them:

1. **Ky names the mailboxes in `automail.toml`.** The code names no mailbox except the defaults of `archive`, `junk`, and `trash`. Ky: the feature must be "arbitrary and future-extensible, not hardcoded based on my current naming conventions".
2. **A mailbox in `[mailboxes]` does nothing by itself.** Only `actions.accept` turns an action on. My first proposal turned on the action when the mailbox was in the table. Ky rejected it: "Just noting the name of a mailbox shouldn't enable/disable functionality." Thus, one place turns each action on or off.
3. **The word of the action is `move:` and the key**, as Ky wrote it: `accept = [..., "move:receipts"]`.
4. **The format version is a semantic version**, `automail/1.1.0`, and `CHANGELOG.md` records the changes of the format. Both are Ky's requests.

Rejected alternatives:

- **Claude writes any mailbox name in its reply.** Rejected before Ky gave the design. The headers in a batch come from strangers. A crafted subject can try to make Claude move a message to a mailbox that the user never looks at. With a list in the settings, the worst result is a message in the wrong one of the user's own mailboxes.
- **A separate `[folders]` table.** `[mailboxes]` already maps a key to a mailbox name, so a second table only adds a second place to look.
- **Parse the version with Swift-SemVer.** Ky allowed [RougeWare/Swift-SemVer](https://github.com/RougeWare/Swift-SemVer) at `3.0.0-Beta.6` if parsing is necessary. It is not necessary now: Automail writes its version into the batch, and the reply must repeat that exact text. A comparison of two strings needs no parser. If Automail must one day accept a reply in a different version, that is the time to add the dependency. I confirmed that the tag `3.0.0-Beta.6` exists with `git ls-remote`.



## 2026-12-10 — `TriageAction.move(mailboxKey:)`

**Model:** Claude Opus 5.5
**Director:** Ky

- **Purpose:** an action for each mailbox that the user adds.
- **Design:**
    - `TriageAction` was a `String` enum with `CaseIterable`. An action for any key needs an associated value, so the enum lost its raw value and `allCases`.
    - `word` and `init?(word:)` replace `rawValue` and `init?(rawValue:)`. The word is the text in the batch and in the reply.
    - `builtIns` replaces `allCases`. It keeps the fixed order of the five old actions, which is the order of the plan that the user sees.
    - `isValidMailboxKey(_:)` allows only `A`–`Z`, `a`–`z`, `0`–`9`, `-`, and `_`. These are the characters of a TOML bare key. The reason: the reply parser separates the words of a line at white space, so a key with a space cannot be one word. Also, a model copies a short plain word more reliably than one with punctuation or non-ASCII letters. This second reason is my judgment, not a measurement.
    - The enum is no longer `Codable`. Nothing encoded it. The build confirmed this.
- **Evidence:** `Triage Action Tests.swift`: each word reads back as its action, and words such as `move:`, `move:my receipts`, `Move:receipts`, and `move:Quittungen-ä` are not actions.



## 2026-12-10 — Settings: custom mailboxes and `move:` in `actions.accept`

**Model:** Claude Opus 5.5
**Director:** Ky

- **Purpose:** read the mailboxes that the user adds, and check each `move:` action before Automail connects.
- **Design:**
    - `Configuration.Mailboxes.custom` holds each key of `[mailboxes]` other than `archive`, `junk`, and `trash`.
    - Before this change, an unknown key in `[mailboxes]` was an error, because the settings reader reports each key that it did not read. Now `customMailboxNames()` reads all other keys, so they are not unknown.
    - Each custom name has the same rule as the built-in names: not empty, not `INBOX`, no control characters.
    - A key that `isValidMailboxKey(_:)` refuses is an error on its line. An example is the quoted TOML key `"my receipts"`.
    - `actions.accept` gives a specific message for each wrong `move:` action: no such key in `[mailboxes]`, a built-in key (`move:archive`: write `archive`), or no valid key after `move:`.
    - Order of `acceptedActions`: the built-in actions in their fixed order, then the `move:` actions in the order of `actions.accept`. The TOML library gives a table as a dictionary, which has no order. The list in `actions.accept` has an order, so it decides the order of the `move:` actions.
    - The comments in the default settings file tell how to add a mailbox and its action. The defaults did not change, so a new file has no `move:` action.
- **Evidence:** `Configuration Tests.swift`: one line-numbered error for each wrong case, the order of the accepted actions, and a mailbox that no action accepts. The line number for the quoted key `"my receipts"` is correct. I did not know that before the test, because `TomlKeyLocator` was written for bare keys.
- **Limits:** two keys can name the same mailbox, e.g. `receipts = "Archive"`. That is allowed. It is not dangerous, and it can be intentional.



## 2026-12-10 — Batch, reply, and plan

**Model:** Claude Opus 5.5
**Director:** Ky

- **Batch:** a `move:` action is in the instructions and in `accept-actions` with its word, e.g. `move:receipts`. The first line of the batch does not give the name of the mailbox. The key is a name that the user chose, and the rules for Claude can explain it.
- **Reply:** a line uses a `move:` action like any other action. A `move:` action that the batch does not accept makes its line unclear, so its message stays in the inbox. This includes a different case, e.g. `move:Receipts` for the key `receipts`. TOML keys are case-sensitive, so Automail does not guess.
- **Plan:** `moves(mailboxes:)` and `preview(mailboxes:)` use the order of `batch.acceptedActions` in place of `TriageAction.allCases`. The title of a `move:` group is e.g. `Move (receipts)`, and the line gives the mailbox name: `Move (receipts): 2 messages move to "Receipts"`. A title such as `Move:receipts:` has two colons, and it is harder to read.
- **IMAP:** no change. `ImapMailProvider.move(_:inboxVersion:)` already finds each destination by name, and makes sure that all of them exist and can receive messages before it changes anything.
- **Evidence:**
    - `Batch Tests.swift`: `moveActionsAreListedWithTheirWords`.
    - `Triage Reply Tests.swift`: `moveActionCountsOnlyIfTheBatchAcceptsIt`.
    - `Triage Plan Tests.swift`: `moveActionsComeAfterTheBuiltInActionsInTheirAcceptedOrder` checks the exact preview text.
    - `Triage Session Tests.swift`: `acceptedMoveActionMovesToItsMailbox` runs a session from the batch to the moves.
    - `Imap Mail Provider Tests.swift`: a move to "Receipts" uses `UID COPY`, `UID STORE`, and `UID EXPUNGE` for only the copied messages, like iCloud Mail needs. A missing "Receipts" stops all of the moves before `SELECT`.



## 2026-12-10 — Format version `automail/1.1.0`, and `CHANGELOG.md`

**Model:** Claude Opus 5.5
**Director:** Ky

- **Purpose:** a reader of a batch, a person or a model, can see which features the batch can use. Ky asked for semantic versions and a public changelog.
- **Design:**
    - `Batch.format` is `"automail/1.1.0"`. The old `automail/1` counts as 1.0.0.
    - The new actions are a new feature, and the meaning of the old parts did not change, so this is a minor version.
    - Automail still requires the first line of the reply to match its batch exactly. A reply is for one batch only, and its batch identifier must match too, so a reply in an older format cannot be for a batch that Automail is waiting for.
    - The tests now also refuse `automail/1` and `automail/1.0.0` replies.
- **`CHANGELOG.md`:** one section for each version of the format. The section for 1.0.0 describes the whole format, so the file is complete without the code. I checked each field and value in it against `Batch.swift` and `HiddenReason`.
- **Limits:** the clipboard test in `System Tools Tests.swift` still uses the text `automail/1 reply`. That text is only data for the clipboard, and is not a reply that Automail reads, so I did not change it.



## 2026-12-10 — `README.md`

**Model:** Claude Opus 5.5
**Director:** Ky

- **Purpose:** tell the user how to add a mailbox and its action, and where the format versions are.
- **Design:**
    - New action in the list of actions. New section "Move to other mailboxes", with the example of "Receipts".
    - A note that moving or renaming `automail state.json` gives the kept messages to Claude again. Without that step, the messages that Claude kept before the user added a mailbox never come back in a batch, so they cannot move to the new mailbox. I confirmed in `KeptMessages` and `TriageSession` that a missing record is the same as an empty record.
    - In "Setup", a note to use the primary address of the account. During Ky's first real run on 2026-12-09, iCloud Mail refused the login with an alias of the account, and accepted it with the primary address. That is one observation, so the text says "can cause".
- **Confidence:** I wrote the new text in the style of ASD-STE100. I could not run the checker of the STE word list, because its files are in a different Claude Project. Thus, the vocabulary is not verified.



## Notes for the maintainers

1. This journal is "Untracked". Please create an issue for it, and rename the file with its issue number.
2. The patches go on top of `feature/Claude/automail-first-version`, which is not in `production` yet.
3. Nothing in this change ran on macOS or against iCloud Mail. The first real move to a new mailbox is the first test of it with a real server.
