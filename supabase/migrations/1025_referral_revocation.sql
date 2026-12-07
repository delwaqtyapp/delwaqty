-- 1025: referral codes can be revoked by an admin, and a referral is for new
-- customers only.
--
-- The owner decided on 2026-12-07 that referral code revocation is ADMIN ONLY:
-- the inviter cannot revoke and neither can the invitee. Revoking must never
-- claw back a reward already paid, because that money moved on a promise the
-- platform made, so a revocation stops new redemptions and leaves every
-- already-used free delivery alone. And a referral code is for new customers
-- only, which was not enforced anywhere until this migration.
--
-- What this adds:
--   * referral_codes.revoked_at / revoked_by / revocation_reason. There was no
--     state to revoke before: the table is (user_id, code, created_at).
--   * REFERRAL_REVOKE in the permission vocabulary, and on the delegable
--     allowlist so it is not owner-only: the owner's line is money leaving the
--     platform, and a revocation moves no money. A supervisor can delegate
--     this one.
--   * register_referral refuses a revoked code with CODE_REVOKED, and refuses a
--     customer who has ever ordered or whose account is older than 7 days with
--     NOT_A_NEW_CUSTOMER. Both conditions must hold: no orders AND a young
--     account.
--   * admin_list_referral_codes and admin_revoke_referral_code, gated on
--     REFERRAL_REVOKE (the owner passes has_permission automatically).
--
-- A revocation is final: there is no restore RPC, so an accidental revoke needs
-- a new code rather than an undo. That is deliberate, and the panel's
-- confirmation says so.
--
-- Apply order: none. No dependency on other open PRs.
-- Rollback: supabase/rollback/1025_referral_revocation_rollback.sql

-- ─── the revoked state ────────────────────────────────────────────────────
ALTER TABLE public.referral_codes
  ADD COLUMN IF NOT EXISTS revoked_at timestamptz,
  ADD COLUMN IF NOT EXISTS revoked_by uuid,
  ADD COLUMN IF NOT EXISTS revocation_reason text;

COMMENT ON COLUMN public.referral_codes.revoked_at IS
  '1025: set when an admin revokes the code. Non-NULL refuses new redemptions; it never touches referral_free_deliveries.';

-- ─── the permission ───────────────────────────────────────────────────────
-- Re-emitted whole because the vocabulary is an IN list, not a table.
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
    'VERIFICATION_GRANT',
    -- 1025: revoking a referral code. Deliberately NOT owner-only: the owner's
    -- line is money leaving the platform, and a revocation moves no money.
    'REFERRAL_REVOKE'
  );
$function$;

-- ...and it has to be on the delegable allowlist too. _owner_only_permission
-- is the INVERSE of this list (603), so a code the vocabulary accepts but this
-- list omits is owner-only, which is the opposite of the decision. Leaving it
-- off would also make the code impossible to grant to a supervisor at all.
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
    'SETTINGS_VIEW', 'ANALYTICS_VIEW',
    -- 1025: revocation is delegable, on purpose. See above.
    'REFERRAL_REVOKE'
  );
$function$;
REVOKE ALL ON FUNCTION public._delegable_permission(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._delegable_permission(text) TO service_role;

CREATE OR REPLACE FUNCTION public.register_referral(p_code text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_code text := upper(btrim(coalesce(p_code, '')));
  v_inviter uuid;
  v_revoked timestamptz; -- 1025
  v_created timestamptz; -- 1025
  v_orders integer;      -- 1025
  v_row public.referrals%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- 1025: FOR SHARE, so a registration and a revocation serialize. A
  -- registration that committed first stays valid; nothing attaches to the
  -- code after the revocation commits. A plain SELECT would read past the
  -- admin's FOR UPDATE and insert a referral onto a revoked code.
  SELECT user_id, revoked_at INTO v_inviter, v_revoked
    FROM public.referral_codes WHERE code = v_code FOR SHARE;
  IF v_inviter IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CODE_NOT_FOUND');
  END IF;
  -- 1025: a revoked code stops new redemptions here and nowhere else. Rewards
  -- already paid stay paid: referral_free_deliveries is not touched by a
  -- revocation, because that money moved on a promise the platform made.
  IF v_revoked IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CODE_REVOKED');
  END IF;
  IF v_inviter = v_uid THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SELF_REFERRAL');
  END IF;
  SELECT * INTO v_row FROM public.referrals WHERE invitee_id = v_uid;
  IF v_row.id IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'already', true, 'inviter_id', v_row.inviter_id);
  END IF;
  -- 1025: a referral is for a new customer, and the decision is both
  -- conditions, not either: no orders at all at invited_at, AND an account no
  -- older than 7 days. A customer who signed up last week and has not ordered
  -- passes the order test and fails the age test, which is the intent: a code
  -- handed to somebody who signed up last week and is about to order anyway is
  -- a discount, not a referral.
  SELECT created_at INTO v_created FROM public.users WHERE id = v_uid;
  SELECT count(*) INTO v_orders FROM public.orders WHERE user_id = v_uid;
  IF v_orders > 0
     OR v_created IS NULL
     OR v_created < now() - interval '7 days' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_NEW_CUSTOMER');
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

-- ─── the admin surface ────────────────────────────────────────────────────
-- Both RPCs are region-scoped, and the scope is applied per row: a code belongs
-- to the inviter, so the region that decides authority is the inviter's,
-- resolved the same way the payout queue resolves a merchant's. An inviter with
-- no resolvable region is NOT treated as "every region" - their code is shown to
-- the platform owner and to nobody else, and the response says how many are
-- hidden for that reason, so a scoped admin reads a number instead of a silently
-- short list.
--
-- Paging is keyset on (created_at, code) descending - unique together because
-- code is unique - with an exact code lookup beside it. Without that an admin
-- could only ever reach the newest 200 codes, and revocation is final, so an
-- abused older code would be unreachable from the panel.
DROP FUNCTION IF EXISTS public.admin_list_referral_codes(integer);

CREATE OR REPLACE FUNCTION public.admin_list_referral_codes(
  p_limit integer DEFAULT 50,
  p_before_created_at timestamptz DEFAULT NULL,
  p_before_code text DEFAULT NULL,
  p_code text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  v_actor uuid := auth.uid();
  v_is_owner boolean;
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 200);
  v_lookup text := nullif(upper(btrim(coalesce(p_code, ''))), '');
  v_cursor_code text := nullif(upper(btrim(coalesce(p_before_code, ''))), '');
  v_rows jsonb;
  v_more boolean;
  v_hidden integer := 0;
  v_next_created timestamptz;
  v_next_code text;
BEGIN
  IF v_actor IS NULL OR NOT public.has_permission('REFERRAL_REVOKE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  v_is_owner := public._is_owner_uid(v_actor);

  WITH scoped AS (
    SELECT c.code, c.user_id, c.created_at, c.revoked_at, c.revocation_reason,
           public._member_region_id(c.user_id) AS inviter_region
      FROM public.referral_codes c
  ), visible AS (
    -- THIS PREDICATE IS THE ONLY ACCESS CONTROL ON THE LIST.
    -- This function is SECURITY DEFINER, and referral_codes has no FORCE ROW
    -- LEVEL SECURITY, so the table's referral_codes_own policy is bypassed
    -- inside it: nothing below this WHERE catches a widened condition. If you
    -- are changing it, the pgTAP case "the out-of-region admin saw a code
    -- outside their region" is the thing that fails when it is wrong.
    -- Do NOT add FORCE ROW LEVEL SECURITY to referral_codes as a second line:
    -- it would apply the own-row policy inside every SECURITY DEFINER function
    -- that reads this table, including register_referral, and break paths a
    -- long way from here. The predicate plus its test is the guard, by design.
    SELECT s.* FROM scoped s
     WHERE v_is_owner
        OR (s.inviter_region IS NOT NULL
            AND public._region_in_scope(v_actor, s.inviter_region))
  ), page AS (
    SELECT v.* FROM visible v
     WHERE (v_lookup IS NULL OR v.code = v_lookup)
       AND (p_before_created_at IS NULL
            OR (v.created_at, v.code) < (p_before_created_at, coalesce(v_cursor_code, '')))
     ORDER BY v.created_at DESC, v.code DESC
     LIMIT v_limit + 1
  ), final AS (
    SELECT * FROM page ORDER BY created_at DESC, code DESC LIMIT v_limit
  )
  SELECT
    COALESCE((
      SELECT jsonb_agg(to_jsonb(y) ORDER BY y.created_at DESC, y.code DESC) FROM (
        SELECT f.code, f.user_id, u.full_name AS inviter_name, u.phone AS inviter_phone,
               f.created_at, f.revoked_at, f.revocation_reason,
               (SELECT count(*) FROM public.referrals r WHERE r.code = f.code) AS invites,
               (SELECT count(*) FROM public.referral_free_deliveries d
                 WHERE d.inviter_id = f.user_id) AS free_deliveries_used
          FROM final f
          LEFT JOIN public.users u ON u.id = f.user_id
      ) y), '[]'::jsonb),
    (SELECT count(*) FROM page) > v_limit,
    (SELECT created_at FROM final ORDER BY created_at ASC, code ASC LIMIT 1),
    (SELECT code FROM final ORDER BY created_at ASC, code ASC LIMIT 1),
    CASE WHEN v_is_owner THEN 0 ELSE (
      SELECT count(*) FROM scoped s
       WHERE s.inviter_region IS NULL
         AND (v_lookup IS NULL OR s.code = v_lookup)) END
  INTO v_rows, v_more, v_next_created, v_next_code, v_hidden;

  RETURN jsonb_build_object(
    'ok', true,
    'codes', v_rows,
    'has_more', v_more,
    'next_before_created_at', v_next_created,
    'next_before_code', v_next_code,
    'region_unresolved', v_hidden);
END $$;

REVOKE ALL ON FUNCTION public.admin_list_referral_codes(integer, timestamptz, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_referral_codes(integer, timestamptz, text, text) TO authenticated, postgres, service_role;

CREATE OR REPLACE FUNCTION public.admin_revoke_referral_code(p_code text, p_reason text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  v_code text := upper(btrim(coalesce(p_code, '')));
  v_row public.referral_codes%ROWTYPE;
  v_paid integer;
  v_region uuid;
  v_is_owner boolean;
BEGIN
  -- The entry gate is deliberately unscoped: a regional grant must open the
  -- door. The region check below is what decides which doors, because
  -- has_permission('REFERRAL_REVOKE') with no region counts ANY matching grant
  -- row, and that is the bypass this function exists to close.
  IF auth.uid() IS NULL OR NOT public.has_permission('REFERRAL_REVOKE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF v_code = '' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_CODE');
  END IF;
  -- A revocation is unauditable without a reason, like every other admin
  -- action that changes what a member can do.
  IF p_reason IS NULL OR btrim(p_reason) = '' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTE_REQUIRED');
  END IF;
  -- Read WITHOUT the lock, and take the lock only once the caller is
  -- established as allowed to revoke this code. FOR UPDATE on a row this
  -- function is about to refuse is a lock the refusal does not need:
  -- register_referral takes FOR SHARE on the same row, so a caller who will be
  -- answered REGION_FORBIDDEN would hold redemptions of that code until its
  -- transaction ended. A refusal must not be able to stop a customer
  -- registering.
  SELECT * INTO v_row FROM public.referral_codes WHERE code = v_code;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CODE_NOT_FOUND');
  END IF;

  -- 1025: authority follows the inviter's region. The platform owner acts
  -- everywhere; a delegated supervisor acts only where the grant and the
  -- assignment both reach. An inviter with no resolvable region fails closed
  -- with a named refusal rather than being treated as every region.
  v_is_owner := public._is_owner_uid(auth.uid());
  v_region := public._member_region_id(v_row.user_id);
  IF NOT v_is_owner THEN
    IF v_region IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_UNKNOWN');
    END IF;
    IF NOT public.has_permission('REFERRAL_REVOKE', v_region)
       OR NOT public._region_in_scope(auth.uid(), v_region) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_FORBIDDEN');
    END IF;
  END IF;

  -- Authority established, so the lock is now about the revocation itself:
  -- serialise against a concurrent one, and re-read under it, because the
  -- unlocked read above is a different moment. revoked_at may have been set
  -- since, and the row may be gone; both are answered from this read, not the
  -- earlier one.
  SELECT * INTO v_row FROM public.referral_codes WHERE code = v_code FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CODE_NOT_FOUND');
  END IF;
  IF v_row.revoked_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_REVOKED');
  END IF;
  -- Authority is re-established under the lock. The check above ran before this
  -- caller waited for the row, and a grant removed, or the inviter's region
  -- changed, while it waited would not have stopped the revocation. A check that
  -- ran before a wait is a check about a different moment, and revocation is
  -- irreversible: re-granting is a different operation from never having revoked.
  -- So the check that counts is this one. The earlier check stays because it is
  -- what keeps a refusal from holding a lock that redemptions need.
  --
  -- Known gap, stated here so it is a hole somebody knows about: no pgTAP case
  -- covers this re-check. The case needs two transactions - one waiting on the
  -- row, one removing the grant - and this suite runs in a single session. If a
  -- two-connection harness ever lands in supabase/tests, this is the first case
  -- to point at it.
  IF NOT v_is_owner THEN
    v_region := public._member_region_id(v_row.user_id);
    IF v_region IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_UNKNOWN');
    END IF;
    IF NOT public.has_permission('REFERRAL_REVOKE', v_region)
       OR NOT public._region_in_scope(auth.uid(), v_region) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'REGION_FORBIDDEN');
    END IF;
  END IF;
  UPDATE public.referral_codes
     SET revoked_at = now(), revoked_by = auth.uid(),
         revocation_reason = btrim(p_reason)
   WHERE code = v_code;
  -- Counted, never touched: the point of the decision is that these rows stay.
  SELECT count(*) INTO v_paid
    FROM public.referral_free_deliveries WHERE inviter_id = v_row.user_id;
  PERFORM public.log_admin_action(
    'REFERRAL_CODE_REVOKED', 'referral_code', v_code, NULL,
    jsonb_build_object('reason', btrim(p_reason), 'paid_rewards_kept', v_paid),
    p_reason, COALESCE(v_region::text, 'NONE'));
  RETURN jsonb_build_object('ok', true, 'code', v_code, 'paid_rewards_kept', v_paid);
END $$;

REVOKE ALL ON FUNCTION public.admin_revoke_referral_code(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_revoke_referral_code(text, text) TO authenticated, postgres, service_role;
