# Untracked 2026-Q4: `TextSanitizer` and the journal instructions

**Model:** Claude Sonnet 5.5
**Initial Director:** Ky
**Branch base:** `production`

Email headers contain text that a sender controls. Automail must clean that text before a person or program reads it.

There is no issue for this work. A maintainer must create one, and then rename this file.



## 2026-12-08 — `TextSanitizer`

**Model:** Claude Sonnet 5.5
**Director:** Ky

This section was written after commit `0611236`. It describes the code at commit `d151256`, which includes changes by the maintainer.

**Confidence:** the descriptions agree with the source code. I did not build the package or run the tests.


### `TextSanitizer`

- **Purpose:** remove line breaks, terminal control codes, invisible characters, and text-direction overrides from header text. A secret filter cannot find a word that contains invisible characters.
- **Design:** a `public struct` with one immutable setting. Thus, it can be `Sendable`, and all header fields can obey the same rules. The caller must decode the header encoding first.
- **Evidence:** `Text Sanitizer Tests.swift`.


### `maximumLength` and `init(maximumLength:)`

- **Purpose:** stop one very long value from filling the list.
- **Design:** `UInt` cannot hold a negative limit. `init` changes `0` to `1`, because a cut result needs space for `…`.
- **Evidence:** `longTextIsCut`.
- **Limits:** the doc comment says that the value must be at least `1`. The code also accepts `0`.


### `sanitizing(_:)`

- **Purpose:** give a one-line copy of the text without hidden content.
- **Design:** the steps have this sequence:
    1. Remove hidden scalars, and change each white space scalar to a space.
    2. Split at spaces and join, which removes extra spaces.
    3. Limit the number of scalars in each `Character`.
    4. Cut the text to `maximumLength`.

    Step 1 comes before step 2. Thus, `"a \u{200B} b"` becomes `"a b"` with one space.
- **Evidence:** `whiteSpaceBecomesSingleSpaces`, `hiddenScalarsAreRemoved`, and `secondPassChangesNothing`.
- **Limits:** the result has no zero-width non-joiners. This can change the shape of some scripts, e.g. Persian.


### `truncated(_:)`

- **Purpose:** apply the length limit, and show the reader that the text is not complete.
- **Design:** the limit counts `Character` values, which prevents a cut in the middle of an emoji. The result includes `…` in the limit, and has no space before it.
- **Evidence:** `longTextIsCut`.


### `maximumScalarCount` and `limitingScalarCount`

- **Purpose:** one visible character can hold thousands of combining marks. A limit on `Character` values alone does not stop this.
- **Design:** each `Character` keeps its first 32 scalars. The value 32 is a judgment, not a value from a standard. It is larger than each emoji in the tests.
- **Evidence:** `oneCharacterCannotHoldUnlimitedMarks`.


### `removingHiddenScalars()`

- **Purpose:** remove hidden content but keep emoji.
- **Design:** it examines Unicode scalars, because one Swift `Character` can contain visible and hidden scalars together. It examines white space first. A line break is also a control character, and it must become a space instead of nothing.
- **Evidence:** `whiteSpaceBecomesSingleSpaces` and `visibleTextDoesNotChange`.
- **Rejected alternatives:** removal of all invisible scalars breaks emoji such as `👩‍💻`, `❤️`, and the flag of Scotland.
- **Limits:** the doc comment says that this function collapses runs of white space. It does not. `sanitizing(_:)` does that.


### `isHidden`

- **Purpose:** give one definition of hidden content.
- **Design:** control characters, format characters, and default-ignorable code points. The Unicode properties include characters that a short list can miss, e.g. the Hangul filler `U+3164`.
- **Evidence:** `hiddenScalarsAreRemoved`.


### `isPictograph`

- **Purpose:** identify the scalars that a zero-width joiner can join.
- **Design:** the Unicode emoji property, with a value of `U+2000` or more. The lower limit excludes digits, `#`, and `*`, which also have that property.
- **Evidence:** `hiddenScalarsAreRemoved` makes sure that `"1\u{200D}2"` becomes `"12"`.


### `isPartOfEmoji(after:before:)` and its constants

- **Purpose:** keep the three types of invisible scalar that emoji need: style selectors, the zero-width joiner, and tag characters.
- **Design:** each type stays only at a position where an emoji can use it. `previous` comes from the cleaned result, and `next` comes from the source text. The names `zeroWidthJoiner`, `blackFlag`, `emojiTags`, and `styleSelectors` replace numbers that a reader cannot recognize.
- **Evidence:** `visibleTextDoesNotChange` and `hiddenScalarsAreRemoved`.
- **Limits:** tag characters after a black flag stay, although they do not make a real flag. A reader cannot see them.

**Known defect, not corrected:** a style selector stays after each scalar that has the Unicode emoji property. Digits, `#`, and `*` have that property ([Unicode emoji data](https://www.unicode.org/Public/16.0.0/ucd/emoji/emoji-data.txt)). Thus, `"1\u{FE0F}2"` keeps an invisible scalar, which can hide a code from a secret filter. A possible correction is to keep the selector after these 12 scalars only when `U+20E3` follows it. No test covers this defect.


### Tests

- **Purpose:** protect the promises of `TextSanitizer` against hostile text.
- **Design:** some tests compare Unicode scalars, because `String` equality accepts different scalars that have the same meaning. `secondPassChangesNothing` makes sure that a second pass is safe.


### `Package.swift`

- **Purpose:** put the logic in the `AutomailCore` library, which tests and programs can import.
- **Design:** platform code stays out of `AutomailCore`. This helps the package operate on macOS and CachyOS. The maintainer then added the `automail` program.



## 2026-12-08 — Journal instructions in `AGENTS.md`

**Model:** Claude Sonnet 5.5
**Director:** Ky

- **Problem:** the maintainer saw a service stop responses with the label `reasoning_extraction` during work with this journal. The cause is not confirmed.
- **Purpose:** ask for documentation about the code, for a maintainer who reads it years after.
- **Design:** the instructions ask for the purpose, the design, and the evidence for each thing in the code.
- **Evidence:** the patch applies to commit `d151256`. This journal is the first test of the new instructions.
- **Limits:** a service can continue to stop a response.



## 2026-12-08 — Style selectors after keycap bases

**Model:** Claude Opus 5.5
**Director:** Ky

This section corrects the known defect in the `removingHiddenScalars()` section above.

**Confidence:** I built the package and ran the tests with Swift 6.4.3 on Ubuntu 24.04 (x86_64). All tests pass. I did not build on macOS.


### `keycapBases` and `combiningEnclosingKeycap`

- **Problem:** a style selector stayed after each scalar with the Unicode emoji property. Digits, `#`, and `*` have that property. Thus, `"1\u{FE0F}2"` kept an invisible scalar between the two digits. Before this change, these new cases of `hiddenScalarsAreRemoved` failed: `"1\u{FE0F}2\u{FE0E}3"`, `"#\u{FE0F}*\u{FE0E}x"`, and `"9\u{FE0F}"`.
- **Purpose:** keep a style selector after these 12 scalars only when it is part of a keycap emoji, e.g. `1️⃣`.
- **Design:** after a scalar in `keycapBases`, a style selector stays only when `combiningEnclosingKeycap` (`U+20E3`) comes next. The `switch` case with the `where` clause comes before the general case. Thus, the general case does not see the 12 keycap bases. Other emoji keep their style selectors, e.g. `©️`.
- **Evidence:** the three new cases of `hiddenScalarsAreRemoved`. The new cases of `visibleTextDoesNotChange` make sure that `#️⃣ *️⃣ 0⃣` and `©️ ®️ ™️` do not change. In the Unicode emoji data, a digit with `U+FE0F` is an emoji sequence only together with `U+20E3` ([Unicode mailing list, 2024-05](https://corp.unicode.org/pipermail/unicode/2024-May/010926.html), which quotes `emoji-variation-sequences.txt` and `emoji-sequences.txt`).
- **Limits:** a keycap base with a style selector, but without `U+20E3`, loses the style selector. Some systems show such a sequence as an emoji, but Unicode does not list it as one.


### Doc comment of `removingHiddenScalars()`

- **Problem:** the doc comment said that the function collapses runs of white space. It does not.
- **Design:** the doc comment now says what the function does: it changes each white space scalar to a space. `sanitizing(_:)` collapses the runs.
