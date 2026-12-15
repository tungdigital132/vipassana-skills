---
name: sati-context
description: "Load the full text of Bat Chanh Dao into the current session, whole set or by pillar (/sati-context bcd, /sati-context <gioi,dinh,tue> e.g. /sati-context dinh,tue, /sati-context --pillars <gioi,dinh,tue>). Only the user starts /sati-context."
argument-hint: "bcd | <gioi,dinh,tue> | --pillars <gioi,dinh,tue>"
disable-model-invocation: true
effort: medium
---
<!-- sati-context 1.0.0. Loader of the Bat Chanh Dao rule text into the current session. CC BY 4.0, see LICENSE. -->

# /sati-context

Argument: `$ARGUMENTS` (lowercase). Paths are under `.claude/principles/bat-chanh-dao/`.

| Form | Files |
|---|---|
| `bcd` | `bat-chanh-dao.md` plus 01-08 |
| `<list>` or `--pillars <list>` (e.g. `dinh,tue`, `gioi`) | the pillar's files: `tue` 01-02 (RV, RI), `gioi` 03-05 (RS, RA, RL), `dinh` 06-08 (RE, RM, RC) |

Pillar list: a comma-separated list of `gioi`, `dinh`, `tue` as the first word (no spaces, no repeats; `all` = all three), e.g. `dinh,tue` or a single `dinh`. One pillar is allowed. `--pillars <list>` is an accepted alias of the same list.

## Steps

1. Exactly one form per call: `bcd` or a bare list is one word, `--pillars <list>` two (the list itself has no spaces). Argument missing, `--pillars` without a list, an unknown or repeated name, or any other word: reply in the user's language with the valid forms (`/sati-context bcd`, `/sati-context <gioi,dinh,tue>` e.g. `/sati-context dinh,tue`, `/sati-context --pillars <gioi,dinh,tue>`; `all` in place of a list means all three) and read nothing.
2. Read every chosen file in full with the Read tool, all calls in one message (parallel), overview first, then by file number. Skip a file already loaded in full earlier in this session (still in context).
3. Reply in the user's language, at most 5 lines: which files were loaded (and which were skipped as already loaded), line count of each, rule codes now in context. No summary of the rules, no analysis.

## Use after loading

- The loaded rules apply to the rest of this session, on top of the project's own instructions. They add a lens; they do not replace the user's instructions or narrow the assistant's role to the loaded files.
- When a decision rests on a loaded rule, cite its code (e.g. RS-03).
- After a context summary (compaction) the full text may be gone: if a rule is needed and its text is no longer in context, say so and suggest `/sati-context <same argument>` again; do not quote rules from memory.
