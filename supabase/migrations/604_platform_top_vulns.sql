-- 604: fix the top full-platform vulnerabilities (discovery, HEAD 1da91534).
--
--  1. deliveries_view_update() — the driver-facing deliveries view trigger:
--     require the assigned driver (never NULL), enforce the transition chain,
--     clamp every client-supplied timestamp to now(), require delivery proof
--     before 'delivered'. The view path can no longer complete a delivery on
--     its own: completion must go through complete_delivery /
--     complete_delivery_no_code, which verify the code / record photo proof.
--     (The admin completion path is unaffected: admin_update_delivery_status
--     writes rides directly, not through this view.)
--  2. _direct_commission_post — route through get_commission_rate with the
--     595 fail-loud raise, and debit only when the direct payment is
--     'confirmed' (the only state in which money has changed hands).
--  3. Pickup OTP — no migration change: the deliveries view (577) is already
--     explicit-column and carries no pickup_otp; the leak was the client-side
--     star-selects on rides, fixed in Dart (see the 604 Dart changes) and
--     pinned by the 604 pgTAP + Dart source tests.
--  4. Legacy driver datasource direct-table writes — deleted in Dart; the
--     driver app already uses accept_ride_request / reject_ride_request /
--     driver_arrive / start_trip / complete_delivery RPCs.
--  5. verify_whatsapp_otp — consume the code on first successful
--     confirmation, and re-check lockout before the verified-code branch.
--  6. Service bookings — create_service_booking RPC (caller-bound user_id,
--     server-priced, past-date + availability + double-booking checks) and a
--     partial unique index (provider_id, scheduled_date, scheduled_time)
--     WHERE status NOT IN ('cancelled'); a preimage check aborts on
--     pre-existing duplicate active slots before the index is created
--     (reviewer note 1161). Direct INSERT is revoked from
--     authenticated (the old normalize trigger only forced status/price, it
--     never checked availability or the caller).
--     §6b (Instinct #393): the old 11-parameter baseline overload is
--     dropped (it bypassed every §6 check). branch_id is NOT added to
--     service_bookings (Instinct #393 amendment: no provider→branch
--     mapping exists and no writer sets it, so the column + index were
--     removed from 604); the unique slot index stays branch-blind or
--     one provider could double-book a slot under two branches.
--  7. Restaurant reservations — create_reservation RPC (caller-bound user_id,
--     server-side slot/overlap check, idempotency key, client status and
--     tableNumber ignored) and TWO partial unique indexes (reviewer note
--     1186): one for branch rows on (merchant_id, branch_id,
--     reservation_time) WHERE branch_id IS NOT NULL, one for merchant-wide
--     (NULL-branch) rows on (merchant_id, reservation_time) WHERE branch_id
--     IS NULL, both WHERE status NOT IN ('cancelled','no_show'); direct
--     INSERT is revoked from authenticated.
--     There is no restaurant_tables inventory anywhere in the repo, so no
--     real table can be assigned: the server stores table_number NULL and the
--     fabricated 'T..' labels are gone.
--
-- Re-runnable: every object is CREATE OR REPLACE / IF NOT EXISTS, and the A0
-- guard below aborts only when a function body drifted from the reviewed
-- revision AND the 604 marker is absent (so a second apply is a no-op, and a
-- re-apply after a successful 604 does not abort). No top-level BEGIN/COMMIT:
-- Supabase applies each migration file in its own transaction.
-- NOTE (604 fix): the A0 pins are raw md5(prosrc) as Postgres stores it
-- (body starts with a newline after the opening tag and ends 'END;\n').
-- An earlier draft pinned md5(prosrc with the trailing newline stripped),
-- which never equals md5(prosrc) on a live DB, so the guard would have
-- false-aborted on the unmodified reviewed bodies. Pins were recomputed
-- from the repo bodies (216/533/472) and re-verified after this change.

-- ── A0: refuse to rewrite a function that changed since the review ─────────
DO $a0$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.deliveries_view_update()'::regprocedure;
  IF v_src IS NOT NULL
     AND md5(v_src) <> 'f046e5867b28c76604c3cc5266531b6e'
     AND position('604_PLATFORM_TOP_VULNS' IN v_src) = 0 THEN
    RAISE EXCEPTION '604 A0: deliveries_view_update changed since review (216); re-review before applying';
  END IF;

  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public._direct_commission_post(uuid)'::regprocedure;
  IF v_src IS NOT NULL
     AND md5(v_src) <> 'cf860601b53c182a6d27136c2f35ccf7'
     AND position('604_PLATFORM_TOP_VULNS' IN v_src) = 0 THEN
    RAISE EXCEPTION '604 A0: _direct_commission_post changed since review (533); re-review before applying';
  END IF;

  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.verify_whatsapp_otp(text, text)'::regprocedure;
  IF v_src IS NOT NULL
     AND md5(v_src) <> 'aaa3616304a4a0835b1147ff4fac58fb'
     AND position('604_PLATFORM_TOP_VULNS' IN v_src) = 0 THEN
    RAISE EXCEPTION '604 A0: verify_whatsapp_otp changed since review (472); re-review before applying';
  END IF;
END $a0$;

-- ── 1. deliveries_view_update() ────────────────────────────────────────────
-- Old holes (216): the UPDATE matched (driver_id IS NULL OR driver_id =
-- v_driver), so ANY driver could set ANY status on an unassigned delivery;
-- there was no transition validation at all (pending -> delivered in one
-- jump); client-supplied accepted_at / picked_up_at / delivered_at were
-- trusted via COALESCE(NEW.…); 'delivered' needed no proof; the 'rejected'
-- branch silently succeeded (RETURN NEW) even when the row was not the
-- caller's.
CREATE OR REPLACE FUNCTION public.deliveries_view_update()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_driver uuid;
  v_ride public.rides%ROWTYPE;
  v_old_status text := OLD.status;
  v_new_status text := NEW.status;
  v_ride_status text;
  v_delivery_status public.delivery_status;
BEGIN
  -- 604_PLATFORM_TOP_VULNS
  SELECT id INTO v_driver FROM public.drivers WHERE user_id = auth.uid() LIMIT 1;
  IF v_driver IS NULL THEN
    RAISE EXCEPTION 'Not a driver';
  END IF;

  IF v_new_status NOT IN ('accepted', 'arrived', 'picked_up', 'delivered', 'cancelled', 'rejected') THEN
    RAISE EXCEPTION 'Unknown delivery status: %', v_new_status;
  END IF;

  -- Lock the ride first: every check below reads the locked row, so a
  -- concurrent accept cannot race the ownership check, and OLD.* (a
  -- pre-lock snapshot) is never trusted for the decision.
  SELECT * INTO v_ride FROM public.rides WHERE id = OLD.id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Delivery unavailable';
  END IF;

  -- Ownership. 'accepted' is only legal on an unassigned delivery; every
  -- other step requires the ride to be assigned to THIS driver. A NULL
  -- driver_id never passes: IS DISTINCT FROM is NULL-safe, so the old
  -- (driver_id IS NULL OR driver_id = v_driver) hole is closed.
  IF v_new_status = 'accepted' THEN
    IF v_ride.driver_id IS NOT NULL THEN
      RAISE EXCEPTION 'Delivery already assigned';
    END IF;
  ELSE
    IF v_ride.driver_id IS NULL OR v_ride.driver_id IS DISTINCT FROM v_driver THEN
      RAISE EXCEPTION 'Delivery unavailable or assigned to another driver';
    END IF;
  END IF;

  -- Transition chain, in the view's vocabulary. Mirrors the rides.status
  -- chain (searching -> matched -> arrived -> inTrip -> completed /
  -- cancelled). 'rejected' is allowed from pending and from accepted (the
  -- driver un-accepts and the ride returns to searching); once the goods
  -- are in hand (arrived / picked_up) the driver can only cancel, not
  -- reject. Terminal states never move.
  IF v_old_status = 'pending' AND v_new_status NOT IN ('accepted', 'rejected', 'cancelled') THEN
    RAISE EXCEPTION 'Invalid delivery transition: % -> %', v_old_status, v_new_status;
  ELSIF v_old_status = 'accepted' AND v_new_status NOT IN ('arrived', 'rejected', 'cancelled') THEN
    RAISE EXCEPTION 'Invalid delivery transition: % -> %', v_old_status, v_new_status;
  ELSIF v_old_status = 'arrived' AND v_new_status NOT IN ('picked_up', 'cancelled') THEN
    RAISE EXCEPTION 'Invalid delivery transition: % -> %', v_old_status, v_new_status;
  ELSIF v_old_status = 'picked_up' AND v_new_status NOT IN ('delivered', 'cancelled') THEN
    RAISE EXCEPTION 'Invalid delivery transition: % -> %', v_old_status, v_new_status;
  ELSIF v_old_status IN ('delivered', 'cancelled') THEN
    RAISE EXCEPTION 'Delivery is terminal: %', v_old_status;
  ELSIF v_old_status NOT IN ('pending', 'accepted', 'arrived', 'picked_up', 'delivered', 'cancelled') THEN
    RAISE EXCEPTION 'Unknown delivery status: %', v_old_status;
  END IF;

  -- Proof: a delivery completes only with proof already on the ride row —
  -- a proof_method stamped by complete_delivery / complete_delivery_no_code,
  -- or a verified dropoff challenge. In practice neither exists before the
  -- completing RPC runs, so the view path can no longer complete a delivery:
  -- that is the point. The error tells the caller which RPC to use.
  IF v_new_status = 'delivered' THEN
    IF v_ride.proof_method IS NULL AND NOT EXISTS (
      SELECT 1 FROM public.delivery_handoff_challenges c
       WHERE c.ride_id = v_ride.id
         AND c.stage = 'dropoff'
         AND c.verified_at IS NOT NULL) THEN
      RAISE EXCEPTION 'Delivery proof required: complete via complete_delivery';
    END IF;
  END IF;

  v_ride_status := CASE v_new_status
    WHEN 'accepted' THEN 'matched'
    WHEN 'arrived' THEN 'arrived'
    WHEN 'picked_up' THEN 'inTrip'
    WHEN 'delivered' THEN 'completed'
    WHEN 'cancelled' THEN 'cancelled'
    WHEN 'rejected' THEN 'searching'
    ELSE NULL END;
  v_delivery_status := CASE v_new_status
    WHEN 'accepted' THEN 'matched'::public.delivery_status
    WHEN 'arrived' THEN 'arrived'::public.delivery_status
    WHEN 'picked_up' THEN 'picked_up'::public.delivery_status
    WHEN 'delivered' THEN 'delivered'::public.delivery_status
    WHEN 'cancelled' THEN 'cancelled'::public.delivery_status
    WHEN 'rejected' THEN 'searching'::public.delivery_status
    ELSE NULL END;

  -- All timestamps are server time. Client-supplied accepted_at /
  -- picked_up_at / delivered_at are ignored entirely (the old
  -- COALESCE(NEW.…) let a client backdate or predate every milestone).
  -- 'rejected' returns the ride to searching and clears the driver; the
  -- order side-effects below are the same as the old trigger's.
  UPDATE public.rides
     SET status = v_ride_status,
         delivery_status = v_delivery_status,
         driver_id = CASE WHEN v_new_status = 'accepted' THEN v_driver
                          WHEN v_new_status = 'rejected' THEN NULL
                          ELSE driver_id END,
         accepted_at = CASE WHEN v_new_status = 'accepted' THEN now()
                            WHEN v_new_status = 'rejected' THEN NULL
                            ELSE accepted_at END,
         matched_at = CASE WHEN v_new_status = 'accepted' THEN now() ELSE matched_at END,
         picked_up_at = CASE WHEN v_new_status = 'picked_up' THEN now() ELSE picked_up_at END,
         delivered_at = CASE WHEN v_new_status = 'delivered' THEN now() ELSE delivered_at END,
         cancelled_at = CASE WHEN v_new_status = 'cancelled' THEN now() ELSE cancelled_at END,
         cancelled_by = CASE WHEN v_new_status = 'cancelled' THEN 'driver' ELSE cancelled_by END
   WHERE id = OLD.id;

  IF v_ride_status = 'matched' AND OLD.order_id IS NOT NULL THEN
    UPDATE public.orders SET dispatch_status = 'ASSIGNED', updated_at = now() WHERE id = OLD.order_id;
  ELSIF v_ride_status = 'inTrip' AND OLD.order_id IS NOT NULL THEN
    UPDATE public.orders SET status = 'delivering', dispatch_status = 'ACCEPTED', updated_at = now() WHERE id = OLD.order_id;
  ELSIF v_ride_status = 'completed' AND OLD.order_id IS NOT NULL THEN
    UPDATE public.orders SET status = 'delivered', dispatch_status = 'ACCEPTED', updated_at = now() WHERE id = OLD.order_id;
  END IF;

  RETURN NEW;
END;
$function$;

-- ── 2. _direct_commission_post ─────────────────────────────────────────────
-- Old holes (533): the rate came from the global merchant_wallet_settings
-- percentages (merchant_commission_pct / delivery_commission_pct), not the
-- per-account get_commission_rate single source (590); and the debit fired
-- for every direct payment whose state was not cancelled/closed_unpaid —
-- including awaiting_quote, awaiting_payment, paid_marked and disputed,
-- where no money has changed hands. Now both legs route through
-- get_commission_rate with the 595 fail-loud raise (a missing rate stops the
-- posting instead of silently recording 0%), and the debit fires only when
-- the direct payment is 'confirmed' — the only state in which the merchant
-- was actually paid. The posting itself is unchanged: _mwallet_post dedupes
-- on the ledger unique index (order_id, kind), so a repeated call for the
-- same order is a no-op; the payment trigger still reverses on
-- cancelled/closed_unpaid, and the reconcile sweep keeps skipping
-- unconfirmed orders (the post is now an early return for them).
-- States (528): awaiting_quote, awaiting_payment, paid_marked, confirmed,
-- disputed, closed_unpaid, cancelled. Amounts now come from
-- commission_rules (account override, else the account_type rule) instead
-- of merchant_wallet_settings — that is the intended 590 single-source
-- behaviour, and it changes the posted amounts wherever the two disagreed.
CREATE OR REPLACE FUNCTION public._direct_commission_post(p_order_id uuid)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE
  o public.orders%ROWTYPE; d public.order_direct_payments%ROWTYPE;
  v_m numeric; v_d numeric; v_base numeric;
  v_m_rate numeric; v_d_rate numeric;
  v_merchant_owner uuid; v_driver_uid uuid;
BEGIN
  -- 604_PLATFORM_TOP_VULNS
  -- Lock order everywhere: orders row first, then the account row (inside _mwallet_post).
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.status <> 'delivered' OR o.merchant_id IS NULL THEN RETURN; END IF;
  SELECT * INTO d FROM public.order_direct_payments WHERE order_id = p_order_id;
  -- 604: debit only on the settled state. 'confirmed' is the only state in
  -- which the merchant was actually paid; awaiting_quote, awaiting_payment,
  -- paid_marked and disputed have not settled, so they post nothing.
  IF NOT FOUND OR d.state IS DISTINCT FROM 'confirmed' THEN RETURN; END IF;

  -- 604: rate from the commission single source (590), not the global
  -- merchant_wallet_settings percentages. A missing rate fails loud (595
  -- pattern) instead of silently recording 0%.
  SELECT owner_user_id INTO v_merchant_owner FROM public.merchants WHERE id = o.merchant_id;
  v_m_rate := public.get_commission_rate('merchant', 'direct_payment', v_merchant_owner);
  IF v_m_rate IS NULL THEN
    RAISE EXCEPTION 'COMMISSION_RATE_MISSING merchant/direct_payment/% USING ERRCODE = ''P0001''', v_merchant_owner;
  END IF;
  v_m := round(COALESCE(o.subtotal, 0) * v_m_rate / 100, 2);
  PERFORM public._mwallet_post(o.merchant_id, 'commission', -v_m, p_order_id, 'order delivered', NULL);
  IF o.driver_id IS NOT NULL THEN
    SELECT q.fee INTO v_base FROM public.order_delivery_quotes q WHERE q.order_id = p_order_id AND q.status = 'accepted';
    v_base := COALESCE(v_base, o.delivery_fee, 0);
    SELECT user_id INTO v_driver_uid FROM public.drivers WHERE id = o.driver_id;
    v_d_rate := public.get_commission_rate('driver', NULL, v_driver_uid);
    IF v_d_rate IS NULL THEN
      RAISE EXCEPTION 'COMMISSION_RATE_MISSING driver/% USING ERRCODE = ''P0001''', v_driver_uid;
    END IF;
    v_d := round(v_base * v_d_rate / 100, 2);
    PERFORM public._mwallet_post(o.merchant_id, 'delivery_commission', -v_d, p_order_id, 'order delivered', NULL);
  END IF;
END;
$function$;

-- 595 guard, repeated for this migration's new dependency: settlement must
-- refuse to run without open-ended merchant + driver rules. (590 seeded the
-- merchant rule; this aborts the migration loudly if the database has rules
-- but is missing either side, instead of letting _direct_commission_post
-- raise at runtime on the first confirmed direct order.)
DO $guard$
BEGIN
  IF EXISTS (SELECT 1 FROM public.commission_rules) AND NOT EXISTS (
    SELECT 1 FROM public.commission_rules
     WHERE entity_type = 'account_type' AND entity_key = 'merchant'
       AND is_active AND effective_to IS NULL) THEN
    RAISE EXCEPTION '604: open-ended merchant commission rule is missing; cannot apply direct-commission fail-loud';
  END IF;
  IF EXISTS (SELECT 1 FROM public.commission_rules) AND NOT EXISTS (
    SELECT 1 FROM public.commission_rules
     WHERE entity_type = 'account_type' AND entity_key = 'driver'
       AND is_active AND effective_to IS NULL) THEN
    RAISE EXCEPTION '604: open-ended driver commission rule is missing; cannot apply direct-commission fail-loud';
  END IF;
END $guard$;


-- ── 5. verify_whatsapp_otp ─────────────────────────────────────────────────
-- Old holes (472): a webhook/service-verified code could be confirmed an
-- unlimited number of times — the verified-code branch returned success
-- without consuming the row — so one code verified any number of accounts;
-- and the lockout on that row was never checked in the verified branch, so a
-- locked-out code stayed usable. Now the code is consumed (verified=false,
-- consumed_at=now()) on the first successful confirmation, and the lockout
-- is checked before the verified-code branch runs. consumed_at already
-- exists (387); the service-role path now stamps it too.
CREATE OR REPLACE FUNCTION public.verify_whatsapp_otp(p_phone text, p_otp_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_norm text := public._normalize_egypt_phone(p_phone);
  v_code text := btrim(coalesce(p_otp_code, ''));
  v_row public.whatsapp_otp_verifications%rowtype;
  v_verified_row public.whatsapp_otp_verifications%rowtype;
  v_client_role text := coalesce(auth.role(), '');
begin
  if length(v_norm) < 10 or length(v_code) < 4 then
    return jsonb_build_object('ok', false, 'code', 'INVALID_INPUT');
  end if;

  select * into v_row
    from public.whatsapp_otp_verifications
   where phone = v_norm
     and expires_at > now()
     and verified = false
   order by created_at desc
   limit 1
   for update;

  -- Client callers never flip a row to verified. If the latest code is
  -- still unverified, the user must send it from their own WhatsApp.
  if v_client_role in ('anon', 'authenticated') then
    if v_row.id is not null and v_row.locked_until is not null and v_row.locked_until > now() then
      return jsonb_build_object('ok', false, 'code', 'LOCKED');
    end if;

    -- Already webhook-verified (or service-verified) latest code matching?
    -- 604: lockout is checked BEFORE the verified-code branch (a locked-out
    -- code is not usable even if it was verified), and the code is CONSUMED
    -- on the first successful confirmation, so one code verifies one account.
    select * into v_verified_row
      from public.whatsapp_otp_verifications
     where phone = v_norm
       and otp_code = v_code
       and verified = true
       and created_at > now() - interval '24 hours'
     order by created_at desc
     limit 1
     for update;

    if v_verified_row.id is not null then
      if v_verified_row.locked_until is not null and v_verified_row.locked_until > now() then
        return jsonb_build_object('ok', false, 'code', 'LOCKED');
      end if;

      update public.whatsapp_otp_verifications
         set verified = false,
             consumed_at = now()
       where id = v_verified_row.id
         and verified = true;
      if not found then
        -- A concurrent confirmation consumed it first.
        return jsonb_build_object('ok', false, 'code', 'INVALID_OR_EXPIRED_OTP');
      end if;

      if auth.uid() is not null
         and not exists (
           select 1 from public.users
            where public._normalize_egypt_phone(phone) = v_norm
              and id <> auth.uid()
         ) then
        update public.users
           set phone = v_norm,
               phone_verified_at = now(),
               updated_at = now()
         where id = auth.uid();
      end if;
      return jsonb_build_object('ok', true, 'verified', true, 'phone', v_norm);
    end if;

    -- Count the failed guess against the pending row, keep the lockout.
    if v_row.id is not null then
      update public.whatsapp_otp_verifications
         set attempts = attempts + 1,
             locked_until = case when attempts + 1 >= 5 then now() + interval '15 minutes' else locked_until end
       where id = v_row.id;
    end if;
    return jsonb_build_object('ok', false, 'code', 'SEND_CODE_VIA_WHATSAPP');
  end if;

  -- service_role / postgres: legacy behavior for owner/admin test tooling.
  if v_row.id is not null and v_row.locked_until is not null and v_row.locked_until > now() then
    return jsonb_build_object('ok', false, 'code', 'LOCKED');
  end if;

  if v_row.id is null or v_row.otp_code <> v_code then
    if v_row.id is not null then
      update public.whatsapp_otp_verifications
         set attempts = attempts + 1,
             locked_until = case when attempts + 1 >= 5 then now() + interval '15 minutes' else locked_until end
       where id = v_row.id;
    end if;
    return jsonb_build_object('ok', false, 'code', 'INVALID_OR_EXPIRED_OTP');
  end if;

  -- 604: a code confirmed here is spent as well.
  update public.whatsapp_otp_verifications
     set verified = true,
         verified_via = coalesce(verified_via, 'service'),
         consumed_at = now()
   where id = v_row.id;

  if auth.uid() is not null
     and not exists (
       select 1 from public.users
        where public._normalize_egypt_phone(phone) = v_norm
          and id <> auth.uid()
     ) then
    update public.users
       set phone = v_norm,
           phone_verified_at = now(),
           updated_at = now()
     where id = auth.uid();
  end if;

  return jsonb_build_object('ok', true, 'verified', true, 'phone', v_norm);
end;
$function$;

-- ── 6. Service bookings ────────────────────────────────────────────────────
-- Old holes: createBooking inserted directly from the client (client-supplied
-- user_id, provider_name, estimated_price, status), with no past-date check,
-- no availability check and no double-booking protection; the only server
-- guard was the normalize trigger, which forced status/price but never
-- looked at the slot or the caller. The new RPC binds user_id to auth.uid(),
-- prices from the effective-pricing single source, rejects past slots and
-- unavailable providers, and serializes on (provider, date) so the
-- double-booking check cannot race. The partial unique index is the atomic
-- backstop for the exact slot. Direct INSERT is revoked from authenticated;
-- service_role (edge functions) and the RPC (SECURITY DEFINER) are unaffected.
ALTER TABLE public.service_bookings
  ADD COLUMN IF NOT EXISTS idempotency_key text;

-- 604 preimage check (reviewer note 1161): the partial unique index
-- below fails with a raw unique_violation if live duplicate active
-- slots already exist. Detect them first and abort naming the slot,
-- instead of failing blindly on index creation (pattern: 400, 417).
-- Grouping matches the index exactly (raw scheduled_time text — the
-- index compares text, so '10:00' and '10:00:00' are distinct slots
-- to it, as to this check). Pre-deploy probe on prod:
--   SELECT provider_id, scheduled_date, scheduled_time, count(*)
--     FROM public.service_bookings WHERE status NOT IN ('cancelled')
--    GROUP BY 1, 2, 3 HAVING count(*) > 1;
DO $$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT provider_id, scheduled_date, scheduled_time, count(*) AS c
      FROM public.service_bookings
     WHERE status NOT IN ('cancelled')
     GROUP BY provider_id, scheduled_date, scheduled_time
    HAVING count(*) > 1
  LOOP
    RAISE EXCEPTION '604 preimage: duplicate active booking slot: provider %, date %, time %, % rows; resolve them before applying', r.provider_id, r.scheduled_date, r.scheduled_time, r.c;
  END LOOP;
END;
$$;

CREATE UNIQUE INDEX IF NOT EXISTS ux_service_bookings_provider_slot_active
  ON public.service_bookings (provider_id, scheduled_date, scheduled_time)
  WHERE status NOT IN ('cancelled');

CREATE UNIQUE INDEX IF NOT EXISTS ux_service_bookings_idempotency
  ON public.service_bookings (user_id, idempotency_key)
  WHERE idempotency_key IS NOT NULL;

CREATE OR REPLACE FUNCTION public.create_service_booking(
  p_provider_id uuid,
  p_scheduled_date date,
  p_scheduled_time text,
  p_description text DEFAULT NULL,
  p_address text DEFAULT NULL,
  p_address_latitude double precision DEFAULT NULL,
  p_address_longitude double precision DEFAULT NULL,
  p_notes text DEFAULT NULL,
  p_payment_method text DEFAULT 'cash',
  p_idempotency_key text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_user uuid := auth.uid();
  v_provider public.service_providers%ROWTYPE;
  v_time time;
  v_price numeric;
  v_pricing jsonb;
  v_existing public.service_bookings%ROWTYPE;
  v_new public.service_bookings%ROWTYPE;
BEGIN
  -- 604_PLATFORM_TOP_VULNS
  IF v_user IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_provider_id IS NULL OR p_scheduled_date IS NULL OR btrim(coalesce(p_scheduled_time, '')) = '' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_INPUT');
  END IF;
  IF p_payment_method NOT IN ('cash', 'card', 'wallet', 'instapay', 'vodafone_cash') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_PAYMENT_METHOD');
  END IF;

  -- Idempotent retry: the same key returns the same booking.
  IF p_idempotency_key IS NOT NULL AND btrim(p_idempotency_key) <> '' THEN
    SELECT * INTO v_existing FROM public.service_bookings
     WHERE user_id = v_user AND idempotency_key = p_idempotency_key;
    IF FOUND THEN
      RETURN jsonb_build_object('ok', true, 'code', 'OK', 'booking', to_jsonb(v_existing), 'duplicate', true);
    END IF;
  END IF;

  -- Normalise the slot clock so '10:00' and '10:00:00' are the same slot
  -- (the unique index compares text).
  BEGIN
    v_time := p_scheduled_time::time;
  EXCEPTION WHEN OTHERS THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_TIME');
  END;

  -- Past-date / past-time: a booking must be for a future slot.
  IF p_scheduled_date < CURRENT_DATE
     OR (p_scheduled_date = CURRENT_DATE AND v_time <= CURRENT_TIME) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PAST_SLOT');
  END IF;

  SELECT * INTO v_provider FROM public.service_providers WHERE id = p_provider_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PROVIDER_NOT_FOUND');
  END IF;
  IF NOT v_provider.is_available THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PROVIDER_UNAVAILABLE');
  END IF;

  -- Serialize all bookings for this provider+day, so the double-booking
  -- check below cannot race a concurrent insert.
  PERFORM pg_advisory_xact_lock(
    hashtext('604:service_booking:' || p_provider_id::text || ':' || p_scheduled_date::text));

  IF EXISTS (
    SELECT 1 FROM public.service_bookings
     WHERE provider_id = p_provider_id
       AND scheduled_date = p_scheduled_date
       AND scheduled_time = to_char(v_time, 'HH24:MI')
       AND status NOT IN ('cancelled')) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SLOT_TAKEN');
  END IF;

  -- Server-priced from the effective-pricing single source (397): the
  -- client never sets the price. The insert trigger still floors it at the
  -- provider minimum, as before.
  v_pricing := public.service_provider_effective_pricing(p_provider_id);
  v_price := NULLIF((v_pricing ->> 'hourly_rate'), '')::numeric;
  IF v_price IS NULL THEN
    v_price := NULLIF((v_pricing ->> 'fixed_price_min'), '')::numeric;
  END IF;

  BEGIN
    INSERT INTO public.service_bookings
      (user_id, provider_id, provider_name, category_type, status,
       description, scheduled_date, scheduled_time, address,
       address_latitude, address_longitude, estimated_price, notes,
       payment_method, payment_status, idempotency_key)
    VALUES
      (v_user, p_provider_id, v_provider.name, v_provider.category_type, 'pending',
       NULLIF(btrim(coalesce(p_description, '')), ''), p_scheduled_date, to_char(v_time, 'HH24:MI'),
       NULLIF(btrim(coalesce(p_address, '')), ''), p_address_latitude, p_address_longitude,
       v_price, NULLIF(btrim(coalesce(p_notes, '')), ''), p_payment_method, 'unpaid',
       NULLIF(btrim(coalesce(p_idempotency_key, '')), ''))
    RETURNING * INTO v_new;
  EXCEPTION WHEN unique_violation THEN
    -- The partial unique index fired under a race the advisory lock did not
    -- cover (or a duplicate idempotency key slipped in concurrently).
    IF p_idempotency_key IS NOT NULL AND btrim(p_idempotency_key) <> '' THEN
      SELECT * INTO v_existing FROM public.service_bookings
       WHERE user_id = v_user AND idempotency_key = p_idempotency_key;
      IF FOUND THEN
        RETURN jsonb_build_object('ok', true, 'code', 'OK', 'booking', to_jsonb(v_existing), 'duplicate', true);
      END IF;
    END IF;
    RETURN jsonb_build_object('ok', false, 'code', 'SLOT_TAKEN');
  END;

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'booking', to_jsonb(v_new), 'duplicate', false);
END;
$function$;
REVOKE ALL ON FUNCTION public.create_service_booking(uuid, date, text, text, text, double precision, double precision, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_service_booking(uuid, date, text, text, text, double precision, double precision, text, text, text) TO authenticated, service_role;

REVOKE INSERT ON TABLE public.service_bookings FROM authenticated;

-- ── 6b. Service bookings — drop the old overload ──────────────────────────
-- (Instinct #393.)
-- (a) The old 11-parameter overload is the BASELINE overload
-- (000_baseline.sql:7222), not a 604 overload: (uuid, text, text, date,
-- text, text, double precision, double precision, numeric, text, text).
-- It inserts with a client-supplied provider_name / category_type /
-- estimated_price and no past-date, availability or duplicate check, so
-- it bypassed every §6 guard: the only thing stopping a double booking
-- through it was the partial unique index, surfacing as a raw
-- unique_violation instead of SLOT_TAKEN. No caller uses it: the only
-- Dart caller (service_booking_repository_impl.dart) calls the 604
-- 10-parameter form by named parameter, no SQL caller exists anywhere
-- in the repo, and no edge function references it. DROP it; the 604
-- form is now the only create_service_booking overload. (Deletion
-- classification, AGENTS.md §12.1: superseded vulnerable surface with
-- a superior replacement already in place — the §6 RPC — and zero
-- callers; not dormant infrastructure, not a core-layer removal.)
DROP FUNCTION IF EXISTS public.create_service_booking(uuid, text, text, date, text, text, double precision, double precision, numeric, text, text);

-- (b) Duplicate check: already enforced server-side by the §6 function —
-- advisory lock on (provider, date) + EXISTS check returning SLOT_TAKEN
-- before the INSERT, with the partial unique index as the atomic
-- backstop and a unique_violation handler that re-checks idempotency.
-- The key is (provider_id, scheduled_date, scheduled_time): a provider
-- carries a single category_type, so provider+slot already implies
-- provider+service+slot — there is no second service per provider to
-- distinguish. The check was only non-universal while the old overload
-- bypassed it; (a) closes that bypass, so no second check is added.
-- Nothing changes here except this comment.

-- (c) Branch-scoped lookups: NOT added (Instinct #393 amendment).
-- service_bookings has no branch_id column — the baseline table never
-- had one, and service_providers carry none either (branches belong to
-- merchants; reservations.branch_id is the only bookings-side
-- precedent). The writer is not simple: no provider→branch mapping
-- exists anywhere in the schema and no writer sets branch_id, so the
-- column, its branches(id) FK and its branch-scoped index were removed
-- from 604 rather than added. The RPC takes no branch parameter (a
-- client-asserted branch would be untrusted input with nothing to
-- validate it against). The slot stays unique on (provider_id,
-- scheduled_date, scheduled_time) across branches.

-- ── 7. Restaurant reservations ─────────────────────────────────────────────
-- Old holes: createReservation inserted directly from the client with a
-- client-supplied status and a fabricated tableNumber ('T..' labels computed
-- from the hour — there is no restaurant_tables inventory anywhere in the
-- repo), and the only availability check was client-side (a 90-minute
-- window against the day's bookings). The new RPC binds user_id to
-- auth.uid(), ignores client status and tableNumber, checks the slot
-- server-side, and serializes on (merchant, day) so the overlap check cannot
-- race. The partial unique index is the atomic backstop for the identical
-- timestamp. Direct INSERT is revoked from authenticated.
-- table_number: with no table inventory to assign from, the server stores
-- NULL instead of a fabricated label. party_size is capped at 50 (no cap
-- existed before; documented assumption). A merchant row in
-- restaurant_settings with accepts_reservations = false refuses bookings;
-- a merchant with no settings row is still bookable (settings rows are only
-- created when the merchant configures them).
ALTER TABLE public.reservations
  ADD COLUMN IF NOT EXISTS idempotency_key text;

-- Branch rule (UI reviewer note + note 1186): branches are separate
-- venues, so the slot check in create_reservation is branch-scoped
-- when p_branch_id is given — two branches of one merchant may book
-- the same time. The partial unique indexes below must match that
-- rule, and a single index on (merchant_id, branch_id,
-- reservation_time) cannot bar two NULL-branch rows: Postgres treats
-- NULLs as distinct in a unique index, and NULL branch_id (the common
-- case) means merchant-wide. So there are TWO partial indexes: one
-- for branch rows on (merchant_id, branch_id, reservation_time)
-- WHERE branch_id IS NOT NULL, and one for merchant-wide rows on
-- (merchant_id, reservation_time) WHERE branch_id IS NULL, both
-- WHERE status NOT IN ('cancelled', 'no_show'). The RPC's overlap
-- check still treats NULL branch as merchant-wide under the
-- (merchant, day) advisory lock, so RPC and index agree in every
-- case. (NULLS NOT DISTINCT on a single index was considered and
-- dropped: the local pglast toolchain cannot parse it, so it is
-- unverifiable here.) No preimage check is needed for this re-keying:
-- the old single-key index was strictly stronger — any two rows
-- sharing (merchant_id, reservation_time) conflicted regardless of
-- branch — so data satisfying it satisfies both partials.
DROP INDEX IF EXISTS public.ux_reservations_merchant_time_active;
DROP INDEX IF EXISTS public.ux_reservations_merchant_time_active_null_branch;
CREATE UNIQUE INDEX IF NOT EXISTS ux_reservations_merchant_time_active
  ON public.reservations (merchant_id, branch_id, reservation_time)
  WHERE branch_id IS NOT NULL AND status NOT IN ('cancelled', 'no_show');
CREATE UNIQUE INDEX IF NOT EXISTS ux_reservations_merchant_time_active_null_branch
  ON public.reservations (merchant_id, reservation_time)
  WHERE branch_id IS NULL AND status NOT IN ('cancelled', 'no_show');

CREATE UNIQUE INDEX IF NOT EXISTS ux_reservations_idempotency
  ON public.reservations (user_id, idempotency_key)
  WHERE idempotency_key IS NOT NULL;

CREATE OR REPLACE FUNCTION public.create_reservation(
  p_merchant_id uuid,
  p_reservation_time timestamptz,
  p_party_size integer,
  p_special_requests text DEFAULT NULL,
  p_branch_id uuid DEFAULT NULL,
  p_idempotency_key text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_user uuid := auth.uid();
  v_existing public.reservations%ROWTYPE;
  v_new public.reservations%ROWTYPE;
  v_new_end timestamptz;
  v_accepts boolean;
BEGIN
  -- 604_PLATFORM_TOP_VULNS
  IF v_user IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_merchant_id IS NULL OR p_reservation_time IS NULL OR p_party_size IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_INPUT');
  END IF;
  IF p_party_size < 1 OR p_party_size > 50 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_PARTY_SIZE');
  END IF;
  IF p_reservation_time <= now() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PAST_SLOT');
  END IF;

  -- Idempotent retry: the same key returns the same reservation.
  IF p_idempotency_key IS NOT NULL AND btrim(p_idempotency_key) <> '' THEN
    SELECT * INTO v_existing FROM public.reservations
     WHERE user_id = v_user AND idempotency_key = p_idempotency_key;
    IF FOUND THEN
      RETURN jsonb_build_object('ok', true, 'code', 'OK', 'reservation', to_jsonb(v_existing), 'duplicate', true);
    END IF;
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.merchants WHERE id = p_merchant_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'MERCHANT_NOT_FOUND');
  END IF;

  SELECT accepts_reservations INTO v_accepts
    FROM public.restaurant_settings WHERE merchant_id = p_merchant_id;
  IF v_accepts IS FALSE THEN
    RETURN jsonb_build_object('ok', false, 'code', 'RESERVATIONS_DISABLED');
  END IF;

  -- Serialize all reservations for this merchant+day, so the overlap check
  -- below cannot race a concurrent insert.
  PERFORM pg_advisory_xact_lock(
    hashtext('604:reservation:' || p_merchant_id::text || ':' || (p_reservation_time::date)::text));

  -- Slot check: an active reservation overlaps the requested window. Each
  -- existing row uses its own duration_minutes (default 120); the new row
  -- uses the same default. This preserves the old client rule (one party
  -- per window) on the server, where the client cannot lie about it.
  v_new_end := p_reservation_time + interval '120 minutes';
  IF EXISTS (
    SELECT 1 FROM public.reservations r
     WHERE r.merchant_id = p_merchant_id
       AND (p_branch_id IS NULL OR r.branch_id IS NOT DISTINCT FROM p_branch_id)
       AND r.status NOT IN ('cancelled', 'no_show')
       AND r.reservation_time < v_new_end
       AND r.reservation_time + (coalesce(r.duration_minutes, 120) || ' minutes')::interval > p_reservation_time) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SLOT_TAKEN');
  END IF;

  BEGIN
    INSERT INTO public.reservations
      (user_id, merchant_id, branch_id, party_size, reservation_time,
       special_requests, status, table_number, duration_minutes, idempotency_key)
    VALUES
      (v_user, p_merchant_id, p_branch_id, p_party_size, p_reservation_time,
       NULLIF(btrim(coalesce(p_special_requests, '')), ''), 'pending', NULL, 120,
       NULLIF(btrim(coalesce(p_idempotency_key, '')), ''))
    RETURNING * INTO v_new;
  EXCEPTION WHEN unique_violation THEN
    IF p_idempotency_key IS NOT NULL AND btrim(p_idempotency_key) <> '' THEN
      SELECT * INTO v_existing FROM public.reservations
       WHERE user_id = v_user AND idempotency_key = p_idempotency_key;
      IF FOUND THEN
        RETURN jsonb_build_object('ok', true, 'code', 'OK', 'reservation', to_jsonb(v_existing), 'duplicate', true);
      END IF;
    END IF;
    RETURN jsonb_build_object('ok', false, 'code', 'SLOT_TAKEN');
  END;

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'reservation', to_jsonb(v_new), 'duplicate', false);
END;
$function$;
REVOKE ALL ON FUNCTION public.create_reservation(uuid, timestamptz, integer, text, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_reservation(uuid, timestamptz, integer, text, uuid, text) TO authenticated, service_role;

REVOKE INSERT ON TABLE public.reservations FROM authenticated;

-- ── 471 pin: re-pin reservations after the §7 access-surface change ─────
-- The §7 changes are intentional and both change the pinned snapshot: the
-- new idempotency_key column adds a column-privilege entry, and the REVOKE
-- INSERT removes authenticated's direct INSERT (creation is RPC-only via
-- create_reservation). A pin update is a deliberate, reviewed act
-- (556/563 pattern); without it cashier_policy_pin_drift() reports
-- reservations forever and the 471 pgTAP test fails at '471 r'.
INSERT INTO public.cashier_policy_pins(table_name, pin)
VALUES ('reservations', public._cashier_policy_set_md5('reservations'))
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();

-- Postcheck: no 471 pin drifts after this migration.
DO $$
BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()),
    '604: a 471 policy pin drifted (re-pin missing or incomplete)';
END $$;

-- ── 604 end ────────────────────────────────────────────────────────────────
-- What this migration deliberately does NOT do:
--  * No column-level REVOKE on rides.pickup_otp: two customer-side realtime
--    streams (delivery tracking, order-delivery ride) return full rows and
--    cannot restrict columns through the Dart stream API, so a REVOKE would
--    break them. The OTP is removed from every client entity and every
--    star-select is now explicit-column; moving those two streams to
--    explicit-column polling (or a server view) is the follow-up that would
--    let the REVOKE land safely.
--  * No working-hours enforcement on reservations: the working_hours table
--    exists for merchants but its day_of_week convention is not documented
--    in the repo; guessing it would wrongly refuse valid slots.
--  * No in-flight lockout on whatsapp_otp_verifications: pre-604 rows locked
--    before this migration keep their locked_until (the lockout is checked,
--    not cleared, by the rewritten function).
