# CLAUDE.md

`AGENTS.md` and `PROJECT_CONSTITUTION.md` are the project rules; read them first. This file adds
the one protocol that AGENTS.md does not cover.

## Review Guard (حارس حفظ المراجعة) — MANDATORY for every review session

A full-platform review is far bigger than one session's budget. The Review Guard is the memory
that makes it resumable: **nothing that was read is ever lost, and nothing is read twice unless
its content changed.**

### Files

| File | Role | Rule |
|------|------|------|
| `.review/state.json` | Machine memory: one record per reviewed file — git blob sha of the content that was read, verdict (`ok` / `fixed` / `issue` / `skipped`), date, HEAD, note. | Written **only** by `tool/review_guard.py`. Never hand-edit, never delete, never reset, never resolve a merge conflict by taking one side — merge both sides' records. |
| `REVIEW_LOG.md` | Human journal, append-only. Every `mark` appends one batch entry. | Never rewrite or delete past entries. Add prose summaries under a batch if useful. |
| `tool/review_guard.py` | The only writer of both files. | — |

### How "already reviewed" is decided

A file is **done** only while its current git blob equals the blob recorded at review time. If the
file changes afterwards (by anyone), it becomes **stale** and returns to the queue automatically.
This is a content identity (R16: compare content hashes, not commit shas), so it survives rebases,
replays and merges.

### Protocol (every session, every file)

1. **Start:** `python3 tool/review_guard.py status --by-dir` — see what is done, stale, pending.
   Do **not** re-read a file whose state is `done`. Read `REVIEW_LOG.md` tail for open `issue`s.
2. **Pick work:** `python3 tool/review_guard.py next -n 40 --prefix lib/core/` (stale files are
   listed first-class, marked `STALE`).
3. **Review** the file(s). Fix what is wrong (following AGENTS.md: root cause first, no
   hardcoded patches, tests for fixes).
4. **Record immediately after each file or small batch** — before reading the next batch:
   - `python3 tool/review_guard.py mark ok <paths> --batch "<title>"`
   - `python3 tool/review_guard.py mark fixed <paths> --note "<what was fixed>"` (run it **after**
     the fix, so the recorded blob is the fixed content)
   - `python3 tool/review_guard.py mark issue <path> --note "<defect + why not fixed>"`
   - `python3 tool/review_guard.py mark skipped <paths> --note "<why: generated/binary/vendored>"`
5. **Persist:** commit `.review/state.json` + `REVIEW_LOG.md` together with the fixes and push
   at least every ~25 files and always before the session ends. An unpushed review is a lost
   review: the container is ephemeral.
6. **Never** mark a file you did not actually read. `ok` means "read and verified", not "probably
   fine".

### Review order (highest value first)

1. `lib/core`, `lib/services`, `lib/data`, `lib/domain`, `lib/shared` (shared foundations)
2. `lib/features/**` per app (customer, driver, provider/merchant, admin), then `lib/<app>/main.dart`
3. `supabase/functions`, then the newest `supabase/migrations` (money paths first)
4. `pos/`, `tool/`, `.github/workflows`
5. `test/**` and `supabase/tests/**` alongside the code they cover
6. Docs, platform folders (`android`, `ios`, …): skim; binaries/generated → `skipped`
