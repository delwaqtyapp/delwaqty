-- 1361: the recipient-role step of the audience derivation covers every role
-- users.role may hold, so no legal role falls through to 'all'.
--
-- THE DEFECT, measured at master 3566248c66bc75607b5a9a9a3f3f7ffa2d8319a5.
-- _notification_audience_for (000_baseline.sql:2458) derives an audience in four
-- steps: an explicit payload marker, an app-owned deep link, an unambiguous type
-- list, and finally the recipient's role. Step 4 mapped seven roles: customer,
-- driver, merchant/provider and admin/owner/super_admin. users.role is NOT NULL
-- with users_role_check over twelve values (000_baseline.sql:443), so delivery,
-- country_admin, governorate_admin, center_admin and village_admin reached the
-- end of the function and were given 'all'.
--
-- WHAT 'all' MEANS, because it is more than an in-app filter. The client treats
-- an 'all' target as visible in every app context
-- (lib/shared/notifications/notification_channels.dart:210-211, :260-262),
-- where a 'driver' target shows only in the driver context; and the push worker
-- narrows its token query to app IS NULL OR app = audience whenever the
-- audience is not 'all' (supabase/functions/send-push/index.ts:152-153). So
-- 'all' is the widest reach this column has, not a neutral default, and five
-- legal roles were silently widened to it whenever steps 1-3 did not decide.
--
-- BLAST RADIUS. Exactly one live caller: _notifications_set_audience(), the
-- BEFORE INSERT trigger on public.notifications (000_baseline.sql:19476), which
-- calls this function at :2520 when the inserted audience is null or 'all'.
-- Nothing else in the applied chain calls it; the two archive files that do
-- (migrations_archive/189, 190) are not part of the chain. So this change
-- reaches the audience column at insert time and nothing else: no reader, no
-- reporting query and no backfill asks this function for an answer, and rows
-- already stored keep the audience they were inserted with.
--
-- WHAT CHANGES FOR THOSE USERS, said here because it is a narrowing rather than
-- a correction in place. A notification addressed to a user whose role is
-- delivery now carries audience 'driver' instead of 'all': it reaches their
-- driver-app tokens and their unlabelled tokens, no longer their other apps'
-- tokens. If such a user's only active token is labelled with another app,
-- send-push records the notification as failed with no_active_tokens
-- (index.ts:157-160) instead of delivering it. That is the intended outcome -
-- a delivery notice is not a customer notice - but it is a change in reach, so
-- it is written down rather than discovered later from a failed-push count.
-- The four regional admin roles narrow the same way, from 'all' to 'admin'.
--
-- THE FALLTHROUGH THAT REMAINS, stated plainly because the first cut's PR body
-- claimed more than its code did. The function still returns 'all' at the end.
-- After this file that return serves only a notification with no recipient
-- (user_id is null, so v_role is null) - the one case where 'all' is the
-- intended audience - and a role outside users_role_check, which the CHECK
-- prevents today. Every role the CHECK allows is mapped above it, and the
-- pgTAP test reads the CHECK's own value list and fails if a role is ever
-- added to the CHECK without being added to this map.
--
-- RE-CUT ON MASTER 3566248c (2026-12-14, Lane B-1794; predecessor #1794 head
-- d41cddcc, base 914e9f54). The two files that compose this function's
-- pre-image are byte-identical between the predecessor's base and this master
-- - 000_baseline.sql blob 917172e5e8d0d06325271b1cdc859fc9e64151e2 and
-- 550_definer_search_path_pg_temp.sql blob
-- 2af254aa16aa8ec663a8c73781a750dfd6232ad1 at both - and no migration in the
-- applied chain other than the baseline defines this function or 550 alters
-- it (code search over the tree at this master returns only those two plus
-- archive files), so the defect is live here exactly as the first cut
-- measured it. What the re-cut changes is the guarding, because a reviewer
-- found the first cut's guards could not do their job:
--   - the first cut's pin skipped its hash check for any body containing
--     village_admin and then replaced that body anyway, so drift carrying the
--     marker passed; its rollback guard only raised a NOTICE when the marker
--     was absent and then replaced anyway;
--   - the first cut's rollback postcheck rejected any body containing
--     'delivery', including the pre-image it had just restored, whose step 1
--     legitimately names delivery as a driver marker - the supported rollback
--     could not restore anything.
-- This file therefore pins BOTH sides by prosrc digest and installs inside
-- its own DO block, so the already-applied branch RETURNs before the EXECUTE
-- and a no-op stays a no-op; the rollback pins both sides the same way and
-- checks the recipient-role step, not a literal step 1 also carries.
--
-- THE TWO PINS. The pre-image is from the tree with `python3 tool/sqlbody.py
-- chain 000_baseline.sql 550_definer_search_path_pg_temp.sql --function
-- _notification_audience_for` at this master (550 is ALTER-only: it changes
-- configuration, not prosrc, so the chain leaves the baseline body installed).
-- The post-image is that composed body with exactly the two step-4 branches
-- widened and the step-4 comment expanded, digested on the composed text:
--   pre-image, the body this file replaces:  532d46173aa6c3b291e003f32a91c7f2 / 1927
--   post-image, the body this file installs: 74b8d3d0ef5a513c376b58efe7ee0d88 / 2791
-- WHAT THE EXECUTE FORM COSTS, so nobody is surprised by it: a body installed
-- through EXECUTE is not visible to `tool/sqlbody.py body` or `chain`, which
-- answer "no installed body" for this file. The post-image above is therefore
-- not re-derivable by running the tool on this file; it is the composed
-- pre-image with the edit applied, and the postcheck below compares the live
-- prosrc against it byte for byte, which is the measurement that counts.
-- The digest is md5 over the exact text prosrc stores and the length is a
-- character count. The first cut pinned md5(pg_get_functiondef) read from
-- production (5a56daa1834b8aa7c90f4415713da076 / 2170); a functiondef digest
-- mixes the body with the header and the SET clause, so it cannot be
-- re-derived from the tree and a reader cannot check it without production.
-- The prosrc pin names the body alone, and the header properties it used to
-- carry implicitly - SECURITY DEFINER, STABLE, the 550 search_path - are
-- asserted separately below from the catalog, where each can fail on its own.
-- 550's own recorded hash for this function (7859e17d414ad23151477ebb2214433a,
-- 550:11) is the pre-550 functiondef and describes neither side here.
--
-- THE BODY KEEPS THE HARDENED search_path. A CREATE OR REPLACE that omitted
-- SET search_path TO 'public', 'pg_temp' would undo 550 for this function - a
-- security hardening reverted by a bug fix - so the clause is in the DDL below
-- and the postcheck asserts the configured setting survived, not just the
-- text. CREATE OR REPLACE keeps the function's OID, so its grants follow it;
-- nothing is dropped and no grant is re-applied.
--
-- Numbering: 1361 is the number the predecessor #1794 carried; it is free on
-- this master (no 1361 file in supabase/migrations) and below the production
-- high-water. Merging does not apply it - application stays with the DB keeper
-- channel, which also owns any renumbering.
--
-- ROLLBACK: supabase/rollback/1361_notification_audience_role_map_rollback.sql
-- restores the pre-image body, pinned by the same two numbers in the opposite
-- order. Note what a rollback cannot do: the applier records 1361 as applied,
-- so after rolling back it will skip 1361 on the next chain run. Re-applying
-- means clearing that registry row first (or applying this file directly).
--
-- No top-level BEGIN/COMMIT here; the applier wraps the batch.

DO $guard1361$
DECLARE
  v_enc text;
  v_md5 text;
  v_len int;
  v_src text;
  v_cfg text[];
  v_secdef boolean;
  v_vol "char";
  v_bad text[] := ARRAY[]::text[];
  v_stripped text;
BEGIN
  -- length(prosrc) is a character count only on a UTF8 database; on SQL_ASCII it counts
  -- bytes. A pin checked on the wrong encoding is a pin that fails for the wrong reason.
  SELECT pg_encoding_to_char(d.encoding) INTO v_enc FROM pg_database d WHERE d.datname = current_database();
  IF v_enc IS DISTINCT FROM 'UTF8' THEN
    RAISE EXCEPTION '1361: refusing to pin _notification_audience_for on a % database; length(prosrc) is only a character count on UTF8', v_enc;
  END IF;
  -- Resolved by name and identity arguments, never by a regprocedure cast: the cast
  -- raises for a missing function before the IS NULL branch below can name it.
  SELECT md5(p.prosrc), length(p.prosrc), p.prosrc, p.proconfig, p.prosecdef, p.provolatile
    INTO v_md5, v_len, v_src, v_cfg, v_secdef, v_vol
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname = '_notification_audience_for'
     AND pg_get_function_identity_arguments(p.oid) = 'p_type text, p_deep_link text, p_data jsonb, p_user_id uuid';
  IF v_md5 IS NULL THEN
    RAISE EXCEPTION '1361: public._notification_audience_for(text,text,jsonb,uuid) does not exist; 000_baseline has not run and there is nothing to install over';
  END IF;
  -- Already this file's body: leave the block before the EXECUTE, which is the
  -- only way a no-op stays a no-op. A top-level CREATE after this block would
  -- run regardless of what the guard decided.
  IF v_md5 = '74b8d3d0ef5a513c376b58efe7ee0d88' AND v_len = 2791 THEN
    RAISE NOTICE '1361: _notification_audience_for is already this body (% characters), nothing to do', v_len;
    RETURN;
  END IF;
  IF v_md5 <> '532d46173aa6c3b291e003f32a91c7f2' OR v_len <> 1927 THEN
    RAISE EXCEPTION '1361: _notification_audience_for is % / %, expected 532d46173aa6c3b291e003f32a91c7f2 / 1927 (the chain composition at this number: the 000_baseline body, with 550 changing configuration only). Another migration has re-emitted this body since 1361 was re-cut; re-derive 1361 on the body that is now current instead of applying it blind', v_md5, v_len;
  END IF;
  -- The pre-image pin names the body; 550's hardening lives in configuration,
  -- so it is checked here on its own terms before anything is replaced. A
  -- target where 550 has not run gets a refusal naming 550, not a body whose
  -- postcheck then fails for a reason this file did not cause.
  IF NOT EXISTS (
    SELECT 1 FROM unnest(COALESCE(v_cfg, '{}'::text[])) c WHERE c LIKE 'search_path=%pg_temp%'
  ) THEN
    RAISE EXCEPTION '1361: _notification_audience_for does not carry 550''s hardened search_path (configured search_path must end in pg_temp); apply 550 first';
  END IF;
  IF NOT v_secdef OR v_vol <> 's' THEN
    RAISE EXCEPTION '1361: _notification_audience_for is not the STABLE SECURITY DEFINER function the baseline installs (secdef %, volatility %); refusing to replace a header this file was not written against', v_secdef, v_vol;
  END IF;

  EXECUTE $ddl1361$CREATE OR REPLACE FUNCTION public._notification_audience_for(p_type text, p_deep_link text, p_data jsonb, p_user_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_marker text;
  v_role text;
begin
  -- 1. explicit marker in the payload
  v_marker := lower(coalesce(
    p_data->>'target_app', p_data->>'target_role', p_data->>'audience', ''));
  if v_marker in ('customer','client','user') then return 'customer'; end if;
  if v_marker in ('driver','delivery','courier') then return 'driver'; end if;
  if v_marker in ('provider','merchant','vendor','partner') then return 'provider'; end if;
  if v_marker in ('admin','owner','super_admin','operational') then return 'admin'; end if;
  if v_marker in ('all','broadcast') then return 'all'; end if;

  -- 2. app-owned deep-link prefixes
  if p_deep_link is not null then
    if p_deep_link like '/admin%' then return 'admin'; end if;
    if p_deep_link like '/driver%' then return 'driver'; end if;
    if p_deep_link like '/provider%' or p_deep_link like '/merchant-dashboard%' then
      return 'provider';
    end if;
  end if;

  -- 3. unambiguous types. NOTE: 'appeal' is deliberately NOT here - the same
  -- type is used for admin-bound submissions AND member-bound receipts and
  -- decisions, so it must fall through to recipient-role derivation.
  if p_type in ('admin_management','approval',
                'emergency_alert','complaint_escalated','complaint_assigned',
                'chat_assigned','chat_escalated','topup_request_pending') then
    return 'admin';
  end if;
  if p_type in ('provider_profile','providerProfile') then
    return 'provider';
  end if;
  if p_type in ('promotion','reward') then
    return 'customer';
  end if;

  -- 4. recipient role. Every value users_role_check allows
  -- (000_baseline.sql:443) is mapped here on purpose: the twelve legal roles
  -- resolve to a named audience, and none of them reaches the return below.
  -- 1361 added the five that used to fall through - delivery and the four
  -- regional admin roles - because falling through returns 'all', and 'all'
  -- is the widest reach this column has: every app context in the client,
  -- and no token filter in send-push. The return below now serves only a
  -- notification with no recipient (user_id is null, so v_role is null) -
  -- the one case where 'all' is the intended audience - and a role outside
  -- the CHECK, which the CHECK prevents today; if the CHECK ever widens,
  -- this map and the 1361 test widen with it or the test fails.
  select role into v_role from public.users where id = p_user_id;
  if v_role = 'customer' then return 'customer'; end if;
  if v_role in ('driver','delivery') then return 'driver'; end if;
  if v_role in ('merchant','provider') then return 'provider'; end if;
  if v_role in ('admin','owner','super_admin','country_admin','governorate_admin','center_admin','village_admin') then return 'admin'; end if;

  return 'all';
end;
$function$$ddl1361$;

  -- Post-check: the body this file installed, read from the live function
  -- rather than assumed. RAISE, never ASSERT: an applier can switch
  -- plpgsql.check_asserts off.
  SELECT md5(p.prosrc), length(p.prosrc), p.prosrc, p.proconfig, p.prosecdef, p.provolatile
    INTO v_md5, v_len, v_src, v_cfg, v_secdef, v_vol
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname = '_notification_audience_for'
     AND pg_get_function_identity_arguments(p.oid) = 'p_type text, p_deep_link text, p_data jsonb, p_user_id uuid';
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1361 post-check: _notification_audience_for is missing after this file installed it';
  END IF;
  IF v_md5 <> '74b8d3d0ef5a513c376b58efe7ee0d88' OR v_len <> 2791 THEN
    v_bad := v_bad || format('the installed body is %s / %s, not 74b8d3d0ef5a513c376b58efe7ee0d88 / 2791', v_md5, v_len);
  END IF;
  -- The five roles this migration exists for, checked on the body with its
  -- comments stripped: the header comment names all five, and a check that
  -- greps raw text would pass on the comment alone if the branches were lost.
  v_stripped := regexp_replace(v_src, '--[^\n]*', '', 'g');
  IF position($p$if v_role in ('driver','delivery') then return 'driver'; end if;$p$ IN v_stripped) = 0 THEN
    v_bad := v_bad || 'the delivery -> driver branch is not in the installed body; delivery recipients fall through to all again';
  END IF;
  IF position($p$'country_admin','governorate_admin','center_admin','village_admin'$p$ IN v_stripped) = 0 THEN
    v_bad := v_bad || 'the four regional admin roles are not in the installed body; they fall through to all again';
  END IF;
  -- And the check has to be able to fail: the same predicates on a body with
  -- the new branches removed must find nothing.
  IF position($p$if v_role in ('driver','delivery') then return 'driver'; end if;$p$
                IN replace(v_stripped, $p$'driver','delivery'$p$, $p$'driver'$p$)) <> 0 THEN
    v_bad := v_bad || 'the delivery-branch check does not discriminate: it matched a body with the branch narrowed back to driver alone';
  END IF;
  -- The lines the pre-image had and this file must not have dropped while
  -- re-emitting: steps 1-3 and the remaining step-4 branches.
  IF position($p$if v_marker in ('driver','delivery','courier') then return 'driver'; end if;$p$ IN v_src) = 0 THEN
    v_bad := v_bad || 'the step-1 payload marker for driver is gone; the re-emit lost a line it did not mean to touch';
  END IF;
  IF position($p$if p_type in ('promotion','reward') then$p$ IN v_src) = 0 THEN
    v_bad := v_bad || 'the step-3 promotion/reward branch is gone; the re-emit lost a line it did not mean to touch';
  END IF;
  IF position($p$select role into v_role from public.users where id = p_user_id;$p$ IN v_src) = 0 THEN
    v_bad := v_bad || 'the recipient-role lookup is gone; step 4 would decide on a null role for everyone';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM unnest(COALESCE(v_cfg, '{}'::text[])) c WHERE c LIKE 'search_path=%pg_temp%'
  ) THEN
    v_bad := v_bad || 'the configured search_path no longer ends in pg_temp; 550''s hardening must survive this file';
  END IF;
  IF NOT v_secdef THEN
    v_bad := v_bad || 'the function is no longer SECURITY DEFINER';
  END IF;
  IF v_vol <> 's' THEN
    v_bad := v_bad || format('the function volatility is %s, not STABLE (s)', v_vol);
  END IF;
  IF array_length(v_bad, 1) IS NOT NULL THEN
    RAISE EXCEPTION '1361 post-check: % problem(s), all of them: %', array_length(v_bad, 1), array_to_string(v_bad, ' | ');
  END IF;
  RAISE NOTICE '1361: installed _notification_audience_for % / %, all twelve users.role values mapped', v_md5, v_len;
END
$guard1361$;
