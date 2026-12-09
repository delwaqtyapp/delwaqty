-- 1075 is 854, renumbered. Production's registry high-water is 1023 and 854 has no
-- row there, so 854 can never run: the applier refuses at or below the mark and
-- writes nothing. This file is 854's body unchanged, so the work lands above the
-- mark instead of being rescued below it. The old file stays in the tree as the
-- record of what was written; it is never applied.
--
-- Order: 18 of 18 in the renumber block; see the plan.
-- 854: the two read RPCs behind the shop's wallet page and the captain's
-- direct-orders page — 833's frozen contract.
--
-- THESE TWO NAMES EXIST ON STAGING AS STUBS, and do not exist in production at
-- all. merchant_list_open_obligations(uuid) and captain_open_obligations() were
-- created on staging as placeholders so PR #708 could mount its widgets against
-- the frozen shape; 833's contract was never migrated. That is why this file is
-- CREATE OR REPLACE and never DROP: on staging it swaps the stub bodies, in
-- production it creates the functions, and a DROP would take the staging stubs'
-- grants with it and fail outright where the function does not exist.
--
-- The shape is frozen by lib/features/provider/merchant/data/direct_payments_api.dart
-- (OpenObligation.fromRow, branch merchant-remittance-obligations) and must not
-- drift: obligation_id, order_id, order_ref, one name column, amount, currency,
-- owed_to, status, state, minutes_until_due, due_at, driver_confirmed_at,
-- merchant_confirmed_at, extension_requested_at. The name column is the only
-- difference between the two: captain_name on the shop's list, merchant_name on
-- the captain's card. A client reading the wrong one puts the captain's own name
-- where the shop's belongs, so each function returns its own and nothing else.
--
-- Nothing is computed in the app: state and minutes_until_due are the server's,
-- because a phone clock that is off would put a captain inside a window the
-- server has already closed.
--
-- Authorization, and the one deliberate silence in it: merchant_list_open_obligations
-- answers "no such merchant" and "not your merchant" with the SAME exception and
-- the same message, decided by a single predicate. Two different answers would
-- turn the RPC into a way to learn which shops exist, one uuid at a time.

-- ── the state, in one place ──────────────────────────────────────────────────
-- Vocabulary (833): a client never sees 'open'; the working states are
-- awaiting_handover and awaiting_merchant with their overdue twins, plus
-- confirmed, disputed and complaint.
--   disputed          the captain contests the amount (749 sets dispute_reason)
--   complaint         533's handoff complaint
--   confirmed         both sides confirmed the handover
--   awaiting_merchant the captain says he handed the cash over, the shop has not
--                     confirmed; overdue_merchant once due_at has passed
--   awaiting_handover the captain still holds the cash; overdue_captain once
--                     due_at has passed
-- 'locked' is in the frozen vocabulary but is NOT emitted here: it is the
-- captain's wallet lock (749's _driver_lock_state), a fact about the captain
-- rather than about this obligation, and 833's _driver_accept_state is what
-- reports it. No OpenObligation behaviour keys on it.
CREATE OR REPLACE FUNCTION public._open_obligation_state(
  p_status text,
  p_dispute_reason text,
  p_due_at timestamptz,
  p_handoff_state text,
  p_driver_confirmed_at timestamptz,
  p_merchant_confirmed_at timestamptz
) RETURNS text
LANGUAGE plpgsql STABLE
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF p_status = 'disputed' OR p_dispute_reason IS NOT NULL THEN RETURN 'disputed'; END IF;
  IF p_handoff_state = 'complaint' THEN RETURN 'complaint'; END IF;
  IF p_driver_confirmed_at IS NOT NULL AND p_merchant_confirmed_at IS NOT NULL THEN RETURN 'confirmed'; END IF;
  IF p_driver_confirmed_at IS NOT NULL THEN
    RETURN CASE WHEN p_due_at < now() THEN 'overdue_merchant' ELSE 'awaiting_merchant' END;
  END IF;
  RETURN CASE WHEN p_due_at < now() THEN 'overdue_captain' ELSE 'awaiting_handover' END;
END;
$function$;

REVOKE ALL ON FUNCTION public._open_obligation_state(text,text,timestamptz,text,timestamptz,timestamptz) FROM PUBLIC, anon, authenticated;

-- ── the shop's list ─────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.merchant_list_open_obligations(p_merchant_id uuid DEFAULT NULL)
RETURNS TABLE (
  obligation_id uuid,
  order_id uuid,
  order_ref text,
  captain_name text,
  amount numeric,
  currency text,
  owed_to text,
  status text,
  state text,
  minutes_until_due integer,
  due_at timestamptz,
  driver_confirmed_at timestamptz,
  merchant_confirmed_at timestamptz,
  extension_requested_at timestamptz
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_own uuid;
  v_m uuid;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authorized'; END IF;

  SELECT m.id INTO v_own
    FROM public.merchants m
   WHERE m.owner_user_id = v_uid
      OR EXISTS (SELECT 1 FROM public.merchant_profiles p
                  WHERE p.merchant_id = m.id AND p.user_id = v_uid)
   ORDER BY (m.owner_user_id = v_uid) DESC, m.created_at
   LIMIT 1;

  IF p_merchant_id IS NULL THEN
    v_m := v_own;
    IF v_m IS NULL THEN RAISE EXCEPTION 'not_authorized'; END IF;
  ELSE
    -- ONE predicate, deliberately: a merchant id that does not exist and a
    -- merchant id that is not the caller's both fail this check, so both raise
    -- the identical not_authorized and the call cannot be used to enumerate
    -- shops. Do not split it into "exists?" then "yours?".
    IF NOT EXISTS (
      SELECT 1 FROM public.merchants m
       WHERE m.id = p_merchant_id
         AND (m.owner_user_id = v_uid
              OR EXISTS (SELECT 1 FROM public.merchant_profiles p
                          WHERE p.merchant_id = m.id AND p.user_id = v_uid))
    ) THEN
      RAISE EXCEPTION 'not_authorized';
    END IF;
    v_m := p_merchant_id;
  END IF;

  RETURN QUERY
  SELECT ob.id,
         ob.order_id,
         CASE WHEN ob.order_id IS NULL THEN NULL ELSE upper(left(ob.order_id::text, 8)) END,
         d.full_name,
         ob.amount,
         ob.currency,
         ob.owed_to,
         ob.status,
         public._open_obligation_state(ob.status, ob.dispute_reason, ob.due_at,
                                       h.state, h.driver_confirmed_at, h.merchant_confirmed_at),
         round(EXTRACT(EPOCH FROM (ob.due_at - now())) / 60.0)::integer,
         ob.due_at,
         h.driver_confirmed_at,
         h.merchant_confirmed_at,
         CASE WHEN e.granted_at IS NULL THEN e.requested_at ELSE NULL END
    FROM public.driver_obligations ob
    LEFT JOIN public.drivers d ON d.id = ob.driver_id
    LEFT JOIN public.direct_handoffs h ON h.order_id = ob.order_id
    LEFT JOIN LATERAL (
      SELECT x.requested_at, x.granted_at
        FROM public.driver_remittance_extensions x
       WHERE x.obligation_id = ob.id
       ORDER BY x.requested_at DESC
       LIMIT 1
    ) e ON true
   WHERE ob.merchant_id = v_m
     AND ob.status = 'open'
   ORDER BY ob.due_at, ob.created_at;
END;
$function$;

REVOKE ALL ON FUNCTION public.merchant_list_open_obligations(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_list_open_obligations(uuid) TO authenticated;

-- ── the captain's list ──────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.captain_open_obligations()
RETURNS TABLE (
  obligation_id uuid,
  order_id uuid,
  order_ref text,
  merchant_name text,
  amount numeric,
  currency text,
  owed_to text,
  status text,
  state text,
  minutes_until_due integer,
  due_at timestamptz,
  driver_confirmed_at timestamptz,
  merchant_confirmed_at timestamptz,
  extension_requested_at timestamptz
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_d uuid;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authorized'; END IF;
  SELECT dr.id INTO v_d FROM public.drivers dr WHERE dr.user_id = v_uid LIMIT 1;
  IF v_d IS NULL THEN RAISE EXCEPTION 'not_authorized'; END IF;

  RETURN QUERY
  SELECT ob.id,
         ob.order_id,
         CASE WHEN ob.order_id IS NULL THEN NULL ELSE upper(left(ob.order_id::text, 8)) END,
         m.name,
         ob.amount,
         ob.currency,
         ob.owed_to,
         ob.status,
         public._open_obligation_state(ob.status, ob.dispute_reason, ob.due_at,
                                       h.state, h.driver_confirmed_at, h.merchant_confirmed_at),
         round(EXTRACT(EPOCH FROM (ob.due_at - now())) / 60.0)::integer,
         ob.due_at,
         h.driver_confirmed_at,
         h.merchant_confirmed_at,
         CASE WHEN e.granted_at IS NULL THEN e.requested_at ELSE NULL END
    FROM public.driver_obligations ob
    LEFT JOIN public.merchants m ON m.id = ob.merchant_id
    LEFT JOIN public.direct_handoffs h ON h.order_id = ob.order_id
    LEFT JOIN LATERAL (
      SELECT x.requested_at, x.granted_at
        FROM public.driver_remittance_extensions x
       WHERE x.obligation_id = ob.id
       ORDER BY x.requested_at DESC
       LIMIT 1
    ) e ON true
   WHERE ob.driver_id = v_d
     AND ob.status = 'open'
   ORDER BY ob.due_at, ob.created_at;
END;
$function$;

REVOKE ALL ON FUNCTION public.captain_open_obligations() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.captain_open_obligations() TO authenticated;

-- ── postcheck: the stubs are gone and the frozen shape is intact ────────────
-- A CREATE OR REPLACE that silently failed to replace a stub would leave #708
-- reading an empty list and calling it "nothing owed", which is the one outcome
-- the client cannot tell from the truth. So this checks the body and the result
-- column list, in order, for both functions.
--
-- The column list is read from pg_get_function_result(), not from
-- pg_attribute: RETURNS TABLE gives the function an anonymous record type with
-- typrelid = 0, so a catalog join over pg_attribute finds nothing and compares
-- NULL against the expectation. That mistake cost one CI run on this file; the
-- declared result text is the thing the client actually sees, so it is what is
-- checked here.
DO $post$
DECLARE
  v_src text;
  v_sig text;
  v_name text;
  v_at integer;
  v_pos integer;
  v_shop text[] := ARRAY['obligation_id','order_id','order_ref','captain_name','amount',
    'currency','owed_to','status','state','minutes_until_due','due_at','driver_confirmed_at',
    'merchant_confirmed_at','extension_requested_at'];
  v_capt text[] := ARRAY['obligation_id','order_id','order_ref','merchant_name','amount',
    'currency','owed_to','status','state','minutes_until_due','due_at','driver_confirmed_at',
    'merchant_confirmed_at','extension_requested_at'];
BEGIN
  FOREACH v_src IN ARRAY ARRAY[
    pg_get_functiondef('public.merchant_list_open_obligations(uuid)'::regprocedure),
    pg_get_functiondef('public.captain_open_obligations()'::regprocedure)
  ] LOOP
    IF position('_open_obligation_state' in v_src) = 0 THEN
      RAISE EXCEPTION '854 postcheck: a read RPC still looks like a stub (no state derivation in its body)';
    END IF;
  END LOOP;

  v_sig := pg_get_function_result('public.merchant_list_open_obligations(uuid)'::regprocedure);
  IF v_sig IS NULL OR position('TABLE(' in v_sig) = 0 THEN
    RAISE EXCEPTION '854 postcheck: merchant_list_open_obligations does not return TABLE(...), got %', COALESCE(v_sig, 'null');
  END IF;
  v_pos := 0;
  FOREACH v_name IN ARRAY v_shop LOOP
    v_at := position(v_name in v_sig);
    IF v_at = 0 OR v_at <= v_pos THEN
      RAISE EXCEPTION '854 postcheck: merchant_list_open_obligations is missing % or has it out of order: %', v_name, v_sig;
    END IF;
    v_pos := v_at;
  END LOOP;

  v_sig := pg_get_function_result('public.captain_open_obligations()'::regprocedure);
  IF v_sig IS NULL OR position('TABLE(' in v_sig) = 0 THEN
    RAISE EXCEPTION '854 postcheck: captain_open_obligations does not return TABLE(...), got %', COALESCE(v_sig, 'null');
  END IF;
  v_pos := 0;
  FOREACH v_name IN ARRAY v_capt LOOP
    v_at := position(v_name in v_sig);
    IF v_at = 0 OR v_at <= v_pos THEN
      RAISE EXCEPTION '854 postcheck: captain_open_obligations is missing % or has it out of order: %', v_name, v_sig;
    END IF;
    v_pos := v_at;
  END LOOP;

  -- the name column is the only difference between the two, and each carries
  -- only its own: a client reading the other one shows the captain his own name
  IF position('captain_name' in pg_get_function_result('public.captain_open_obligations()'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '854 postcheck: captain_open_obligations must not return captain_name';
  END IF;
  IF position('merchant_name' in pg_get_function_result('public.merchant_list_open_obligations(uuid)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '854 postcheck: merchant_list_open_obligations must not return merchant_name';
  END IF;
END
$post$;
