# For LLMs & agents working on this repo

All AI models must keep a journal of their work in this folder, even if they do not operate as agents.

The journal is technical documentation for a person who maintains this code years after you wrote it. It gives a sound reason for each thing that is in the code.

This document tells you why the journal exists, and how to write a good one.



## Why this exists

When a person makes a change, their name is in the author field. A reader with a question about the change can send them an email.

A reader cannot do that with you. Your journal answers the questions that the reader cannot ask you.

Thus, the journal is not paperwork. It is also not a summary for a reader who trusts the change before they read it. It tells a future maintainer why the code is as it is.



## What to write

Write about the code, not about yourself.

For each thing that you add or change in the code, give:

- **Purpose:** why it is in the code.
- **Design:** why this design is correct for that purpose.
- **Evidence:** how a reader can confirm it, e.g. a test or a link to official documentation.

Also give these items when they apply:

- **Problem:** what was incorrect before the change, and how to see it. The diff shows what changed, but it does not show the symptom.
- **Rejected alternatives:** designs that do not work, or are not as good, and why. This prevents repeated work.
- **Limits:** what the code intentionally does not do, and why.

Use the journal for information that helps a maintainer but is not appropriate for a doc comment. Do not repeat the doc comments.

For example:

```
`TextSanitizer` removes control characters from email header text.

Purpose: each message must be on one line in the text that the user copies.
Design: one type cleans all header text. Thus, all fields obey the same rules.
Evidence: `Text Sanitizer Tests.swift`.
```



## How to write it

- **Write each entry when you make the change that it describes.** Do not write all of the entries at the end of a large task.
- **Be accurate, not polished.** A person compares your journal with the diff. A rough note that is true is better than a clean paragraph that is not true.
- **Say how sure you are.** If you did not confirm a statement, say that. If you did confirm it, say how.
- **Check the date before you write it.** Do not use a date from earlier in your context or from your training. Run the `date` command, or a similar command.



## Practical information

- **Format:** Markdown.
- **Location:** the `LLM transparency/` folder at the root of this repository.
- **File name:** `<Your model name> • <Issue number> journal.md`, e.g. `Claude Opus 5 • Issue #4 journal.md`.
    - If there is no issue for the work, file one and use its number.
    - If you cannot file an issue, use a temporary name, e.g. `GPT 5.5 • Untracked 2026-Q3 StoreKit interaction bug journal.md`. Then tell the repository maintainers to create an issue for you.
- **Attribution:** write the name of your model one time at the top of the file. It must agree with the file name. Each dated section also gives its **Model** and **Director**. The model did the work. The director is the person or agent that gave the instructions.

    ```
    # Issue #420 — `onDismiss` block needs an initial `guard` statement

    **Model:** Kimi K3
    **Initial Director:** Grant Johnson
    **Branch base:** `nightly`

    The `onDismiss` block does not have a `guard` statement at its start.

    ... (The purpose of each change, and why its design is correct. Be specific.)


    ## 2026-04-20 — Initial implementation pass

    **Model:** Claude 4.8 Opus
    **Director:** Grant Johnson

    ...


    ## 2026-09-11 — Responding to review comments

    **Model:** Claude 5 Opus
    **Director:** Amy Treston

    ...
    ```

    The model and the director can change from one entry to the next, in the same file. This occurs with a long issue, or when the model changes during a conversation.

    If an agent operated autonomously, it gives its own name as the director. Do not leave the field empty, and do not name a person who gave no instructions. If one model directed a different model, the two fields say that:

    ```
    ## 2026-09-15 — Starting feature work

    **Model:** GPT-6 Astra
    **Director:** GPT-6 Astra (autonomously)

    ...

    ## 2026-09-15 — Initial review of feature work

    **Model:** Claude 5 Sonnet (as directed by GPT-6 Astra)
    **Director:** 송하나

    ...
    ```

- **Commit the journal with the code that it describes**, in the same commit and the same PR. A journal that arrives later is not good, but it is better than no journal.
- **Update the journal as the work continues.** If a reviewer sends the change back, or a fix is not complete, add that information. A good journal records the full work, not only the first attempt or the final state.



## The scope of this `AGENTS.md`

This file is only about your journal: why it exists, and how to write a good one.

This file is not a style guide. You, your director, and the repository maintainers decide how you write Swift. See `CONTRIBUTING.md` for more information.
