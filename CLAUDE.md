# CLAUDE.md

`AGENTS.md` and `PROJECT_CONSTITUTION.md` are this repository's rules. This file adds one rule for review sessions.

## Review guard (saves usage: never review the same file twice)

1. At session start, read `REVIEW_LOG.md` first and continue from the first file not marked `ok` or `fixed`.
2. Before opening any source file, check `.review/state.json`. If the file's current sha256 (`sha256sum <path>`) matches the stored hash, do not re-read it; use its summary in `REVIEW_LOG.md`. Only read files that are new, changed, or marked `needs-fix`.
3. After reviewing a file, append one line to `REVIEW_LOG.md` (path, one-line purpose, issues found, status `ok` / `fixed` / `needs-fix`) and update `.review/state.json` with `path`, `sha256`, `status`, `date`.
4. After fixing a file, update its hash and status at once, and commit `REVIEW_LOG.md` and `.review/state.json` in the same commit as the fix.
5. Never delete old entries. A newer line for the same path supersedes the older one.
6. Every helper agent follows the same guard and writes to the same log.

`tool/review_guard.py` does steps 2 and 3 mechanically: `python3 tool/review_guard.py todo <paths...>` prints only the files that need reading, and `python3 tool/review_guard.py mark <path> <status> "<purpose>" "<issues>"` records a review.
