# DB-APPLY SHADOW — Verification Notes (704 / 726 / 744)

**Shadow on duty since:** 2026-12-05 ~08:43 EET (task received 08:43 EET; first note within deadline)
**Master verified live:** `45c8c582` (commit 2026-12-05 00:58:19Z, "#609 744 hierarchy appointment grants")
**Prod DB state (per handover):** max migration **676** applied; 704 / 726 / 744 merged but **unapplied**
**Prod ref:** `bttnlkmwhorjamzemwda` (demo data only)
**Method:** all checks live via `~/workspace/custom-connectors/custom.github/bin/gh.py` (GitHub API only — no clone). I do NOT merge, publish, apply DB changes, or message the owner.

---

## 1. Independent file verification (live from master 45c8c582)

| Migration | File | Lines | Bytes | Blob sha | md5 of file as fetched |
|---|---|---|---|---|---|
| 704 | `supabase/migrations/704_product_selling_units.sql` | 310 | 15,990 | `8204eeef…` | `4e71b585abeb0178d0fda88c5a42d097` |
| 726 | `supabase/migrations/726_demo_shop_removal.sql` | 397 | 23,695 | `ce54b9ea…` | `71721d412e522add0799cc5bcacd8bd9` |
| 744 | `supabase/migrations/744_admin_appointment_grants.sql` | 416 | 20,545 | `5019f891…` | `ed417d71f47be867484fb601572d59c3` |
| 676 (reference, already live) | `supabase/migrations/676_offer_approval_exec.sql` | 166 | 7,495 | `5b7b33d5…` | `070c58bb5b8e5c7eba8ee6d5276e6ae4` |

**Lint rule (from migration 470): PASS for all three** — no top-level `BEGIN` / `COMMIT` in any file (checked after stripping `--` comments and dollar-quoted blocks). The applier wraps each file in its own transaction.

**Merge state (live):** all three PRs closed + merged —
- #610 (704, head `28504026`, merged 2026-12-05 00:09:35Z)
- #571 (726, head `e6da56c8`, merged 2026-12-05 00:34:37Z)
- #609 (744, head `3f122349`, merged 2026-12-05 00:58:19Z)

**Rollback + pgTAP test files exist on master for all three:**
`supabase/rollback/{704,726,744}_*_rollback.sql`, `supabase/tests/{704,726,744}_*_test.sql`

---

## 2. Per-migration findings

### 704 — product selling units (apply FIRST)
- `CREATE TABLE IF NOT EXISTS product_selling_units` + columns on `products` (`base_unit_kind`, `min_money_amount`, `stock_grams`), view `products_public` recreated, RPC `get_my_product_units(uuid)`, RLS + policies, grants (anon/authenticated SELECT only where intended).
- Ends with a **471 pin re-pin** (`cashier_policy_pins` upsert for `products`) + a postcheck `DO $$ ASSERT NOT EXISTS (SELECT 1 FROM cashier_policy_pin_drift())`. If the pin insert is wrong the migration itself aborts — good.
- No "already applied" notice; re-runnable via `IF NOT EXISTS` / `ON CONFLICT` guards.
- No cross-dependency on 726/744 found.

### 726 — demo-shop removal tool (apply SECOND)
- Adds `merchants.is_demo`, `merchants.is_demo_hidden`; recreates `merchants_public` (hidden demo shops invisible); 4 RPCs: `admin_set_merchant_demo`, `admin_hide_demo_merchant`, `admin_restore_demo_merchant`, `admin_purge_demo_merchant`; ends with a self-verify `DO $verify726$` block (raises if any object missing or view lacks the hide term).
- **⚠️ FLAG FOR THE LEAD — drift gate:** the view gate aborts unless prod `merchants_public` matches the **pinned 673 shape** (22 cols incl. `busy_until` + `fulfillment_type`) or already contains `is_demo_hidden`. The file itself states: *"Live prod viewdef could NOT be re-measured at build time (no DB access); the shape is taken from 673 on the #571 branch."* The lead **must measure the live prod viewdef before applying**; if it drifted, ABORT and re-pin with the migrations keeper — do not force.
- The many `DELETE FROM …` statements (lines ~218–325) live **inside** `admin_purge_demo_merchant` only — they do NOT run at apply time. Safe.
- Grants: the 4 RPCs are `authenticated`-executable; owner-only enforcement is inside the functions (verify at live-check time).

### 744 — admin appointment grants (apply THIRD)
- A0 precondition gate: aborts if any function it patches/reads is missing (`grant_admin_permission`, `_delegable_permission`, `_owner_only_permission`, `_region_within`, `_is_owner_uid`, `_is_active_admin_uid`, `_valid_permission`) or any table it reads is missing; NOTICE (not abort) if no owner account exists — H4 backfill skips itself.
- Creates `admin_appointment_grants` (RLS forced on), owner-only `grant_appointment_right` / `revoke_appointment_right`, anchor-patches `_admin_exec_create` and `grant_admin_permission` (R1 + G4 carve-out for the 5 DT-07 finance codes; `PLATFORM_REVENUE` stays owner-only). Each anchor patch checks "exactly once" and postchecks; re-runs `RETURN -- already applied`.
- Backfill: existing explicit delegable-code holders get matching appointment-grant rows (granted_by = owner).

**Apply order: 704 → 726 → 744** (ascending numbers; no cross-migration dependency found; 726's gate is on the 673 merchants shape, unaffected by 704 which touches products only).

---

## 3. Apply pattern to verify against (676 pattern)

Per `~/workspace/delwaqty-exhaustive/apply-runbook-674-675.md` and the 676 live apply:
1. Dashboard (Supabase SQL editor, GitHub sign-in) — **one transaction per migration**: `BEGIN;` + whole file + ledger `INSERT` + `COMMIT;`. Files carry no top-level `BEGIN/COMMIT` by design.
2. Confirm the ledger table's columns live before writing the INSERT (expected Supabase-CLI shape: `version text`, `statements text[]`, `name text`) — adapt, never guess.
3. Self-guarding gates `RAISE EXCEPTION` on drift → whole transaction (incl. ledger row) rolls back. **An abort means STOP and report — never force, never re-run blindly.**
4. Live verification after each apply (objects exist, functions executable as expected, ledger row present, max version advances 676 → 704 → 726 → 744).
5. md5 check: the pasted file content must match the md5s in §1 above before running.

---

## 4. Lead-pack verification status

- **Lead apply pack: NOT YET SEEN.** `~/workspace/delwaqty-db-apply/` did not exist when I started duty; I created it for this shadow note only. No lead files exist anywhere in the workspace yet (searched `*apply*` — only older 674/675 runbooks and unrelated scripts).
- Nothing to verify yet. When the lead posts a pack I will check: file md5s vs §1, transaction wrap + ledger INSERT shape, per-migration pre-checks (esp. the 726 live viewdef measurement), and the live-verification queries — and record PASS/FAIL here.
- **Takeover readiness:** if the lead goes quiet, I take over as DB-apply lead instantly using §1–§3 above (files verified, order fixed, pattern documented). I still cannot apply anything myself — the apply needs the DB password holder (owner / DB keeper) in the dashboard; takeover means owning the pack, the checks, and the verification, and handing the exact SQL + steps to the holder.

---

## 5. Open items / risks

1. 726 live `merchants_public` viewdef unmeasured — lead must measure before apply (see §2/726).
2. 744 H4 backfill: if prod has no `role='owner'` user row, backfill skips with NOTICE — confirm whether that is expected on prod (owner account exists in the app, so expect a backfill; a skip NOTICE would need explaining).
3. 704's 471 pin re-pin assumes `_cashier_policy_set_md5('products')` exists live — it is from migration 471, long applied, but the lead's live verification should confirm the postcheck passed (it is inside the migration, so a failure aborts the transaction visibly).
4. After all three: prod max must read **744**; verify each migration's objects (704 table + RPC, 726 columns/RPCs/view, 744 table + RPCs) before declaring done.

*Shadow note v1 — 2026-12-05 ~08:55 EET. Next update: when the lead's pack appears, or on takeover.*

---

## 6. Lead-pack verification — shadow v2 (2026-12-05 ~09:00 EET)

**Lead pack seen:** `~/workspace/delwaqty-db-apply/APPLY_PACK_726_704_744.md` (13,052 bytes, prepared ~08:50 EET by the lead). All checks below re-run live against master `45c8c582` via `gh.py` — nothing taken from the pack on trust.

### 6a. Content verification — PASS

| Check | Lead pack claims | Shadow live re-check | Result |
|---|---|---|---|
| Master head | `45c8c582` | `45c8c5822d5f5ce51af79505a753f0b53a94871f` | ✅ match |
| 704 md5 / blob / lines | md5 `4e71b585…`, blob `8204eeef…`, 310 lines | md5 `4e71b585abeb0178d0fda88c5a42d097`, blob `8204eeef`, 310 lines, 15,990 bytes | ✅ match |
| 726 md5 / blob / lines | md5 `71721d41…`, blob `ce54b9ea…`, 397 lines | md5 `71721d412e522add0799cc5bcacd8bd9`, blob `ce54b9ea`, 397 lines, 23,695 bytes | ✅ match |
| 744 md5 / blob / lines | md5 `ed417d71…`, blob `5019f891…`, 416 lines | md5 `ed417d71f47be867484fb601572d59c3`, blob `5019f891`, 416 lines, 20,545 bytes | ✅ match |
| 676 reference md5 | — | `070c58bb5b8e5c7eba8ee6d5276e6ae4` (unchanged) | ✅ match |
| Lint (no top-level BEGIN/COMMIT/ROLLBACK/START TRANSACTION) | PASS all three | PASS all three (comments + dollar-quoted blocks stripped first) | ✅ match |
| Banned numbers (694–697, 699, 701–703, #513) | none of the three banned | none banned; 704 L10 comment "patch set claims 676-703 (unmerged); 704/705 avoid a collision with it" confirmed verbatim — comment only | ✅ match |
| PR states + merge commits | #610 merged `35724078`, #571 merged `f03ac958`, #609 merged `45c8c582` | #610 closed/merged `35724078…` 00:09:35Z; #571 closed/merged `f03ac958…` 00:34:37Z; #609 closed/merged `45c8c582…` 00:58:19Z | ✅ match |
| Rollback + pgTAP files exist on master | 704 rb 59 / test 203; 726 rb 34 / test 323; 744 rb 209 / test 571 | All six files present; live counts 58 / 202 / 33 / 322 / 208 / 570 | ⚠️ trivial counting artifact only (see note) |
| 749 excluded | PR #611 open, head `eb9d3ed` | #611 still open/unmerged — exclusion correct — but head has MOVED to `33209b88`; pack's head sha is stale | ⚠️ stale sha, no effect on the pack |

**Rollback/test line-count note:** all six files end with a trailing newline; live newline counts are 58/202/33/322/208/570 while the pack says 59/203/34/323/209/571 — a consistent +1, i.e. the lead counted lines with a split-based method. Content verified present; not a real discrepancy.

### 6b. Verification-query cross-check — PASS

Every RPC signature in the pack's §4b queries was checked against the actual file text:

- **V1 (704):** `get_my_product_units(p_product_id uuid)` in file → `to_regprocedure('public.get_my_product_units(uuid)')` resolves. ✅ `cashier_policy_pin_drift()` post-check is redundant with the in-file ASSERT but harmless. ✅
- **V2 (726):** `admin_set_merchant_demo(p_merchant_id uuid, p_is_demo boolean)`, `admin_hide_demo_merchant(p_merchant_id uuid)`, `admin_restore_demo_merchant(p_merchant_id uuid)`, `admin_purge_demo_merchant(p_merchant_id uuid, p_confirm_name text)` — all four signatures match the pack's V2 exactly. ✅ V2's `pg_get_viewdef(...) LIKE '%is_demo_hidden%'` is a sound post-apply check. ✅
- **V3 (744):** `grant_appointment_right(p_admin_id uuid, p_permission text, p_region_id uuid DEFAULT NULL)` and `revoke_appointment_right(...)` — pack's `(uuid,text,uuid)` forms resolve. ✅ Markers `/* 744 R3/R4 */`, `/* 744 R1 */`, `/* 744 R5/R6 */`, `/* 744 G4 */` each present 3× in the file; anchor signatures in-file are exactly `public._admin_exec_create(uuid,uuid,uuid,uuid,text)` and `public.grant_admin_permission(uuid,text,uuid)` as V3 uses. ✅

### 6c. Ledger INSERT provenance — PASS

Pack cites `supabase/migrations_archive/212_schema_migrations_backfill.sql` for the ledger shape. Verified live: file exists on master (217 lines) and line 4 reads `INSERT INTO supabase_migrations.schema_migrations (version, name, statements)`. The pack's `INSERT INTO supabase_migrations.schema_migrations (version, name, statements) VALUES ('704_product_selling_units', 'product_selling_units', NULL)` matches that table/column shape; `version` = full file stem follows the 212 convention. ✅

### 6d. FINDING A — ledger INSERT sits OUTSIDE the transaction (deviates from the 676 pattern) ⚠️

The pack's §4 runbook wraps the file in `BEGIN; … COMMIT;` (step 1) and only then inserts the ledger row "in the SAME session" (step 3) — i.e. the INSERT is **not** inside the transaction. The documented 676 pattern (§3 of this note, from `apply-runbook-674-675.md`) is **one transaction per migration: `BEGIN;` + file + ledger `INSERT` + `COMMIT;`**. Consequence of the deviation: if the INSERT fails (duplicate version, wrong table, dropped session between steps), the migration is already committed but unrecorded — ledger and DB diverge, and the next V0 check would misread the state. **Recommendation: move the ledger INSERT inside the same transaction, before `COMMIT;`, exactly as 676 did.** The pack should be corrected by the lead before the applier runs it; at minimum the applier must confirm the INSERT succeeded before moving to the next migration. Severity: medium — recoverable, but the pack should not silently deviate from the proven pattern.

### 6e. FINDING B — 726 live viewdef measurement STILL NOT in the pack (open flag, unchanged) ⚠️

The pack's pre-start checks are only: owner's word + V0 ledger max. **There is no pre-apply step to measure the live prod `merchants_public` viewdef.** The 726 file still admits it (L69–70: "Live prod viewdef could NOT be re-measured at build time (no DB access); the shape is taken from 673 on the #571 branch") and its in-file gate (L79 `RAISE EXCEPTION '726 abort: merchants_public drifted from the pinned 673 shape…'`) is the only protection — it fires at apply time, after the applier has started. The shadow flag from §2/726 stands: **the lead must measure the live viewdef before applying; if drifted, abort and re-pin with the migrations keeper — never force.** The pack should gain an explicit pre-apply measurement step (run `pg_get_viewdef('public.merchants_public')` in the SQL Editor first and compare against the pinned 673 shape: 22 cols incl. `busy_until` + `fulfillment_type`). Until that measurement exists, 726 is NOT cleared to apply — the in-file gate is a safety net, not a substitute for measuring first.

### 6f. Verdict on the pack

- **Pack content: VERIFIED** — files, hashes, lint, PR states, rollback/test presence, verification-query signatures, and ledger-table provenance all check out live against master `45c8c582`.
- **Two items to resolve before the applier runs it:** (A) ledger INSERT placement — correct to inside-the-transaction per the 676 pattern; (B) 726 pre-apply live viewdef measurement — add the step, measure, and only then apply.
- **Apply order 704 → 726 → 744 confirmed again; 749 correctly excluded** (PR #611 still open/unmerged; pack's `#611` head sha `eb9d3ed` is stale — now `33209b88` — no effect on this pack).
- **Still NOT applied:** nothing in this pack has been applied; owner's word to apply has not come (pack itself gates on it). Prod max remains 676 per handoff (not re-verified live — no DB access by design).
- **Takeover readiness:** unchanged — if the lead goes quiet I take over the pack, the checks, and the verification using §1–§3 + §6 above. I still cannot apply anything myself; the apply needs the DB password holder in the dashboard.

*Shadow note v2 — 2026-12-05 ~09:00 EET. Next update: when the lead corrects Finding A / posts the 726 viewdef measurement, or on takeover. Shadow remains on duty until released.*

---

## 7. Cycle verification — shadow v3 (2026-12-05 ~09:40 EET)

Re-ran the full pack verification live against the CURRENT master head (not the pack's stale reference) via `gh.py`. Nothing taken from the pack or from v2 on trust.

### 7a. Master moved — pack files unaffected

- **Master head is now `b19ade92d530469eb0df5b699e13fee0c0ca9a80`** (2026-12-05 07:27:44Z, "Structural fix: one file per ADR under docs/adr/; freeze DECISION_LOG.md (ADR-173)"). Parent chain: `b19ade92` ← `18e31fef` (07:11:39Z, same ADR-173 message) ← `45c8c582`. The two new commits touch `docs/adr/` only.
- **Pack's master reference `45c8c582` is now stale** — informational only. All three migration files verified at `b19ade92` below: **byte-identical to v2** (same md5, lines, bytes, blob shas). The pack content is unaffected by the master move; the lead should update the pack's head reference at its next edit, but nothing in the pack is wrong because of it.

### 7b. File verification at `b19ade92` — PASS

| Migration | md5 (match v2) | Lines | Bytes | Blob sha | Lint (corrected) |
|---|---|---|---|---|---|
| 704 | `4e71b585abeb0178d0fda88c5a42d097` ✅ | 310 ✅ | 15,990 ✅ | `8204eeef` ✅ | PASS |
| 726 | `71721d412e522add0799cc5bcacd8bd9` ✅ | 397 ✅ | 23,695 ✅ | `ce54b9ea` ✅ | PASS |
| 744 | `ed417d71f47be867484fb601572d59c3` ✅ | 416 ✅ | 20,545 ✅ | `5019f891` ✅ | PASS |
| 676 (ref) | `070c58bb5b8e5c7eba8ee6d5276e6ae4` ✅ | 166 ✅ | 7,495 ✅ | `5b7b33d5` ✅ | PASS |

- **Lint method note:** my first script in this cycle flagged `BEGIN` at 704:286 and 726:92/118/145/172 — a **script bug**, not a file problem: its dollar-quote stripper did not handle the empty `$$` tag, so PL/pgSQL function-body `BEGIN`s (inside `AS $$ … $$`) were counted. Re-ran with a corrected stripper (handles `$$` and `$tag$`, preserves line numbers): **zero top-level `BEGIN`/`COMMIT`/`ROLLBACK`/`START TRANSACTION` in all three files — lint PASS, same as v2.** Lesson recorded for future cycles: always use the `$$`-aware stripper (`/tmp/shadow_verify.py` needs that fix if reused).
- Rollback + pgTAP files still present at the new head, same blobs as v2: 704 rb 58 / test 202; 726 rb 33 / test 322; 744 rb 208 / test 570 (newline counts; the pack's +1 split-count note from v2 still applies).
- 212 backfill provenance re-confirmed: line 4 still `INSERT INTO supabase_migrations.schema_migrations (version, name, statements)`, 217 lines.

### 7c. Signatures / markers re-checked — PASS

- **726:** all four RPC definitions confirmed in-file (multi-line definitions — an exact single-line string match fails on the newline, verified by grep instead): `admin_set_merchant_demo(p_merchant_id uuid, p_is_demo boolean)`, `admin_hide_demo_merchant(p_merchant_id uuid)`, `admin_restore_demo_merchant(p_merchant_id uuid)`, `admin_purge_demo_merchant(p_merchant_id uuid, p_confirm_name text)` — types match the pack's V2 `to_regprocedure` forms exactly. The 726 viewdef note ("Live prod viewdef could NOT be re-measured…", L69–70) is still in the file.
- **744:** markers `/* 744 R3/R4 */`, `/* 744 R1 */`, `/* 744 R5/R6 */`, `/* 744 G4 */` each present 3×; anchor signatures `public._admin_exec_create(uuid,uuid,uuid,uuid,text)` and `public.grant_admin_permission(uuid,text,uuid)` present. `grant_appointment_right` is defined as `(p_admin_id uuid, p_permission text, p_region_id uuid DEFAULT NULL::uuid)` — the pack's `(uuid,text,uuid)` regprocedure form still resolves (defaults don't change arg types). ✅
- **704:** `get_my_product_units(uuid)` + pin-drift ASSERT present; L10 "patch set claims 676-703" comment unchanged.

### 7d. PR states — PASS, one head moved

- #610 closed/merged `35724078`, #571 closed/merged `f03ac958`, #609 closed/merged `45c8c582` — unchanged.
- **#611 (749) still open/unmerged — exclusion still correct — but head moved again:** `eb9d3ed` (pack) → `33209b88` (v2) → **`464ef871` (2026-12-05 07:07:57Z)**. Pack's head sha is now two revisions stale; no effect on this pack, but the lead should refresh it when next editing the pack.

### 7e. Lead pack status — UNCHANGED; Findings A + B still open

- Lead pack `APPLY_PACK_726_704_744.md` md5 `a0dfe9de640d00d404ffd3eed3effcb7`, mtime 2026-12-05 06:47 UTC — **identical to v2; the lead has not edited it** in the ~50 min since v2.
- **Finding A (ledger INSERT outside the transaction) — STILL OPEN.** Pack §4 still inserts the ledger row after `COMMIT`. No correction posted.
- **Finding B (726 live viewdef measurement) — STILL OPEN.** No pre-apply measurement step added; no measurement posted. 726 is still NOT cleared to apply.
- **No takeover trigger:** lead posted the pack ~08:50 EET, ~50 min ago — well under the 2h quiet threshold in work hours. Shadow stays in verification role.

### 7f. Verdict

- Pack content **VERIFIED again at the new master head** — files, hashes, lint, PR states, rollback/test presence, verification-query signatures, ledger provenance all check out live.
- **Nothing applied:** no repo signal of an apply (no new migration files, no ledger evidence visible via GitHub); prod max remains 676 per handoff (not re-verifiable live — no DB access by design). Owner's word to apply has not come.
- **Blockers before any handoff/apply, unchanged:** (A) move the ledger INSERT inside the transaction; (B) measure the live prod `merchants_public` viewdef and add the step to the pack.

*Shadow note v3 — 2026-12-05 ~09:40 EET. Next cycle: ~10:40 EET. Shadow remains on duty until released.*
