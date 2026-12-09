# Automail

Airgapped LLM eMail triaging for macOS & CachyOS.

This project is open-source and public-domain because Ky believes that to be the most ethical way to make software,
but it's also just a personal project that Ky is making solely for itself and no one else. Please keep in-mind that if you use this project, you are not the target audience.



## What Automail does

Automail sorts the messages in your inbox with help from Claude. Automail does not connect to Claude.
You move the text between Automail and Claude with the clipboard. This is the airgap.

Each run has these steps:

1. Automail reads the headers of the newest messages in your inbox.
2. Automail copies a batch of these headers to the clipboard.
3. You paste the batch into a chat with Claude. The batch tells Claude how to reply.
4. Claude replies with one action for each message.
5. You copy the reply, and press Return in Automail.
6. Automail shows the plan.
7. If you approve the plan, Automail moves the messages.

The actions are:

- `alert`: the message is important. It stays in the inbox, and the plan shows it first.
- `keep`: the message stays in the inbox.
- `archive`: Automail moves the message to the archive mailbox.
- `junk`: Automail moves the message to the junk mailbox.
- `trash`: Automail moves the message to the trash mailbox.

A message that Claude keeps does not come back in a later batch. This is also true for `alert`.



## Safety

- Automail never deletes a message permanently. The `trash` action only moves a message to the trash mailbox.
- Automail never sends mail.
- Automail never reads the body of a message. From the header, it uses only the `From`, `To`, and `Subject` fields. It also uses the time when the server received the message.
- Automail never marks a message as read.
- Automail moves messages only after you type `y`.
- Before a name or a subject goes into the batch, Automail removes hidden characters. It also hides text that can contain a secret, e.g. a login code or a link.
- The settings file never contains your password. The keychain of macOS or the Secret Service of Linux keeps it.
- Automail always uses TLS, and checks the certificate of the server.



## Requirements

- macOS 15 or later, or Linux
- Swift 6.4 or later
- An IMAP account. For iCloud Mail, you need an [app-specific password](https://support.apple.com/102654).
- On Linux:
    - On Wayland: `wl-copy` and `wl-paste`, from the package `wl-clipboard`
    - On X11: `xclip`, from the package `xclip`
    - `secret-tool`, from the package `libsecret` on Arch Linux
    - A Secret Service, e.g. GNOME Keyring or KDE Wallet. For KDE Wallet, see [KDE Wallet on the ArchWiki](https://wiki.archlinux.org/title/KDE_Wallet).

To install the tools on CachyOS with Wayland:

```sh
sudo pacman --sync --refresh --sysupgrade --needed wl-clipboard libsecret
```



## Setup

1. Make an app-specific password for iCloud Mail. Apple tells how in [Sign in to apps with your Apple Account using app-specific passwords](https://support.apple.com/102654).
2. In the directory of this repository, run `swift run --configuration release automail`. Automail creates `automail.toml`, and stops.
3. In `automail.toml`, write your user name for iCloud Mail in `username`, e.g. `"name@icloud.com"`.
4. Run `swift run --configuration release automail password`.
5. When the password store asks for the password, type the app-specific password.



## Use

1. Run `swift run --configuration release automail`.
2. Paste the batch into a chat with Claude.
3. Copy all of the reply of Claude.
4. In Automail, press Return.
5. Read the plan.
6. To move the messages, type `y` and press Return. To stop without a change, press Return.



## Settings

`automail.toml` has a comment for each setting. You can change these settings:

- The server, the port, and the user name
- The names of the mailboxes for `archive`, `junk`, and `trash`. The default names are the names in iCloud Mail.
- The number of messages in a batch (default: 50)
- The largest number of characters in each name, address, or subject (default: 200)
- The actions that Claude can use

Automail keeps a record of the messages that Claude kept in `automail state.json`. Git ignores this file and `automail.toml`.



## LLM transparency

[I, Ky,](https://KyLeggiero.me) reviewed all the code in this repo, and wrote the some of it. Nothing gets into production code without my careful review and explicit approval, no matter who or what wrote it. See [the PRs](https://github.com/KyNorthstar/Automail/pulls) for proof of that.

A lot of it was written using LLMs, either directly writing it, or assisting contributors like myself.

Because transparency fucking matters, I'm making sure all of that is documented in the [LLM transparency](./LLM%20transparency) folder of this repo.
