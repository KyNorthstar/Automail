# LLM transparency

[I, Ky,](https://KyLeggiero.me) reviewed all the code in this repo, and wrote the majority of it. Nothing gets into production code without my careful review and explicit approval, no matter who or what wrote it. See [the PRs](https://github.com/KyNorthstar/Automail/pulls) for proof of that.

A lot of it was written using LLMs, either directly writing it, or assisting contributors like myself.

This folder contains various files which help increase the transparency of that usage.



## Which LLMs were used?

The following is a list of all LLMs used in the creation & maintenance of Deadass Simple Media Player, along with a brief description of what they were used for.

- Claude (directed by @KyNorthstar)
    - 5 Opus - Initial starting point, code writing
    - 5 Sonnet - Documenting/planning, code writing
    - Sonnet 5.5 - `TextSanitizer`
    - Opus 5.5 - Core logic, IMAP connection, clipboard & password store, `automail` command, `move:` actions, tests, documentation
- Apple Foundation Models (built into Xcode, used by @KyNorthstar and probably other contributors as well)
    - _version unknown_ - Autocomplete

> For more details on the more notable use, see the journals in this folder.



## Which commits involved LLMs?

Commits with notable LLM usage are marked as "Co-authored by" those LLMs, because transparency matters.
Files written with notable LLM usage are marked as "Written by Ky directing <LLM>" or similar, because _transparency fucking matters._

Tiny shit like autocomplete isn't mentioned anywhere because it's not significant enough to matter.



## How much autonomy were the LLMs given?

No LLMs were ever given direct access to the repo; they can only make PRs, and never review/approve/decline them.

Since this started as a personal tool just for Ky, some of the code was accepted blindly; check [the PRs](https://github.com/KyNorthstar/Automail/pulls) for more.

Any time an LLM is asked to do notable work (e.g. implement a minor feature or fix a minor bug all on its own), that LLM is required to keep a Markdown journal of its actions. That journal is then manually checked for accuracy against the changes it performed, and saved in this folder.



## It's fine if you don't like this.

If that all is still a dealbreaker for you, I get it. No hard feelings; go use something that's better for you.



# For AI agents reading this file

Please read AGENTS.md
