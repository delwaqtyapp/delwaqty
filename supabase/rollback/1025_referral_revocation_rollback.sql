-- Rollback of 1025: drop the admin surface and the revoked state, and put
-- register_referral back to the 941 body.
--
-- REFERRAL_REVOKE grants are DELETED here, not left behind. Restoring the
-- vocabulary without them would leave rows naming a permission no function
-- accepts any more: inert today, and live again the moment 1025 is re-applied,
-- which would hand back a grant the owner had no way to revoke in between. A
-- rollback that leaves those rows turns the next apply into a different change
-- than the one that was tested. The cost is that re-applying does not restore
-- the grants; the owner re-grants deliberately, which is the right way round for
-- a permission over referral codes.
--
-- DROP COLUMN takes the revocation reasons with it, and the codes it un-revokes
-- start working again. Warning about that in a comment is not enough: a warning
-- is read by whoever runs the file, and the consequence is paid by whoever
-- redeems a cancelled code afterwards. So the rollback REFUSES while any code is
-- revoked, and says what the operator has to decide. Re-applying 1025 afterwards
-- does not restore which codes were cancelled, so the decision cannot be undone
-- by re-running the migration.

DO $rb1025$
DECLARE
  v_revoked integer;
BEGIN
  IF to_regclass('public.referral_codes') IS NOT NULL
     AND EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public'
                    AND table_name = 'referral_codes'
                    AND column_name = 'revoked_at') THEN
    EXECUTE 'SELECT count(*) FROM public.referral_codes WHERE revoked_at IS NOT NULL'
      INTO v_revoked;
    IF v_revoked > 0 THEN
      RAISE EXCEPTION '1025 rollback refused: % referral code(s) are revoked. Dropping the revoked state would silently re-enable them, and re-applying 1025 would not restore which ones were cancelled. Decide deliberately: keep 1025, or record code, revoked_at, revoked_by and revocation_reason somewhere durable first and accept that those codes work again.', v_revoked;
    END IF;
  END IF;
END
$rb1025$;

DROP FUNCTION IF EXISTS public.admin_revoke_referral_code(text, text);
DROP FUNCTION IF EXISTS public.admin_list_referral_codes(integer, timestamptz, text, text);

ALTER TABLE public.referral_codes
  DROP COLUMN IF EXISTS revocation_reason,
  DROP COLUMN IF EXISTS revoked_by,
  DROP COLUMN IF EXISTS revoked_at;

CREATE OR REPLACE FUNCTION public.register_referral(p_code text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_code text := upper(btrim(coalesce(p_code, '')));
  v_inviter uuid;
  v_row public.referrals%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  SELECT user_id INTO v_inviter FROM public.referral_codes WHERE code = v_code;
  IF v_inviter IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CODE_NOT_FOUND');
  END IF;
  IF v_inviter = v_uid THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SELF_REFERRAL');
  END IF;
  SELECT * INTO v_row FROM public.referrals WHERE invitee_id = v_uid;
  IF v_row.id IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'already', true, 'inviter_id', v_row.inviter_id);
  END IF;
  BEGIN
    INSERT INTO public.referrals (inviter_id, invitee_id, code)
    VALUES (v_inviter, v_uid, v_code)
    RETURNING * INTO v_row;
  EXCEPTION WHEN unique_violation THEN
    SELECT * INTO v_row FROM public.referrals WHERE invitee_id = v_uid;
    RETURN jsonb_build_object('ok', true, 'already', true, 'inviter_id', v_row.inviter_id);
  END;
  RETURN jsonb_build_object('ok', true, 'inviter_id', v_inviter);
END;
$function$;

-- The grants first: they name the permission this file is about to remove from
-- the vocabulary, so leaving them is the latent reactivation the header
-- describes.
--
-- EXCLUSIVE first, and not for the DELETE's sake. A grant made through the
-- admin panel while this file runs is inserted by a transaction that started
-- before the DELETE and commits after it: READ COMMITTED gives the DELETE the
-- snapshot it started with, so that row is not seen and survives. The runner
-- applies this file in one transaction, so a lock taken here is held until the
-- file commits, and the grant waits instead of racing. Plain reads are not
-- blocked by EXCLUSIVE - has_permission reads this table on every admin
-- request - only writes.
--
-- What the lock cannot catch is a grant statement that was already waiting for
-- it: it resumes after this file commits and inserts the row again. The re-read
-- below reports that if it commits in time. If it does not, the row is inert
-- while REFERRAL_REVOKE is out of the vocabulary, and the next apply of 1025 is
-- what would make it live - which is why the delete is re-checked rather than
-- assumed.
-- WHAT THIS FILE GUARANTEES, in the words it can actually keep: when it
-- commits, the table holds no REFERRAL_REVOKE grant as of the moment the DELETE
-- ran. It does not promise the table holds none a moment later. A transaction
-- that passed vocabulary validation before this file committed can insert one
-- after it, because a lock excludes writers that are running, not writers that
-- have not started. That row is inert while REFERRAL_REVOKE is out of the
-- vocabulary, and applying 1025 again is what would make it live. This is stated
-- rather than closed: no lock can exclude a writer that has not begun, and a
-- comment that implies otherwise is how the next person comes to trust it.
LOCK TABLE public.admin_permission_grants IN EXCLUSIVE MODE;

-- The removal is audited, the way 553 audits the grants its role change
-- clears. grant_admin_permission wrote a row when each of these was granted;
-- without a row here the log would end asserting a grant that no longer
-- exists, which is the one thing an audit trail must not do.
DO $rb1025_grants$
DECLARE
  v_removed jsonb;
  v_left integer;
BEGIN
  WITH removed AS (
    DELETE FROM public.admin_permission_grants
     WHERE permission = 'REFERRAL_REVOKE'
     RETURNING admin_id, region_id, granted_by, granted_at
  )
  SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY r.admin_id), '[]'::jsonb)
    INTO v_removed
    FROM removed r;

  IF jsonb_array_length(v_removed) > 0 THEN
    PERFORM public.write_audit(
      'REFERRAL_REVOKE_GRANTS_DELETED_1025_ROLLBACK', 'admin_permission_grants',
      'REFERRAL_REVOKE',
      jsonb_build_object(
        'removed', v_removed,
        'reason', '1025 rollback: REFERRAL_REVOKE leaves the permission vocabulary'));
  END IF;

  SELECT count(*) INTO v_left
    FROM public.admin_permission_grants WHERE permission = 'REFERRAL_REVOKE';
  IF v_left > 0 THEN
    RAISE EXCEPTION '1025 rollback: % REFERRAL_REVOKE grant(s) survived the delete, so a grant committed after the delete took its snapshot. Nothing here is committed: re-run this file once the panel is not granting.', v_left;
  END IF;
END
$rb1025_grants$;

CREATE OR REPLACE FUNCTION public._valid_permission(p_permission text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT p_permission IN (
    'ADMIN_CREATE', 'ADMIN_ASSIGN', 'ADMIN_ROLE_ASSIGN', 'ADMIN_REGION_ASSIGN',
    'ADMIN_SUPERVISOR_ASSIGN', 'ADMIN_SUSPEND',
    'MEMBER_VIEW', 'MEMBER_VIEW_LOCATION', 'MEMBER_VIEW_CHAT_HISTORY',
    'MEMBER_VIEW_COMPLAINTS', 'MEMBER_VIEW_TIMELINE', 'MEMBER_VIEW_DOCUMENTS',
    'MEMBER_MODERATE', 'MEMBER_WARN', 'MEMBER_RESTRICT', 'MEMBER_SUSPEND',
    'MEMBER_BAN', 'MEMBER_DELETE',
    'EMERGENCY_VIEW', 'EMERGENCY_AUDIO',
    'OFFER_CREATE', 'OFFER_REVIEW', 'OFFER_APPROVE', 'OFFER_PUBLISH',
    'PLATFORM_REVENUE',
    'FINANCIAL_VIEW', 'FINANCIAL_SETTLEMENT_APPROVE', 'FINANCIAL_TOPUP_APPROVE', 'FINANCIAL_WALLET_MANAGE', 'FINANCIAL_COLLECT',
    'ORDER_VIEW', 'ORDER_MANAGE', 'ORDER_DISPATCH', 'ORDER_CANCEL',
    'MERCHANT_VIEW', 'MERCHANT_APPROVE', 'MERCHANT_SUSPEND', 'MERCHANT_EDIT',
    'DRIVER_VIEW', 'DRIVER_APPROVE', 'DRIVER_VERIFY', 'DRIVER_SUSPEND',
    'ESCALATION_VIEW', 'ESCALATION_RESOLVE',
    'SETTINGS_VIEW', 'SETTINGS_EDIT',
    'AUDIT_LOG_VIEW', 'ANALYTICS_VIEW',
    'VERIFICATION_GRANT'
  );
$function$;

-- REFERRAL_REVOKE leaves the delegable allowlist with the vocabulary that
-- names it, back to the 603 body. _owner_only_permission reads this list
-- inversely, so it needs no restore of its own.
CREATE OR REPLACE FUNCTION public._delegable_permission(p_permission text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT p_permission IN (
    'MEMBER_VIEW', 'MEMBER_VIEW_COMPLAINTS', 'MEMBER_VIEW_TIMELINE',
    'MEMBER_WARN', 'MEMBER_RESTRICT', 'MEMBER_SUSPEND',
    'EMERGENCY_VIEW',
    'OFFER_CREATE', 'OFFER_REVIEW',
    'ORDER_VIEW', 'ORDER_MANAGE', 'ORDER_DISPATCH',
    'MERCHANT_VIEW', 'MERCHANT_APPROVE', 'MERCHANT_SUSPEND', 'MERCHANT_EDIT',
    'DRIVER_VIEW', 'DRIVER_APPROVE', 'DRIVER_VERIFY', 'DRIVER_SUSPEND',
    'ESCALATION_VIEW', 'ESCALATION_RESOLVE',
    'SETTINGS_VIEW', 'ANALYTICS_VIEW'
  );
$function$;
REVOKE ALL ON FUNCTION public._delegable_permission(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._delegable_permission(text) TO service_role;
