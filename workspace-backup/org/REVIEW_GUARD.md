# Review Guard — Charter + Checklist (فريق حارس المراجعة)

**Created:** 2026-12-04 14:47 EET, owner order (voice, Egyptian Arabic).
**Gate spec version:** v3 — charter updated 2026-12-04 18:10 EET (proactive Guard-B mode per LESSON-004 rule 2 + LESSON-007 v2: PASS expires on any master move touching a PR file; VOID entries in the log; merge-time scripted re-check; numbers from NUMBER_REGISTRY.md; definitions binding). Division of labor (one poller + gate agents only) added 2026-12-04 18:34 EET. **Amendment 2026-12-04 19:23 EET (D-85): CI-as-evidence carve-out for module-registered pages (Gate 1 check 5).**
**Owner:** the main agent (Zizo). **Team:** the Review Guard agent (standing; see below) — a gate, not a builder.

## Why this team exists

The same failure kept repeating all day 2026-12-04: a PR earns its 3 GOs (code + security + UI), then the head moves or a numbering conflict voids the GOs, and the whole review + CI cycle is wasted and redone. It happened with #554 (re-anchored twice), #597 (twice), #602 (ADR-141 collision with #559's ADR-141), #607 (ci.yml conflict after opening dirty), and the money-chain heads (690, 693 — fixes moved the head, GOs void). The owner ordered (14:47 EET): nobody had taken a decision to appoint anyone for this, and the team never learned from its mistake. From now on the guard runs BEFORE the waste happens.

## Mission

Stop GO-waste at the two moments it can still be stopped: **before a PR opens** (numbers wrong) and **before a merge** (head ≠ GO sha, or master moved under it). No PR opens and no merge happens in any track (money, gaps, selling, design, batching) without the guard's PASS.

## Definitions (binding — do not reinterpret)

- **Re-anchor** = merge current master into the branch (merge commit, hand resolution of DECISION_LOG.md / ci.yml conflicts) and verify live that GitHub reports mergeable=true AND base == current master. File replacement or upload-on-top is NOT a re-anchor. A re-anchor is complete only when GitHub says mergeable=true; content diffs alone prove nothing.
- **Upload-on-top** = replacing file contents on the existing branch head via website/API WITHOUT moving the base. Never call it a re-anchor.
- **Narrow re-confirmation** = re-review of ONLY the listed files/blobs on the new head, with the file list written in the trio brief. If the brief lists no files, the trio is a FULL trio.
- **Head-freeze** = no commits to a PR after its third GO. A head move after 3/3 GO voids all three GOs automatically; no coordinator may waive this.
- **Mergeable** = GitHub `mergeable: true` on a live read. `mergeable_state` "unstable" (CI running) is mergeable; "dirty" is not. Never write "clean" unless the live read says so.

## Gate 1 — Pre-UPLOAD (before any PR opens)

Run on LIVE GitHub via `~/workspace/custom-connectors/custom.github/bin/gh.py` — never from files, never from memory. Check the rate limit first (`GET /rate_limit`); a 403 is a hard stop, no retries until reset.

0. **Numbers reserved?** Every ADR and migration number in the package appears as RESERVED to this PR in `~/workspace/delwaqty-org/NUMBER_REGISTRY.md`. A number free on live master but reserved to another track is a FAIL.
1. **ADR number free?** Check `NUMBER_REGISTRY.md` first (above). Then verify live: max ADR heading in `docs/DECISION_LOG.md` on master AND any `docs/adr/ADR-<N>.md` file (DT-11 transition: new ADRs go in `docs/adr/` as bare-number files; the log is frozen at 146). The new ADR must be max + 1 AND unreserved. If the number is taken or reserved to another track → assign the next free one BEFORE the upload.
2. **Migration number(s) free?** `GET /repos/delwaqtyapp/delwaqty/contents/supabase/migrations?ref=master`, list the numbers. Every new migration number must be absent from live master AND from `~/workspace/delwaqty-org/NUMBER_REGISTRY.md` (the single reservation record — next unclaimed 744 as of 18:10 EET; re-verify at gate time, never trust this line). If taken → assign the next free one BEFORE the upload. Never 694–697, 699, 701–703 (unapproved intermediates), never 698/700, 704/705 (taken).
3. **ci.yml anchor lines verified?** The test-line anchor the package names must exist verbatim at the expected place on live master (fetch the file at the base sha and match the anchor text exactly once). Wrong anchor → STOP, do not upload.
4. **Base is current master?** `GET /repos/delwaqtyapp/delwaqty/branches/master` → head sha. The branch base must equal it. A stale base → re-anchor FIRST, then upload. (Checked live immediately before Gate 1, trio, and merge — LESSON-007 v2 (iv). At merge time a stale base is tolerated only if the PR is mergeable clean AND check 4 is clean — see `MERGE_PRECHECK.md`.)
5. **Local pre-check green?** The changed files pass the local pre-check (`~/workspace/delwaqty-org/LOCAL_PRECHECK.md`): `dart format` clean + `flutter analyze` clean + the affected unit tests pass, all on the EXACT head bytes in a scratch project (fetch via gh.py, no clone). pgTAP stays CI-only (no Postgres on this VM) — the pre-check never claims DB coverage, and its result NEVER replaces GitHub's check. A pre-check failure blocks the upload like any other FAIL.

**D-85 carve-out (owner decision 19:23 EET):** for a page whose dependency closure genuinely exceeds the pre-check's 150-file cap because the page is module-registered (the money-fix page: closure ~235 files), Gate 1 ACCEPTS green CI on the exact head bytes as evidence for the closure-dependent checks (`flutter analyze` + affected unit tests). The non-closure checks still run locally (`dart format` clean, ARBs valid JSON, ci.yml valid YAML). pgTAP stays CI-only. Scope: ONLY pages whose closure genuinely exceeds the cap; it does NOT waive the pre-check for ordinary pages, and it does NOT waive green CI, 3 GOs, or Gate 2. The heavier-check method (whole closure fetched threaded + scoped analyze + affected tests, demonstrated on #595) remains the alternative where CI-as-evidence is not sufficient.

**Result:** PASS (with the verified numbers + base sha recorded) or FAIL (with the taken number and the next free one). A FAIL blocks the upload — the coordinator fixes the numbers, then calls the guard again.

## Gate 2 — Pre-MERGE (before any merge)

Run on LIVE GitHub via `gh.py`, on the exact head about to merge.

1. **Head sha == GO sha?** `GET /repos/delwaqtyapp/delwaqty/pulls/<N>` → `head.sha` must equal the sha all three GOs (code, security, UI) are recorded on. Any difference → STOP. GOs are COMMENTED reviews (`UI GO` / `SECURITY GO` / `CODE GO` in the body) by delwaqtyapp on the exact head — GitHub refuses self-approval (HTTP 422, token owner authored the PR), so no APPROVED reviews exist on these PRs; COMMENTED GO counts.
2. **Mergeable?** `mergeable` must be `true`. `false` / `dirty` → STOP, re-anchor first.
3. **CI green on that exact head?** `GET /repos/delwaqtyapp/delwaqty/commits/<head>/check-runs` → every required check success or skipped, zero failures. Any failure or still-running → STOP, wait or fix.
4. **No newer master commit touching the PR's files since the GOs?** `GET /repos/delwaqtyapp/delwaqty/pulls/<N>/files` (the PR's file list) + `GET /repos/delwaqtyapp/delwaqty/commits?sha=master&since=<time of the last GO>` — if any master commit since the GOs touches a file in the PR → STOP, re-anchor + narrow re-confirmation first. (A master move that touches NONE of the PR's files is safe; the guard says so explicitly in the PASS.)

**Result:** PASS (all four green, with evidence) or FAIL (which check, what moved, what to do). A FAIL blocks the merge — the merge-watcher does NOT merge on a FAIL, it re-anchors / re-reviews instead.

## VOID — a PASS dies in writing, immediately (LESSON-011, 2026-12-04)

A PASS is a snapshot. The moment a master move touches any file in a
PASSed PR, check 4 fails and the PASS is VOID — in fact from the move's
time. Guard-B must make it void IN WRITING within minutes:
1. Append a VOID entry to `REVIEW_GUARD_LOG.md` for that PR + head. (The
   17:10 EET #523 void was stamped as a PR comment only — the log still
   showed a live PASS, and the merger had no written void to see.)
2. Stamp the VOID as a PR comment as well (belt and braces).
3. Set the PR's verdict to VOID in `gate_state.json` (machine mirror of
   the log; the log stays canonical).
A PR comment alone is NOT the record; the gate log is. While any live PASS
exists, Guard-B polls every 5 minutes (not 15) and re-checks check 4 for
ALL live PASSes every cycle — not only newly merge-ready heads. A cycle
with zero verdicts still records which PASSes were re-checked and still
stand (heartbeat). Guard-B's loop never completes after one cycle: the
first watch's second poll (due ~16:10 EET) never ran, and the gap was only
caught by another sweep.

**Merge-time re-check (mandatory, LESSON-007 addendum rule 1):** the merging agent runs `python3 ~/workspace/delwaqty-org/gate2_recheck.py <PR> <head> <go_sha>` in its own session immediately before the merge click and pastes the full output into the merge instruction. It re-runs all four checks live and prints `RECHECK PASS` or `RECHECK FAIL <check>`. A merge click without a `RECHECK PASS` printed in the same session is a gate breach. Mergeable + CI alone is never a re-check. A Guard-B written void is a courtesy notice, not the enforcement point; the merge-time read is.

**Sha tripwire (DT-14, 18:05 EET):** every merge instruction cites the PASS base sha and the current master sha side by side; if they differ, the PASS is dead — do not merge. **Dual-key:** the merge coordinator recomputes check 4 live (`gate2_recheck.py`) AND Merge Quality W2 independently re-runs check 4 on every merge — either key failing blocks the merge. A PASS void in fact is void even before it is void in writing.

**Authority:** a FAIL from either guard voids a PASS from the other. A PASS is valid only while NO guard has a newer FAIL on that head. When the guards disagree, the FAIL stands and the merge coordinator requests a fresh joint verdict — it never picks a side.

## How to call the guard

Every coordinator calls the guard through the main agent (send the guard agent a gate request). The request must carry: gate type (pre-upload / pre-merge), PR number (if any), branch, head sha, the 3 GO shas + GO time (pre-merge), the ADR number(s) + migration number(s) + ci.yml anchor (pre-upload), and the local pre-check evidence (pre-upload). The guard answers PASS or FAIL with the evidence and logs it. **The guard's word is final on the gate — a coordinator never overrides a FAIL.** Guard-A is on-demand with a 10-minute response timeout — if no verdict lands within 10 minutes of the request, the request auto-routes to Guard-B (via the main agent). Every verdict and VOID is written to `gate_state.json` (machine state) and to `REVIEW_GUARD_LOG.md` (human record) in the same action.

**Ordering (LESSON-002, 2026-12-04): request the Guard PASS FIRST and wait for it.** No merge instruction, merge-watch trigger, or merge action is sent to any coordinator or watcher until the PASS for that exact head is in the gate log. #603 merged 3 minutes before its gate request arrived because the merge instruction went out first — the instruction must wait for the PASS, never the other way round.

**Merge-time re-check (LESSON-007 addendum + DT-14):** the Guard PASS
in the log is NOT enough at merge time. The merge coordinator runs
`~/workspace/delwaqty-org/gate2_recheck.py <PR> <head> <go_sha>` on the
live head immediately before merging (all four Gate 2 checks, live) and
pastes the RECHECK PASS output in the merge record. No RECHECK PASS, no
merge — even with a PASS in the log. The same four checks are shared with
Merge Quality W2 (`w2_watch.py`), so guard, merger, and verifier can never
disagree on check 4. See `MERGE_PRECHECK.md` and
`HANDOFF_REANCHOR_TO_MERGE.md`.

## Proactive mode (Guard-B)

Guard-B polls the merge-ready set every 15 minutes and the master sha every 2 minutes, runs Gate 2 on every PR the moment it becomes merge-ready (3 GOs + green CI), stamps PASS/FAIL on the PR, and voids PASSes in writing (log + `gate_state.json`) the moment a master move touches a PR file. Guard-B is a standing loop with a heartbeat in `GUARD_B_HEARTBEAT.md`; a missed heartbeat (no cycle within 20 minutes) is escalated to the HR team the same day. Guard-B writes `QUEUE_SNAPSHOT.json` every cycle (master sha, polled_at, per-PR head / mergeable / CI / GOs / guard verdict) — every other watcher reads the snapshot and does zero GitHub reads for queue state.

## Division of labor — one poller + gate agents only (2026-12-04 18:34 EET)

One standing poller (Guard-B) + fresh gate agents spawned per request by the main agent. The poller stands down on a PR once a gate agent takes it:
- A verdict (PASS/FAIL/VOID) in the log for a PR's CURRENT head (by any guard) means the poller does nothing for that PR — no verdict, no comment stamp, no re-verification — until the head moves. The comment stamp belongs to the verdict's author. (2026-12-04 18:13 EET: a fresh Gate-2 agent wrote the #597 PASS while the poller independently gathered the same evidence; the poller skipped the duplicate verdict but stamped the comment — that split authorship is now forbidden.)
- The poller re-checks the log immediately before STARTING evidence-gathering for each PR in a cycle, not only before writing. Evidence gathered for a PR that gains a verdict mid-cycle is discarded.
- The poller's VOID duty is unaffected: voiding a PASS in writing (log + `gate_state.json` + PR comment) remains the poller's job even when a gate agent wrote the PASS.
- Fresh gate agents never write to `GUARD_B_HEARTBEAT.md` or `QUEUE_SNAPSHOT.json` — those are the poller's files.
- When the main agent spawns a fresh gate agent for a PR, it notifies the poller (subagent.send) that the PR is claimed, so the poller stands down immediately rather than discovering it at the next log re-read.

## Gate log

`~/workspace/delwaqty-org/REVIEW_GUARD_LOG.md` — append-only. Every gate decision, dated, with PR, head, PASS/FAIL and the evidence. The log is the proof the gate ran; a merge with no PASS in the log is a gate breach and the lessons team records it the same day.

**VOID entries:** when any master move touches a file in a PASSed PR, Guard-B appends a VOID entry to this log within minutes of the move — heading `## <time> EET — GATE 2 #<N> — **VOID** (master <sha> touches <file>)`, naming the voiding commit. A VOID entry retires the PASS for that PR + head; the PASS heading stays as history but is no longer live. VOIDs are written to this log, never only as a PR comment. Guard-B detects master moves by polling the master sha every 2 minutes (1 API call) between full cycles; a full 15-minute cycle never gates a void. Every verdict and VOID is also written to `gate_state.json` in the same action — watchers and the merger read `gate_state.json`; the log is the audit trail, not the parser input.

## What the guard NEVER does

- Never merges, opens a PR, edits code, applies a DB change, moves money, or touches a branch. It checks and stops; execution belongs to the tracks.
- Never verifies from files, from memory, or from a stale master head. Live GitHub only, fresh at gate time.
- Never passes a gate on ASSUMED state. Unverified = FAIL.
- Never uses a clone or processes clone contents (website-only / API-read-only rule, owner decision 2026-12-04 12:13 EET).
- Never writes passwords, secrets, keys, or tokens anywhere.

## Standing facts the guard enforces

- Owner: Abqarino (عبقرينو, with ع). Arabic (Egyptian) always to the owner; simple words, no jargon.
- Gates: green CI + 3 GOs by head sha before any merge; publish only on the owner's word; DB apply only by whoever holds the DB password, with security approval + green CI.
- Head-freeze: no commits to a PR holding 3/3 GO; renumber BEFORE review, never after.
- Never merge: 694–697, 699, 701–703, #513 (694). #498: never enable Pages or run its publish workflow without the owner.
- Website-only route. No clone processing, ever, unless the owner explicitly reopens it.
- The saved DB password from 2026-12-04 12:40 EET is WRONG — never use it. Apply order is 674 THEN 675.

---

## One-page checklist (copy into every gate request)

**Pre-upload — all six must be YES:**
- [ ] Numbers appear as RESERVED to this PR in NUMBER_REGISTRY.md (check 0)
- [ ] ADR number verified FREE on live master + docs/adr/ + registry (max ADR read from the master file, new = max + 1)
- [ ] Every migration number verified FREE on live master + registry (next free re-checked at gate time)
- [ ] ci.yml anchor lines matched verbatim exactly once at the expected place
- [ ] Branch base == current master head sha (read live, not from a file)
- [ ] Local pre-check green on the exact head bytes (format + analyze + affected tests; pgTAP stays CI-only)

**Pre-merge — all four must be YES:**
- [ ] PR head sha == the sha of all 3 GOs (code + security + UI)
- [ ] mergeable == true (not dirty)
- [ ] CI green on that exact head (zero failures, none still running)
- [ ] No master commit since the GOs touches any file in the PR
- [ ] Merge-time re-check: `gate2_recheck.py <PR> <head> <go_sha>` printed RECHECK PASS in the merger's session (paste the output into the merge instruction)

**Any NO → STOP. Fix, re-anchor, or re-review — do not merge, do not upload.**
