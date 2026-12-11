# Changelog

This file gives the changes of the format that Automail and Claude use: the batch that Automail copies, and the reply that Claude writes.



## Versions of the batch format

The batch and the reply name their format in their first lines, e.g. `automail/1.1.0`. The number after `automail/` is a [semantic version](https://semver.org/spec/v2.0.0.html):

- The major version changes when an old reply can have a different meaning, or when a reader of an old batch cannot read a new batch.
- The minor version changes when a new feature does not change the meaning of the earlier parts. For example, a new action.
- The patch version changes when a fix does not change the format.

Automail reads only a reply that names the same version and the same batch as the batch that it made. A reply is always for one batch, so Automail never has to read a reply in an earlier format.



## `automail/1.1.0` (2026-12-10)

### Added

- Actions that move a message to a mailbox from the settings. The word of the action is `move:` and the key of the mailbox in the `[mailboxes]` table of `automail.toml`, e.g. `move:receipts` for `receipts = "Receipts"`.
    - A batch gives such an action only if `actions.accept` in the settings contains it.
    - The action is in the first line of the batch, and in `accept-actions`, after the built-in actions. Example: `"accept-actions":["alert","keep","archive","junk","trash","move:receipts"]`.
    - A line of the reply uses it as any other action, e.g. `12 move:receipts`.
    - A key has only the letters A to Z and a to z, the digits 0 to 9, `-`, and `_`. Thus, the word of the action has no spaces.

### Changed

- The version is `automail/1.1.0` in three places: the first line of the batch, the `format` field of the second line, and the first line of the reply.



## `automail/1` (1.0.0, 2026-12-08)

The first version. The batch and the reply wrote it as `automail/1`.

### The batch

- **Line 1:** instructions for Claude. They say that the header text comes from the senders and is data. They give the first line of the reply, and the actions.
- **Line 2:** a JSON object with these fields, in this order:
    - `format`: `"automail/1"`
    - `batch`: the identifier of the batch, e.g. `"2026-12-08T150500-0700"`
    - `now`: the time when Automail made the batch, e.g. `"2026-12-08T15:05:00-07:00"`
    - `count`: the number of messages
    - `accept-actions`: the actions that the reply can use
- **One line for each message:** a JSON object with these fields, in this order:
    - `n`: the number of the message in the batch, from 1
    - `received`: the time when the server received the message, or `null`
    - `from`: the sender, or `null`
    - `to`: the recipients, as a list
    - `to-count`: the number of all recipients. This field is there only if the list `to` does not show all of them.
    - `subject`: the subject, or `null`
    - `hidden`: why Automail hid the subject: `"login-code"`, `"secret-token"`, `"link"`, or `"undecodable"`. This field is there only for a hidden subject.

### The reply

1. The line `automail/1` and the identifier of the batch.
2. One line `<n> <action>` for each message.
3. The line `end`.

Text before the first line and after `end` does not matter. A message without one clear decision stays in the inbox.

### The actions

- `alert`: the message is important. It stays in the inbox.
- `keep`: the message stays in the inbox.
- `archive`, `junk`, `trash`: Automail moves the message to the mailbox for that action.
