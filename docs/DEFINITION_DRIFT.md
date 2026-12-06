# Definition drift

`CREATE OR REPLACE` resets every attribute the new statement does not state, so a re-declaration silently rewrites things nobody looked at.

Every mechanism below is a way this schema changes a function or policy definition without a file that names the object, and every one of them was found by a test pin that had been quarantined as "stale" for weeks.

## 1. A later migration re-declares the object from a body that came from somewhere else

`424_hardening_test.sql` pinned `public.pos_create_sale` to the 693 body. `945_pos_sale_idempotent_race_lock.sql` rebuilt the function - new advisory lock before the replay lookup, plus a `unique_violation` handler - so the pin was two migrations behind a body it never saw. The file that changes the definition is not the file the test names.

The pin now carries 945's `pg_get_functiondef` md5 (`7ee1fa5ad1a857ffc1ea9090219e11a9`, `prosrc` `ffef6bf2...`, which is 945's own postcheck constant) alongside the older ones, so a database that has not applied 945 still passes.

## 2. A later migration changes an attribute that `pg_get_functiondef` includes, without touching the body

`473_whatsapp_otp_request_limits.sql` rewrote `request_whatsapp_otp`; `550` later added `SET search_path = public, pg_temp` to the same function and did not touch the body. `pg_get_functiondef` renders the `SET` clause, `prosrc` does not, so the two hashes disagree and a `prosrc` pin cannot see the change at all.

## 3. A comment that mentions the removed identifier

`443_whatsapp_otp_number_rebased_test.sql` asserted `position('support_phone' in prosrc) = 0`, meaning "the support_phone fallback is gone". 473's own comment explaining that the fallback had been removed contains the word `support_phone`, so the string came back and the assertion failed on a comment rather than on a fallback. A text check over `prosrc` reads comments as code. The assertion now strips `--` comments before matching.

## 4. A pin that never carried the re-declaration (425)

`425_driver_locations_post_delivery_test.sql` compared `driver_locations_select` against a target expression, and 449 later re-declared that policy - replacing the merchant branch

    o.merchant_id IN (SELECT merchants.id WHERE merchants.owner_user_id = auth.uid())

with `_owns_merchant_row(o.merchant_id)`, because 556 revoked SELECT on `merchants.owner_user_id` from authenticated. The test's target still carried the subquery: the file did not mention `_owns_merchant_row` anywhere, while production's `pg_get_expr` for the same policy does.

So this is mechanism 1 again, one layer out - the re-declaration was never picked up by the pin - and not a fourth species. It was diagnosed by reading the file against production's measured policy text, after a run that printed only the tail of the assertion message made it look like a mismatch nobody could explain.

## 5. A rollback DROPs a function another file still calls (a different species)

The four above all rewrite a definition. This one removes one, and nothing stops it.

`655`'s rollback ran `DROP FUNCTION public.admin_has_row_permission(text, uuid, uuid)` and it succeeded. `965`'s setter still called that function. PostgreSQL does not record a PL/pgSQL body's dependency on another function - `pg_proc.prosrc` is text, so the drop has nothing to check against - and the break is invisible until the first real admin action fails at runtime.

The pattern now in `655`'s rollback, and the one every function-dropping rollback in this tree should follow:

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

`964` does it right: it reads `pg_get_functiondef(v_oid)` and replaces anchors in **that** text, so the body it writes is the function as it exists in the database at apply time, not a copy of somebody else's migration.

A pasted body is a snapshot of whenever it was copied, so every later change to that function is silently reverted by the paste. That is what happened to `_mwallet_post`: a rewrite built from 533's original text dropped 749's grace snapshot, broke a merged test, and made the rollback restore the wrong body. `pg_get_functiondef` plus anchor replacement means the migration carries the change it intends and nothing else.

**A guard on a pasted body must be an md5 of the full pre-image, not a resemblance test.** A three-substring check accepted the wrong body. A `LIKE '%p_expected_total numeric DEFAULT%'` against an argument list is the same species of check and fails the same way. Both are in the tree today and both are being replaced.

## A note on the quarantine entries themselves

A quarantine entry that names the cause is a drain waiting to happen: "legacy writer still accessible to the driver role" says what is wrong, so the migration that closes that hole turns the file green and the drain is a one-line delete. An entry that says "known failure" says only that somebody stopped looking, so the next person rebuilds the investigation from scratch. Write the cause, not the verdict.

## Conclusions

- **Pin to `pg_get_functiondef`, not `prosrc`.** It is the only one of the two that sees mechanism 2.
- **Assert behaviour where behaviour is the contract.** `551_lookup_email_revoke_anon_test.sql` now asserts that the lookup functions are `service_role`-only by executing them as each role, rather than by reading a grant table or a body.
- **Say which gate a red died at.** `424` died at 691's `CASHIER_LICENSE_REQUIRED`, before reaching the replay lookup it tests; `orders_rides_lockdown_regression.sql` died at the commission_rules seed after 556 revoked INSERT there, before reaching the rides block it was rewritten for. A test that fails at an earlier gate than the one it tests looks exactly like a test that fails.
- **Quarantine is a live canary, not an off switch.** Quarantined files still execute on every build; the job tolerates their failure and goes red when one starts passing. A quarantined file's assertion in a red log is expected, and a quarantined file that stops failing is the signal to delete its line and lower `QUARANTINE_CEILING` in the same commit.
