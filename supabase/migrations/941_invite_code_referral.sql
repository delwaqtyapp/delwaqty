-- 941: invite-code referral — first 50 inviters earn free weekly delivery
--
-- The citation that stood here named an owner decision at 2026-12-04 08:17. No
-- message from him exists at that time - the record for that morning carries one
-- message at 07:43 and nothing about referrals between 06:30 and 09:30 - so the
-- citation is removed rather than reworded, and the direction does not rest on it.
-- What does support it: this file's own verify block refuses to ship while the
-- platform does not pay the captain for a waived delivery, which is the settlement
-- treatment 1128 completes, and the same principle as his 2026-12-05 rule for
-- refusal fees (WhatsApp voice notes 14:58 and 15:19 EET) - the platform carries
-- the cost, and the captain is not the one who pays for a promotion.
--
-- The first 50 inviters earn FREE WEEKLY delivery on their orders, on the
-- condition that ALL the people they invited each place at least one order
-- within the first month after joining. After that the benefit stops WITHOUT
-- the inviter knowing: no reason, no expiry date and no notification is ever
-- exposed — the eligibility check simply answers false.
--
-- Reading of the decision (the ADR this line used to name, ADR-168, does not exist
-- in this tree; the reading below is this file's own):
--   * "first 50 invites" = the first 50 inviters, ranked by their first
--     referral (invited_at, then id). Registration stays open after 50;
--     only the benefit is capped.
--   * "free weekly delivery" = the delivery fee is waived on ONE order per
--     ISO week (Monday-anchored), while the inviter is eligible.
--   * "first month" = 30 days from the inviter's FIRST invitee joining.
--     Every invitee must have placed >= 1 order with created_at inside
--     [their invited_at, invited_at + 30 days].
--   * "after that the benefit stops" = once the 30-day window ends the
--     inviter is simply ineligible. Nothing notifies them.
--   * Who absorbs the waived 15 EGP: the platform — the fee is zeroed in
--     create_order before the total is computed, so the captain's settlement
--     and the merchant's share are computed on the waived total; the
--     platform covers the trip. (Owner to confirm the settlement treatment
--     at review; the waiver itself is server-enforced either way.)
--
--   referral_codes            one 6-char code per user (inviter).
--   referrals                 inviter -> invitee, one inviter per invitee.
--   referral_free_deliveries  one row per waived order (order_id UNIQUE).
--   platform_settings.referral_free_delivery_enabled  kill-switch, DEFAULT false.
--     It ships OFF: the platform does not yet pay the captain for a waived
--     delivery, so enabling it today would make a captain deliver for nothing.
--   referral_waiver_arm       the money guard: a singleton row with no grant
--     to authenticated and no policy, so the waiver can only be applied once a
--     service-role action arms it. The kill-switch above lives in a table any
--     country admin can update from the app; this row does not.
--   get_or_create_referral_code() / register_referral(code) / referral_status()
--     app-facing RPCs. referral_inviter_rank() / referral_weekly_free_available()
--     are internal (no grant to authenticated).
--   create_order (12-arg) is patched in place, 673-style: the delivery fee
--     is zeroed when the ordering user has a free week available, and the
--     usage row is written in the same transaction. A0 pins the live 12-arg
--     body by prosrc length and md5: len 15741, md5
--     7f210adc14f659b4d2179427c7d0269d, measured on 2026-12-06 by running this
--     migration with the old pin in place and reading the length and digest it
--     printed (pgTAP job 146041835260). The first run was red on purpose; the
--     pin is measured, never guessed.
--
--     That pin is MEASURED, not replayed. This migration was authored as 727,
--     where the ten-argument body could be reproduced offline from 526 -> 566
--     -> 617 -> 623 -> 672 -> 673. It now applies at 941, i.e. after 788
--     (delivery recipient contact), which DROPS the ten-argument function and
--     installs a twelve-argument body built by string surgery inside 788. No
--     literal file carries that body, so the pin below was taken from a real
--     database built by applying every migration in order, and the run that
--     measured it is named in the commit message. A shape check alone would
--     pass after the anchors had quietly moved; a byte pin cannot.
-- Re-runnable. No top-level BEGIN/COMMIT.

-- ─── A0: pre-image ────────────────────────────────────────────────────────
DO $a0_941$
DECLARE
  v_prosrc text;
BEGIN
  SELECT prosrc INTO v_prosrc FROM pg_proc
   WHERE oid = 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)'::regprocedure;
  IF v_prosrc IS NULL THEN
    RAISE EXCEPTION '941 aborted: 12-arg create_order missing - re-pin by measuring a database built from every migration';
  END IF;
  IF length(v_prosrc) <> 15741
     OR md5(v_prosrc) <> '7f210adc14f659b4d2179427c7d0269d' THEN
    RAISE EXCEPTION '941 aborted: create_order pre-image md5/length mismatch (len %, md5 %) - re-pin by measuring a database built from every migration',
      length(v_prosrc), md5(v_prosrc);
  END IF;
  IF position('checkout_group:' in v_prosrc) = 0
     OR position('672: platform-wide fallback' in v_prosrc) = 0
     OR position('INVALID_IDEMPOTENCY_KEY' in v_prosrc) = 0
     OR position('INSUFFICIENT_WALLET_BALANCE' in v_prosrc) = 0 THEN
    RAISE EXCEPTION '941 aborted: create_order lost a known marker - body drifted, re-pin from prod';
  END IF;
  IF position('941' in v_prosrc) > 0 THEN
    RAISE EXCEPTION '941 aborted: create_order already carries the 941 patch';
  END IF;
END
$a0_941$;

-- ─── 1. tables ────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.referral_codes (
  user_id uuid PRIMARY KEY,
  code text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS public.referrals (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  inviter_id uuid NOT NULL,
  invitee_id uuid NOT NULL UNIQUE,
  code text NOT NULL,
  invited_at timestamptz NOT NULL DEFAULT now(),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_referrals_inviter
  ON public.referrals (inviter_id, invited_at);
CREATE TABLE IF NOT EXISTS public.referral_free_deliveries (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  inviter_id uuid NOT NULL,
  order_id uuid NOT NULL UNIQUE,
  week_start date NOT NULL,
  used_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_referral_free_deliveries_inviter_week
  ON public.referral_free_deliveries (inviter_id, week_start);

-- No FKs to public.users (codebase style: orders.user_id carries none).
-- All writes go through the RPCs below; authenticated gets SELECT on own
-- rows only, never INSERT/UPDATE/DELETE.
ALTER TABLE public.referral_codes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.referrals ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.referral_free_deliveries ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.referral_codes FROM PUBLIC, anon;
REVOKE ALL ON public.referrals FROM PUBLIC, anon;
REVOKE ALL ON public.referral_free_deliveries FROM PUBLIC, anon;
GRANT SELECT ON public.referral_codes TO authenticated;
GRANT SELECT ON public.referrals TO authenticated;
GRANT SELECT ON public.referral_free_deliveries TO authenticated;
DROP POLICY IF EXISTS referral_codes_own ON public.referral_codes;
CREATE POLICY referral_codes_own ON public.referral_codes FOR SELECT TO authenticated
  USING (user_id = auth.uid());
DROP POLICY IF EXISTS referrals_own ON public.referrals;
CREATE POLICY referrals_own ON public.referrals FOR SELECT TO authenticated
  USING (inviter_id = auth.uid());
DROP POLICY IF EXISTS referral_free_deliveries_own ON public.referral_free_deliveries;
CREATE POLICY referral_free_deliveries_own ON public.referral_free_deliveries FOR SELECT TO authenticated
  USING (inviter_id = auth.uid());

-- ─── 2. kill-switch ───────────────────────────────────────────────────────
ALTER TABLE public.platform_settings
  ADD COLUMN IF NOT EXISTS referral_free_delivery_enabled boolean NOT NULL DEFAULT false;

CREATE OR REPLACE FUNCTION public.referral_free_delivery_enabled()
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
  SELECT coalesce((SELECT referral_free_delivery_enabled FROM public.platform_settings WHERE id = 'default'), false);
$$;
REVOKE ALL ON FUNCTION public.referral_free_delivery_enabled() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.referral_free_delivery_enabled() TO authenticated;

-- ─── 2b. arming gate: the money guard ─────────────────────────────────────
-- The waiver may only be applied when a second, service-role-only condition
-- is set, because otherwise a settings write alone can produce a delivery the
-- platform does not pay for: create_order zeroes the fee, the order row then
-- stores 0, and _record_order_settlement derives the captain's gross from
-- that column, so the captain is paid nothing for the trip.
--
-- referral_free_delivery_enabled is a column on platform_settings, and a
-- country admin can update that row straight from the app (live policy
-- "platform_settings admin update", authenticated holds UPDATE). This table is
-- different on purpose: RLS on, NO policies, no grant to authenticated or anon.
-- With RLS enabled and no policy, even a future grant of SELECT/UPDATE would
-- still refuse every row, so the only ways to arm it are a migration or a
-- service-role action. Do not remove the check below as redundant: it is the
-- only thing standing between a settings write and an unpaid delivery.
CREATE TABLE IF NOT EXISTS public.referral_waiver_arm (
  id integer PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  armed boolean NOT NULL DEFAULT false,
  armed_at timestamptz,
  armed_by uuid
);
INSERT INTO public.referral_waiver_arm (id) VALUES (1) ON CONFLICT (id) DO NOTHING;
ALTER TABLE public.referral_waiver_arm ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.referral_waiver_arm FROM PUBLIC, anon, authenticated;
GRANT ALL ON public.referral_waiver_arm TO service_role;

-- ─── 3. rank + eligibility (internal: no grant to authenticated) ─────────
CREATE OR REPLACE FUNCTION public.referral_inviter_rank(p_inviter uuid)
RETURNS integer LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $function$
DECLARE
  v_first_at timestamptz;
  v_first_id uuid;
  v_rank int;
BEGIN
  -- First referral = earliest invited_at, tie-break smallest id.
  -- (min(id) is invalid: min(uuid) does not exist in Postgres, and the
  -- two mins could come from different rows.)
  SELECT invited_at, id INTO v_first_at, v_first_id
    FROM public.referrals WHERE inviter_id = p_inviter
    ORDER BY invited_at, id LIMIT 1;
  IF v_first_at IS NULL THEN
    RETURN NULL;
  END IF;
  SELECT count(*) + 1 INTO v_rank FROM (
    SELECT DISTINCT ON (inviter_id) inviter_id, invited_at AS f, id AS m
      FROM public.referrals ORDER BY inviter_id, invited_at, id
  ) g
  WHERE (g.f, g.m) < (v_first_at, v_first_id);
  RETURN v_rank;
END;
$function$;
REVOKE ALL ON FUNCTION public.referral_inviter_rank(uuid) FROM PUBLIC, anon;

CREATE OR REPLACE FUNCTION public.referral_weekly_free_available(p_inviter uuid)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $function$
DECLARE
  v_first timestamptz;
  v_rank int;
BEGIN
  IF NOT public.referral_free_delivery_enabled() THEN
    RETURN false;
  END IF;
  -- The money guard. Both conditions are required: the kill-switch is a
  -- settings row an admin can flip from the app, this one is not. A delivery
  -- waived while the platform does not pay the captain is a delivery the
  -- captain works for nothing, so the waiver stays closed until a service-role
  -- action arms it.
  IF NOT coalesce((SELECT armed FROM public.referral_waiver_arm WHERE id = 1), false) THEN
    RETURN false;
  END IF;
  SELECT min(invited_at) INTO v_first
    FROM public.referrals WHERE inviter_id = p_inviter;
  IF v_first IS NULL THEN
    RETURN false;
  END IF;
  -- The benefit window is the 30 days after the first invitee joins.
  IF now() > v_first + interval '30 days' THEN
    RETURN false;
  END IF;
  v_rank := public.referral_inviter_rank(p_inviter);
  IF v_rank IS NULL OR v_rank > 50 THEN
    RETURN false;
  END IF;
  -- Every invitee must have ordered within their own first month.
  IF EXISTS (
    SELECT 1 FROM public.referrals r
     WHERE r.inviter_id = p_inviter
       AND NOT EXISTS (
         SELECT 1 FROM public.orders o
          WHERE o.user_id = r.invitee_id
            AND o.created_at >= r.invited_at
            AND o.created_at <= r.invited_at + interval '30 days'
       )
  ) THEN
    RETURN false;
  END IF;
  -- One free delivery per ISO week.
  IF EXISTS (
    SELECT 1 FROM public.referral_free_deliveries d
     WHERE d.inviter_id = p_inviter
       AND d.week_start = date_trunc('week', now())::date
  ) THEN
    RETURN false;
  END IF;
  RETURN true;
END;
$function$;
REVOKE ALL ON FUNCTION public.referral_weekly_free_available(uuid) FROM PUBLIC, anon;

-- ─── 4. app-facing RPCs ───────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.get_or_create_referral_code()
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_code text;
  v_alphabet text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  v_tries int := 0;
  i int;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated' USING ERRCODE = '28000';
  END IF;
  SELECT code INTO v_code FROM public.referral_codes WHERE user_id = v_uid;
  IF v_code IS NOT NULL THEN
    RETURN v_code;
  END IF;
  LOOP
    v_tries := v_tries + 1;
    IF v_tries > 10 THEN
      RAISE EXCEPTION '941: referral code generation failed after 10 tries';
    END IF;
    v_code := '';
    FOR i IN 1..6 LOOP
      v_code := v_code || substr(v_alphabet, 1 + floor(random() * length(v_alphabet))::int, 1);
    END LOOP;
    BEGIN
      INSERT INTO public.referral_codes (user_id, code) VALUES (v_uid, v_code);
      RETURN v_code;
    EXCEPTION WHEN unique_violation THEN
      -- Collision (or a racing call minted the code first): return the
      -- existing row, else retry with a fresh code.
      SELECT code INTO v_code FROM public.referral_codes WHERE user_id = v_uid;
      IF v_code IS NOT NULL THEN
        RETURN v_code;
      END IF;
    END;
  END LOOP;
END;
$function$;
REVOKE ALL ON FUNCTION public.get_or_create_referral_code() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_or_create_referral_code() TO authenticated;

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
REVOKE ALL ON FUNCTION public.register_referral(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.register_referral(text) TO authenticated;

-- The one status the app shows. Deliberately silent: it answers eligible
-- true/false and the invite count, never a reason, a rank or a window end —
-- the benefit stops without the inviter knowing why or when.
CREATE OR REPLACE FUNCTION public.referral_status()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_code text;
  v_n int;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  v_code := public.get_or_create_referral_code();
  SELECT count(*) INTO v_n FROM public.referrals WHERE inviter_id = v_uid;
  RETURN jsonb_build_object(
    'ok', true,
    'code', v_code,
    'eligible', public.referral_weekly_free_available(v_uid),
    'invite_count', v_n);
END;
$function$;
REVOKE ALL ON FUNCTION public.referral_status() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.referral_status() TO authenticated;

-- ─── 5. create_order: waive the fee when a free week is available ────────
DO $apply941$
DECLARE
  v_oid oid := 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)'::regprocedure;
  v_def text;
  v_new text;
  v_decl_anchor text := E'  v_delivery_fee numeric := 0;\n';
  v_decl_add text := E'  v_referral_free boolean := false;\n';
  v_total_anchor text := E'  v_total := v_subtotal + v_delivery_fee - v_discount;\n';
  v_waiver text := $w941$  -- 941: referral free weekly delivery — one order per ISO week, first 50
  -- inviters, every invitee ordered within their first month, 30-day window.
  -- Checked twice (once before the lock, once under it) so two concurrent
  -- checkouts cannot both spend the same week. Silent: the inviter is never
  -- told why the benefit is off.
  if v_delivery_fee > 0 and public.referral_weekly_free_available(v_uid) then
    perform pg_advisory_xact_lock(hashtext('referral_free:' || v_uid::text));
    if public.referral_weekly_free_available(v_uid) then
      v_delivery_fee := 0;
      v_referral_free := true;
    end if;
  end if;

$w941$;
  v_ret_anchor text := E'    returning id into v_order_id;\n';
  v_usage text := $u941$    if v_referral_free then
      insert into public.referral_free_deliveries (inviter_id, order_id, week_start)
      values (v_uid, v_order_id, date_trunc('week', now())::date);
    end if;
$u941$;
BEGIN
  v_def := pg_get_functiondef(v_oid);
  IF position('941' in v_def) > 0 THEN
    RAISE NOTICE '941: create_order already patched';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_decl_anchor, ''))) / length(v_decl_anchor) <> 1 THEN
    RAISE EXCEPTION '941: declare anchor not unique - body drifted, re-pin';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_total_anchor, ''))) / length(v_total_anchor) <> 1 THEN
    RAISE EXCEPTION '941: total anchor not unique - body drifted, re-pin';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_ret_anchor, ''))) / length(v_ret_anchor) <> 1 THEN
    RAISE EXCEPTION '941: returning anchor not unique - body drifted, re-pin';
  END IF;

  v_new := replace(v_def, v_decl_anchor, v_decl_anchor || v_decl_add);
  v_new := replace(v_new, v_total_anchor, v_waiver || v_total_anchor);
  v_new := replace(v_new, v_ret_anchor, v_ret_anchor || v_usage);
  EXECUTE v_new;

  -- Grants survive CREATE OR REPLACE; verify the posture did not move.
  IF has_function_privilege('anon', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '941: anon can execute create_order';
  END IF;
  IF NOT has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '941: authenticated lost create_order';
  END IF;
END
$apply941$;

-- ─── 6. verify ────────────────────────────────────────────────────────────
DO $verify941$
DECLARE
  v_prosrc text;
BEGIN
  IF to_regprocedure('public.get_or_create_referral_code()') IS NULL THEN
    RAISE EXCEPTION '941 verify: get_or_create_referral_code is missing';
  END IF;
  IF to_regprocedure('public.register_referral(text)') IS NULL THEN
    RAISE EXCEPTION '941 verify: register_referral is missing';
  END IF;
  IF to_regprocedure('public.referral_status()') IS NULL THEN
    RAISE EXCEPTION '941 verify: referral_status is missing';
  END IF;
  IF to_regprocedure('public.referral_free_delivery_enabled()') IS NULL THEN
    RAISE EXCEPTION '941 verify: referral_free_delivery_enabled is missing';
  END IF;
  IF to_regprocedure('public.referral_inviter_rank(uuid)') IS NULL THEN
    RAISE EXCEPTION '941 verify: referral_inviter_rank is missing';
  END IF;
  IF to_regprocedure('public.referral_weekly_free_available(uuid)') IS NULL THEN
    RAISE EXCEPTION '941 verify: referral_weekly_free_available is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'platform_settings'
                    AND column_name = 'referral_free_delivery_enabled') THEN
    RAISE EXCEPTION '941 verify: platform_settings.referral_free_delivery_enabled missing';
  END IF;
  IF public.referral_free_delivery_enabled() IS NOT FALSE THEN
    RAISE EXCEPTION '941 verify: referral_free_delivery_enabled() must ship false - the platform does not yet pay the captain for a waived delivery';
  END IF;
  IF to_regclass('public.referral_waiver_arm') IS NULL THEN
    RAISE EXCEPTION '941 verify: referral_waiver_arm is missing - the waiver has no money guard';
  END IF;
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.referral_waiver_arm'::regclass) THEN
    RAISE EXCEPTION '941 verify: RLS is not enabled on referral_waiver_arm';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND tablename = 'referral_waiver_arm') THEN
    RAISE EXCEPTION '941 verify: referral_waiver_arm carries a policy - the guard must have none';
  END IF;
  IF has_table_privilege('authenticated', 'public.referral_waiver_arm', 'SELECT')
     OR has_table_privilege('authenticated', 'public.referral_waiver_arm', 'INSERT')
     OR has_table_privilege('authenticated', 'public.referral_waiver_arm', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.referral_waiver_arm', 'DELETE') THEN
    RAISE EXCEPTION '941 verify: authenticated holds a privilege on referral_waiver_arm - the money guard is writable from the app';
  END IF;
  IF coalesce((SELECT armed FROM public.referral_waiver_arm WHERE id = 1), true) IS NOT FALSE THEN
    RAISE EXCEPTION '941 verify: referral_waiver_arm must ship unarmed - arming it is the deliberate act that turns the waiver on';
  END IF;
  IF position('referral_waiver_arm' in (SELECT prosrc FROM pg_proc
       WHERE oid = 'public.referral_weekly_free_available(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '941 verify: referral_weekly_free_available does not consult the arming gate';
  END IF;
  SELECT prosrc INTO v_prosrc FROM pg_proc
   WHERE oid = 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)'::regprocedure;
  IF position('941: referral free weekly delivery' in v_prosrc) = 0
     OR position('referral_weekly_free_available' in v_prosrc) = 0
     OR position('referral_free_deliveries' in v_prosrc) = 0
     OR position('v_referral_free' in v_prosrc) = 0 THEN
    RAISE EXCEPTION '941 verify: create_order did not take the 941 patch';
  END IF;
  IF position('checkout_group:' in v_prosrc) = 0
     OR position('672: platform-wide fallback' in v_prosrc) = 0
     OR position('INVALID_IDEMPOTENCY_KEY' in v_prosrc) = 0
     OR position('INSUFFICIENT_WALLET_BALANCE' in v_prosrc) = 0 THEN
    RAISE EXCEPTION '941 verify: create_order lost a known block';
  END IF;
  IF has_function_privilege('anon', 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)'::regprocedure, 'EXECUTE') THEN
    RAISE EXCEPTION '941 verify: anon can execute create_order';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)'::regprocedure, 'EXECUTE') THEN
    RAISE EXCEPTION '941 verify: authenticated lost create_order';
  END IF;
  IF has_function_privilege('anon', 'public.referral_status()'::regprocedure, 'EXECUTE') THEN
    RAISE EXCEPTION '941 verify: anon can execute referral_status';
  END IF;
END
$verify941$;
