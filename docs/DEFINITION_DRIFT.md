# Definition drift

`CREATE OR REPLACE` resets every attribute the new statement does not state, so a re-declaration silently rewrites things nobody looked at.

Two things it does keep: the function's **owner** and its **privileges**. The object identity does not change, so `GRANT EXECUTE` survives a re-declaration and a rewrite does not quietly un-grant a role. Everything else in the header - `SECURITY DEFINER`, `SET search_path`, `STABLE`, `STRICT`, `COST`, `ROWS` - is gone unless the new statement says it again.

Every mechanism below is a way this schema changes a function or policy definition without a file that names the object, and every one of them was found by a test pin that had been quarantined as "stale" for weeks.

## 1. A later migration re-declares the object from a body that came from somewhere else

`424_hardening_test.sql` pinned `public.pos_create_sale` to the 693 body. `945_pos_sale_idempotent_race_lock.sql` rebuilt the function - new advisory lock before the replay lookup, plus a `unique_violation` handler - so the pin was two migrations behind a body it never saw. The file that changes the definition is not the file the test names.

The fix is in review, not in `master`: #924 adds 945's `pg_get_functiondef` md5 (`7ee1fa5ad1a857ffc1ea9090219e11a9`, `prosrc` `ffef6bf2...`, which is 945's own postcheck constant) alongside the older ones, so a database that has not applied 945 still passes. Until that merges, the pin does not carry it and CI still quarantines the file for the stale pin.

## 2. A later migration changes an attribute that `pg_get_functiondef` includes, without touching the body

`473_whatsapp_otp_request_limits.sql` rewrote `request_whatsapp_otp`; `550` later added `SET search_path = public, pg_temp` to the same function and did not touch the body. `pg_get_functiondef` renders the `SET` clause, `prosrc` does not, so the two hashes disagree and a `prosrc` pin cannot see the change at all.

**And an attribute change can be the whole migration, which is how a security fix goes missing.** `840_search_path_hardening.sql` contains no `CREATE` statement at all: it is four `ALTER FUNCTION ... SET search_path TO 'public', 'pg_temp'` statements, deliberately attribute-only so the bodies stay exactly as they were, for `_finalize_order_cancel`, `_wallet_credit`, `deliveries_view_update` and `verify_whatsapp_otp`. Nothing later in the tree restores `pg_temp` to those four - `_wallet_credit`'s newest body is 601's and its header still reads `SET search_path TO 'public'` - and production does not carry the hardening either. So the file is both unapplied and invisible to every search that looks for a function body: a scan for `CREATE OR REPLACE FUNCTION` over the migration tree finds nothing here, because the object it changes is named in the statement's verb, not in a body. Any inventory of what a database lacks has to read `ALTER FUNCTION` and `ALTER TABLE` as well, or this file reads as absent while it is the one security fix in the set.

## 3. A comment that mentions the removed identifier

`443_whatsapp_otp_number_rebased_test.sql` asserted `position('support_phone' in prosrc) = 0`, meaning "the support_phone fallback is gone". 473's own comment explaining that the fallback had been removed contains the word `support_phone`, so the string came back and the assertion failed on a comment rather than on a fallback. A text check over `prosrc` reads comments as code. The assertion has to strip `--` comments before matching, and on `master` it does not: it still searches `prosrc` directly, so it can still fail on 473's comment. That change is in review (#924); until it merges the file stays quarantined for the reason in this section.

## 4. A pin that never carried the re-declaration (425)

`425_driver_locations_post_delivery_test.sql` compared `driver_locations_select` against a target expression, and 449 later re-declared that policy - replacing the merchant branch

    o.merchant_id IN (SELECT merchants.id WHERE merchants.owner_user_id = auth.uid())

with `_owns_merchant_row(o.merchant_id)`, because 556 revoked SELECT on the whole `merchants` table from authenticated and the subquery then failed for every merchant. The test's target still carried the subquery: the file did not mention `_owns_merchant_row` anywhere, while production's `pg_get_expr` for the same policy does.

So this is mechanism 1 again, one layer out - the re-declaration was never picked up by the pin - and not a fourth species. The rewrite is in review (#924); on `master` the target still carries the subquery. It was diagnosed by reading the file against production's measured policy text, after a run that printed only the tail of the assertion message made it look like a mismatch nobody could explain.

## 5. A rollback DROPs a function another file still calls (a different species)

The four above all rewrite a definition. This one removes one, and nothing stops it.

`655`'s rollback (`supabase/rollback/655_row_permission_requires_unscoped_grant_rollback.sql`) rewrites the ten bodies 655 itself changed, restoring `admin_has_permission` in each anchor it knows, and then ends with `DROP FUNCTION IF EXISTS public.admin_has_row_permission(text, uuid, uuid)`. It never asks `pg_proc` whether anything else still names the function. PostgreSQL does not record a PL/pgSQL body's dependency on another function - `pg_proc.prosrc` is text, so the drop has nothing to check against - so a body outside that list of ten survives the drop and breaks at runtime, on the first admin action that reaches it.

The check below is therefore **required for every function-dropping rollback and is not yet in 655's**: the list of ten is a list of the callers somebody remembered.

    SELECT p.oid::regprocedure
      FROM pg_proc p
     WHERE p.prosrc ILIKE '%' || <dropped function name> || '%';

If any body still names the function, the rollback refuses and lists the callers, naming the file that has to run first.

**`prosrc` is text, so a dependency check by name is the only check available - and it reads comments as code.** That is mechanism 3 seen from the other side: the same property that makes a text pin fragile makes a text dependency check the only option there is. Expect both false negatives (a call built by dynamic SQL is not in the body as a name) and false positives (a comment mentioning the name).

## 6. A test that copies a definition verbatim copies the schema it was written against

Distinct from a stale pin. A pin is a hash of somebody else's definition; a copied guard is a second copy of it, and it carries that definition's assumptions into the test.

Section A of `425_driver_locations_post_delivery_test.sql` is the guard block from `425_driver_locations_post_delivery_privacy.sql`, copied verbatim. The file declares `c_pre` and `c_target` **six times** - once in the outer block and again inside each guard test's own `DECLARE` - and every one of them, plus every `CREATE POLICY ... USING (...)` in the drift tests, still carried the pre-449 merchant subquery. Pinning only the outer target would have moved the failure one line down: the copied guard compares the live policy against its own copy of the pre-state, so with 449 applied its drift check raises, and A1 reports "guard raised on target state" - a different symptom from the same cause.

The two fail differently and are fixed differently. A stale pin needs a new hash. A copied guard needs the whole file rewritten against the current schema, because the test is not merely stale, it is asserting an older one.

**A fix that moves the failure is not a fix.** You know you have fixed it when the failure stops, not when the message changes.

## The constructive half: how to change a function another migration has already changed

**Patch the live definition. Never paste a body.**

`941_invite_code_referral.sql` does it right: it reads `pg_get_functiondef(v_oid)` (line 389) and replaces anchors in **that** text, so the body it writes is the function as it exists in the database at apply time, not a copy of somebody else's migration.

A pasted body is a snapshot of whenever it was copied, so every later change to that function is silently reverted by the paste. That is what happened to `_mwallet_post`: a rewrite built from 533's original text dropped 749's grace snapshot, broke a merged test, and made the rollback restore the wrong body. `pg_get_functiondef` plus anchor replacement means the migration carries the change it intends and nothing else - **provided the replacement refuses to run unless each anchor occurs exactly once**. `replace()` is global: an anchor that appears twice is rewritten twice, and reading the live definition does not prevent that. 941 counts the occurrences of every anchor before it replaces any of them and raises when the count is not one (lines 394-400), and 876 does the same for the body it patches ("anchor not found exactly once"). An anchor count is the cheapest assertion in this document and the one most worth copying.

**A guard on a pasted body must be an md5 of the full pre-image, not a resemblance test.** A three-substring check accepted the wrong body. A `LIKE '%p_expected_total numeric DEFAULT%'` against an argument list is the same species of check and fails the same way. Both are in the tree today and both are being replaced.

## 6. A pin whose constant matches no database at all (1013's rollback)

`supabase/rollback/1013_payout_debit_on_paid_rollback.sql` redefined `public.resolve_topup_receivers()` behind a guard that refused to continue unless `md5(p.prosrc)` equalled `821033b331e0b4a3e1f29f8b84f360e6`. No database has that body. Production and staging both carry `290c8ba2a8cdc8f166b7cb5778b4c182` (1734 bytes), and the two agree byte for byte. Running the rollback verbatim on staging aborted at

    P0001: 610 aborted: resolve_topup_receivers body is not the baseline version - re-pin

and changed nothing. The rollback could not run on any database that exists, in either environment, and the file shipped that way.

The constant was not stale. It was never a body. The lane's extractor copied everything up to the first `$function$;` after each `CREATE`, and 610's `admin_list_payout_requests` ends with `END $$;` rather than `$function$;`. The extraction therefore ran past the end of that function and swallowed the next section of 610 - that function's own guard and its pinned hash - into a rollback for a different migration. It is why the abort message says "610 aborted" inside a file that is not 610.

This is mechanism 1 with the sign reversed. There, a pin pointed at a body that existed once and had since moved. Here the pin points at a body that never existed anywhere, so no database can satisfy it and the check can only ever fail. From the failure message the two are indistinguishable, and that is the part worth recording: "re-pin" reads like a stale value to refresh, when the value may have been fabricated by the tool that produced the file.

**The cheapest check, before reading anything else in a rollback or a patch:** run it against a database that is at the migration, and compare every `md5(prosrc)` guard constant in the file with the live value on both staging and production. A constant that appears in neither is a defect in the file, not in the database. In 1013's case the two environments agreeing made the answer immediate; where they disagree, the file has to say which one it targets.

**The shape to keep** is 1013's other guard, which pins no text at all:

    IF to_regprocedure('public._merchant_payout_cap(uuid)') IS NULL THEN
      RAISE EXCEPTION '1013 rollback: _merchant_payout_cap is missing; this database is not at 1013';

It asserts that an object the migration created exists. That is true or false against the live catalog, it cannot rot, and it cannot be fabricated by an extractor.

**What the fix was:** Part 2 of the rollback was deleted rather than re-pinned, because 1013 does not modify `resolve_topup_receivers` at all. A rollback should restore what its migration changed and nothing else; a section that restores a function the migration never touched is where an extraction error hides without anyone noticing it.

## A note on the quarantine entries themselves

A quarantine entry that names the cause is a drain waiting to happen: "legacy writer still accessible to the driver role" says what is wrong, so the migration that closes that hole turns the file green and the drain is a one-line delete. An entry that says "known failure" says only that somebody stopped looking, so the next person rebuilds the investigation from scratch. Write the cause, not the verdict.

## Conclusions

- **A rollback restores only what its migration changed, and every md5 guard in it must equal the live value on the database it will run against.** A constant that matches no database is a fabricated pin, not a stale one (mechanism 6), and a guard that asserts an object exists cannot be fabricated at all.
- **Pin to `pg_get_functiondef`, not `prosrc`.** It is the only one of the two that sees mechanism 2.
- **Assert behaviour where behaviour is the contract.** `551_lookup_email_revoke_anon_test.sql` should assert that the lookup functions are `service_role`-only by executing them as each role, rather than by reading a grant table or a body. It does not: it uses `has_function_privilege` and expects `authenticated` to keep `lookup_email_by_phone`, which 609 revoked (`REVOKE EXECUTE ... FROM PUBLIC, anon, authenticated`, then granted to `service_role` only). That expectation is why the file is quarantined, and the rewrite is in review (#924).
- **Say which gate a red died at.** `424` died at 691's `CASHIER_LICENSE_REQUIRED`, before reaching the replay lookup it tests; `orders_rides_lockdown_regression.sql` died on `INSERT INTO public.rides` as `authenticated`, which 430 revoked (`REVOKE INSERT ON public.rides FROM anon, authenticated`), before reaching the rides block it was rewritten for. A test that fails at an earlier gate than the one it tests looks exactly like a test that fails.
- **Quarantine is a live canary, not an off switch - when the database job runs.** Quarantined files execute whenever that job does; it is skipped when `changes.outputs.db` is `false` (`ci.yml`, the job's `if:`), so a documentation-only build executes none of them. The `supabase/tests/quarantine/` directory is outside test discovery altogether (`find supabase/tests -name '*.sql' -not -path 'supabase/tests/quarantine/*'`), so a file moved there is not a quarantined canary at all - it is a file nobody runs. When the job does run, it tolerates a quarantined failure and goes red when one starts passing. A quarantined file's assertion in a red log is expected, and a quarantined file that stops failing is the signal to delete its line and lower `QUARANTINE_CEILING` in the same commit.
