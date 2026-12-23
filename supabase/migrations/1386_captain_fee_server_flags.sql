-- 1386: the captain's door-refusal fee says whether it was paid or is held.
--
-- Number 1386 is the DB keeper's register number for this file; it replaces
-- the cancelled "1344" label the client change (#1942, merged) was reviewed
-- against. No money rule changes here and no amount moves: this file only
-- makes captain_report_customer_refused report, in its answer, the fee
-- disposition the server already decided and recorded.
--
-- Why the answer has to say it. #1942 taught the captain's screen two flags,
-- captain_fee_paid and captain_fee_held (CustomerRefusedResult.fromRow reads
-- each only on JSON boolean true; held wins over paid; both absent renders
-- exactly as before). Without them the recorded line promises "the delivery
-- fee is counted for you and the platform pays it" for every recorded
-- refusal - including the ones where nothing was posted to the captain. The
-- #1942 verdicts named the server conditions for relying on the held branch
-- (security GO 7709982029): (1) held is sent as captain_fee_held: true,
-- exact key, JSON boolean; (2) whenever the fee is not posted to the
-- captain's ledger held is true, and the neither-flag answer is sent only
-- when the fee was actually paid; (3) the held answer keeps the recorded
-- semantics (ok true, code OK); (4) paid and held are mutually exclusive.
-- This file is written to those four conditions, and the pgTAP file beside
-- it asserts each one.
--
-- The disposition already exists server-side; nothing here invents one:
--
--   * The 2-arg form is the one every build in the tree calls
--     (reportCustomerRefused sends p_order_id and p_note only). 1338 F made
--     it move NO money - it cannot know whether the captain already holds
--     the fee in cash, so it records the incident as 'unrecorded',
--     captain_compensation 0, and the fee waits for the person who settles
--     unrecorded incidents by hand. A fee that was not posted and waits on
--     a person is held, so this form's OK answer now says
--     captain_fee_held: true, captain_fee_paid: false - including when the
--     customer had prepaid (v_paid keeps the fee out of the refund, but
--     still posts nothing to the captain) and when the order's fee is 0
--     (nothing posted; held is the answer that promises less).
--
--   * The 3-arg form is told whether the fee was collected, and both of its
--     branches post the captain's earning before answering: 'refusal_fee'
--     (fee less commission, 1339's type) when he collected the cash,
--     'cancellation_compensation' (the full fee, platform-borne) when the
--     customer walked away. Posted is paid, so its OK answer says
--     captain_fee_paid: true, captain_fee_held: false.
--
--   * A repeat tap answers ALREADY_REPORTED from the first report's
--     incident. Its flags are read off that incident's
--     refusal_fee_collection (1338's column): 'collected' and
--     'not_collected' both posted an earning when the first report was
--     made, so paid; 'unrecorded' posted nothing, so held. The expression
--     is built as paid / NOT paid, so the two flags cannot both be true,
--     and an unrecorded first report answered through the 3-arg form still
--     says held - the repeat posts nothing either. One limit, pre-existing
--     and not created here: a hand settlement that posts an earning without
--     updating the incident's refusal_fee_collection is invisible to this
--     answer, exactly as it is invisible to the incident record itself.
--
--   * Every refusal answer (ok false: DELIVERY_PROVEN, DELIVERY_FEE_MISSING,
--     FORBIDDEN, and the rest) carries neither key. No fee disposition
--     exists on those paths - the delivery was proven, or nothing was
--     recorded - and the screen renders its failure/proven line, never the
--     paid promise. Absence there is "not applicable", which is what the
--     client's false defaults already mean.
--
-- Shape: anchored patches on the live bodies, pinned by md5 and length
-- before and after (the 1339 pattern), so every byte outside the four
-- anchors per signature is the body the chain already runs. The live
-- 2-arg body is the one 1338's postcheck pins (5ce33defba6b7e229cd0595197799c09 / 7978); the live
-- 3-arg body is 1338's (a5937e2b / 12312) as 1339's single anchored replace
-- leaves it (3d59a311ed58c629d6e73dfc9456ff73 / 12319, the pin 1339's own rollback names). A body
-- that moved since aborts this file instead of being patched on top of a
-- body it was not written against. The rollback restores both bodies
-- byte-for-byte and proves it against these same pins.
--
-- What this file does NOT do: it does not pay a held fee, release one, or
-- add a door that does; it does not send p_fee_collected from the app (the
-- shipped client still calls the 2-arg form, so every refusal it files is
-- held until a person settles it or the app learns to answer the cash
-- question); and it does not touch the refund, the finalizer, the incident
-- write, or any amount. fee_collected keeps its legacy meaning per
-- signature (the customer's payment_status on the 2-arg form,
-- p_fee_collected on the 3-arg form) - renaming it is a client-visible
-- change this file does not smuggle in.

-- ─────────────── A. the 2-arg form: recorded, unpaid, held ───────────────
DO $fee2$
DECLARE
  v_def text; v_md5 text; v_len integer; v_n integer;
  c_decl_old constant text := $lit$  v_existing uuid;
BEGIN$lit$;
  c_decl_new constant text := $lit$  v_existing uuid;
  v_existing_collection text;
BEGIN$lit$;
  c_already_a_old constant text := $lit$    SELECT i.id INTO v_existing
      FROM public.delivery_incidents i
     WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
       AND i.reporter_user_id = v_uid
     LIMIT 1;
    IF v_existing IS NOT NULL THEN
      RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                                'duplicate', true, 'incident_id', v_existing,
                                'status', v_order.status);
    END IF;$lit$;
  c_already_a_new constant text := $lit$    SELECT i.id, i.refusal_fee_collection INTO v_existing, v_existing_collection
      FROM public.delivery_incidents i
     WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
       AND i.reporter_user_id = v_uid
     LIMIT 1;
    IF v_existing IS NOT NULL THEN
      -- 1386: a repeat tap reports the first report's fee disposition, read off
      -- the incident that recorded it. Collected and not_collected both posted
      -- an earning when the report was first made; anything else (unrecorded)
      -- posted nothing and the fee still waits on a person.
      RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                                'duplicate', true, 'incident_id', v_existing,
                                'captain_fee_paid', coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                                'captain_fee_held', NOT coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                                'status', v_order.status);
    END IF;$lit$;
  c_already_b_old constant text := $lit$  SELECT i.id INTO v_existing
    FROM public.delivery_incidents i
   WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
   LIMIT 1;
  IF v_existing IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                              'duplicate', true, 'incident_id', v_existing,
                              'status', v_order.status);
  END IF;$lit$;
  c_already_b_new constant text := $lit$  SELECT i.id, i.refusal_fee_collection INTO v_existing, v_existing_collection
    FROM public.delivery_incidents i
   WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
   LIMIT 1;
  IF v_existing IS NOT NULL THEN
    -- 1386: same disposition as the repeat-authorization answer above, from
    -- the same incident row: posted when the first report posted it, held
    -- while it is still unrecorded.
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                              'duplicate', true, 'incident_id', v_existing,
                              'captain_fee_paid', coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                              'captain_fee_held', NOT coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                              'status', v_order.status);
  END IF;$lit$;
  c_ok_old constant text := $lit$  RETURN jsonb_build_object(
    'ok', true, 'code', 'OK', 'status', 'cancelled',
    'incident_id', v_incident,
    'fee_collected', v_paid,
    'refunded', v_credited,
    'delivery_fee_kept', case when v_paid then v_fee else 0 end,
    'captain_compensation', 0,
    'fee_collection', 'unrecorded',
    'driver_id', v_driver);$lit$;
  c_ok_new constant text := $lit$  -- 1386: this path posts nothing to the captain (1338 F), so the fee is
  -- held: recorded, unpaid, waiting on the person who settles unrecorded
  -- incidents by hand. The client must not promise it yet.
  RETURN jsonb_build_object(
    'ok', true, 'code', 'OK', 'status', 'cancelled',
    'incident_id', v_incident,
    'fee_collected', v_paid,
    'refunded', v_credited,
    'delivery_fee_kept', case when v_paid then v_fee else 0 end,
    'captain_compensation', 0,
    'fee_collection', 'unrecorded',
    'captain_fee_paid', false,
    'captain_fee_held', true,
    'driver_id', v_driver);$lit$;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.captain_report_customer_refused(uuid,text)'::regprocedure;
  IF v_md5 = '281d6f97924099d10585448cc4670242' AND v_len = 9373 THEN
    RETURN; -- 1386 already applied to this body
  END IF;
  IF v_md5 IS DISTINCT FROM '5ce33defba6b7e229cd0595197799c09' OR v_len IS DISTINCT FROM 7978 THEN
    RAISE EXCEPTION '1386: captain_report_customer_refused(uuid,text) is md5 % length %, not the live body this file was written against (5ce33defba6b7e229cd0595197799c09 / 7978); refusing to patch a body it did not pin', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef('public.captain_report_customer_refused(uuid,text)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, c_decl_old, ''))) / length(c_decl_old);
  IF v_n <> 1 THEN RAISE EXCEPTION '1386: anchor c_decl_old occurs % times in captain_report_customer_refused(uuid,text), expected exactly 1', v_n; END IF;
  v_def := replace(v_def, c_decl_old, c_decl_new);
  v_n := (length(v_def) - length(replace(v_def, c_already_a_old, ''))) / length(c_already_a_old);
  IF v_n <> 1 THEN RAISE EXCEPTION '1386: anchor c_already_a_old occurs % times in captain_report_customer_refused(uuid,text), expected exactly 1', v_n; END IF;
  v_def := replace(v_def, c_already_a_old, c_already_a_new);
  v_n := (length(v_def) - length(replace(v_def, c_already_b_old, ''))) / length(c_already_b_old);
  IF v_n <> 1 THEN RAISE EXCEPTION '1386: anchor c_already_b_old occurs % times in captain_report_customer_refused(uuid,text), expected exactly 1', v_n; END IF;
  v_def := replace(v_def, c_already_b_old, c_already_b_new);
  v_n := (length(v_def) - length(replace(v_def, c_ok_old, ''))) / length(c_ok_old);
  IF v_n <> 1 THEN RAISE EXCEPTION '1386: anchor c_ok_old occurs % times in captain_report_customer_refused(uuid,text), expected exactly 1', v_n; END IF;
  v_def := replace(v_def, c_ok_old, c_ok_new);
  EXECUTE v_def;
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.captain_report_customer_refused(uuid,text)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '281d6f97924099d10585448cc4670242' OR v_len IS DISTINCT FROM 9373 THEN
    RAISE EXCEPTION '1386 postcheck: captain_report_customer_refused(uuid,text) is md5 % length %, not the body this file writes (281d6f97924099d10585448cc4670242 / 9373)', v_md5, v_len;
  END IF;
END $fee2$;

-- ─────────────── B. the 3-arg form: posted before it answers, paid ──────
DO $fee3$
DECLARE
  v_def text; v_md5 text; v_len integer; v_n integer;
  c_decl_old constant text := $lit$  v_existing uuid;
  v_captain_uid uuid;
BEGIN$lit$;
  c_decl_new constant text := $lit$  v_existing uuid;
  v_existing_collection text;
  v_captain_uid uuid;
BEGIN$lit$;
  c_already_a_old constant text := $lit$    SELECT i.id INTO v_existing
      FROM public.delivery_incidents i
     WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
       AND i.reporter_user_id = v_uid
     LIMIT 1;
    IF v_existing IS NOT NULL THEN
      RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                                'duplicate', true, 'incident_id', v_existing,
                                'status', v_order.status);
    END IF;$lit$;
  c_already_a_new constant text := $lit$    SELECT i.id, i.refusal_fee_collection INTO v_existing, v_existing_collection
      FROM public.delivery_incidents i
     WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
       AND i.reporter_user_id = v_uid
     LIMIT 1;
    IF v_existing IS NOT NULL THEN
      -- 1386: a repeat tap reports the first report's fee disposition, read off
      -- the incident that recorded it. Collected and not_collected both posted
      -- an earning when the report was first made; anything else (unrecorded)
      -- posted nothing and the fee still waits on a person.
      RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                                'duplicate', true, 'incident_id', v_existing,
                                'captain_fee_paid', coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                                'captain_fee_held', NOT coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                                'status', v_order.status);
    END IF;$lit$;
  c_already_b_old constant text := $lit$  SELECT i.id INTO v_existing
    FROM public.delivery_incidents i
   WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
   LIMIT 1;
  IF v_existing IS NOT NULL THEN
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                              'duplicate', true, 'incident_id', v_existing,
                              'status', v_order.status);
  END IF;$lit$;
  c_already_b_new constant text := $lit$  SELECT i.id, i.refusal_fee_collection INTO v_existing, v_existing_collection
    FROM public.delivery_incidents i
   WHERE i.order_id = p_order_id AND i.kind = 'customer_refused'
   LIMIT 1;
  IF v_existing IS NOT NULL THEN
    -- 1386: same disposition as the repeat-authorization answer above, from
    -- the same incident row: posted when the first report posted it, held
    -- while it is still unrecorded.
    RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_REPORTED',
                              'duplicate', true, 'incident_id', v_existing,
                              'captain_fee_paid', coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                              'captain_fee_held', NOT coalesce(v_existing_collection IN ('collected', 'not_collected'), false),
                              'status', v_order.status);
  END IF;$lit$;
  c_ok_old constant text := $lit$  RETURN jsonb_build_object(
    'ok', true, 'code', 'OK', 'status', 'cancelled',
    'incident_id', v_incident,
    'fee_collected', p_fee_collected,
    'refunded', v_credited,
    'delivery_fee_kept', case when v_paid then v_fee else 0 end,
    'captain_amount', CASE WHEN p_fee_collected THEN v_fee - v_commission ELSE v_fee END,
    'commission_debt', CASE WHEN p_fee_collected THEN v_commission ELSE 0 END,
    'driver_id', v_driver);$lit$;
  c_ok_new constant text := $lit$  -- 1386: both branches above posted the captain's earning before this
  -- answer (refusal_fee when he collected the cash, cancellation_compensation
  -- when the platform guarantees it), so the fee is paid, never held, here.
  RETURN jsonb_build_object(
    'ok', true, 'code', 'OK', 'status', 'cancelled',
    'incident_id', v_incident,
    'fee_collected', p_fee_collected,
    'refunded', v_credited,
    'delivery_fee_kept', case when v_paid then v_fee else 0 end,
    'captain_amount', CASE WHEN p_fee_collected THEN v_fee - v_commission ELSE v_fee END,
    'commission_debt', CASE WHEN p_fee_collected THEN v_commission ELSE 0 END,
    'captain_fee_paid', true,
    'captain_fee_held', false,
    'driver_id', v_driver);$lit$;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure;
  IF v_md5 = 'a1d89fa3cbac0866bacf8b0952aff41b' AND v_len = 13734 THEN
    RETURN; -- 1386 already applied to this body
  END IF;
  IF v_md5 IS DISTINCT FROM '3d59a311ed58c629d6e73dfc9456ff73' OR v_len IS DISTINCT FROM 12319 THEN
    RAISE EXCEPTION '1386: captain_report_customer_refused(uuid,text,boolean) is md5 % length %, not the live body this file was written against (3d59a311ed58c629d6e73dfc9456ff73 / 12319); refusing to patch a body it did not pin', v_md5, v_len;
  END IF;
  v_def := pg_get_functiondef('public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, c_decl_old, ''))) / length(c_decl_old);
  IF v_n <> 1 THEN RAISE EXCEPTION '1386: anchor c_decl_old occurs % times in captain_report_customer_refused(uuid,text,boolean), expected exactly 1', v_n; END IF;
  v_def := replace(v_def, c_decl_old, c_decl_new);
  v_n := (length(v_def) - length(replace(v_def, c_already_a_old, ''))) / length(c_already_a_old);
  IF v_n <> 1 THEN RAISE EXCEPTION '1386: anchor c_already_a_old occurs % times in captain_report_customer_refused(uuid,text,boolean), expected exactly 1', v_n; END IF;
  v_def := replace(v_def, c_already_a_old, c_already_a_new);
  v_n := (length(v_def) - length(replace(v_def, c_already_b_old, ''))) / length(c_already_b_old);
  IF v_n <> 1 THEN RAISE EXCEPTION '1386: anchor c_already_b_old occurs % times in captain_report_customer_refused(uuid,text,boolean), expected exactly 1', v_n; END IF;
  v_def := replace(v_def, c_already_b_old, c_already_b_new);
  v_n := (length(v_def) - length(replace(v_def, c_ok_old, ''))) / length(c_ok_old);
  IF v_n <> 1 THEN RAISE EXCEPTION '1386: anchor c_ok_old occurs % times in captain_report_customer_refused(uuid,text,boolean), expected exactly 1', v_n; END IF;
  v_def := replace(v_def, c_ok_old, c_ok_new);
  EXECUTE v_def;
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'a1d89fa3cbac0866bacf8b0952aff41b' OR v_len IS DISTINCT FROM 13734 THEN
    RAISE EXCEPTION '1386 postcheck: captain_report_customer_refused(uuid,text,boolean) is md5 % length %, not the body this file writes (a1d89fa3cbac0866bacf8b0952aff41b / 13734)', v_md5, v_len;
  END IF;
END $fee3$;

-- ─────────────── C. postchecks ───────────────────────────────────────────
DO $post$
DECLARE v_def text; v_md5 text; v_len integer;
BEGIN
  -- the bodies are exactly the ones this file writes, pins above notwithstanding:
  -- a pin that only the patch block reads would let a later statement in this
  -- file drift a body and still pass its own block.
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.captain_report_customer_refused(uuid,text)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '281d6f97924099d10585448cc4670242' OR v_len IS DISTINCT FROM 9373 THEN
    RAISE EXCEPTION '1386 postcheck: the 2-arg refusal report is md5 % length %, not the body this file wrote (281d6f97924099d10585448cc4670242 / 9373)', v_md5, v_len;
  END IF;
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'a1d89fa3cbac0866bacf8b0952aff41b' OR v_len IS DISTINCT FROM 13734 THEN
    RAISE EXCEPTION '1386 postcheck: the 3-arg refusal report is md5 % length %, not the body this file wrote (a1d89fa3cbac0866bacf8b0952aff41b / 13734)', v_md5, v_len;
  END IF;

  -- both signatures carry both keys, and the 2-arg form still moves no money:
  -- a flag that arrived by quietly paying on the old-build path would be the
  -- double-pay 1338 F refused, wearing this file's number.
  v_def := pg_get_functiondef('public.captain_report_customer_refused(uuid,text)'::regprocedure);
  IF position('''captain_fee_held'', true' in v_def) = 0
     OR position('''captain_fee_paid'', false' in v_def) = 0 THEN
    RAISE EXCEPTION '1386 postcheck: the 2-arg answer does not say held';
  END IF;
  IF position('driver_earnings' in v_def) > 0 THEN
    RAISE EXCEPTION '1386 postcheck: the 2-arg refusal report now writes driver_earnings; the old-build path must pay nothing';
  END IF;
  v_def := pg_get_functiondef('public.captain_report_customer_refused(uuid,text,boolean)'::regprocedure);
  IF position('''captain_fee_paid'', true' in v_def) = 0
     OR position('''captain_fee_held'', false' in v_def) = 0 THEN
    RAISE EXCEPTION '1386 postcheck: the 3-arg answer does not say paid';
  END IF;
  IF position('''refusal_fee''' in v_def) = 0
     OR position('''cancellation_compensation''' in v_def) = 0 THEN
    RAISE EXCEPTION '1386 postcheck: the 3-arg refusal report no longer posts both earning branches, so paid would be a claim without a posting';
  END IF;

  -- the doors stay shut to anon and open to authenticated, as 849/1338 left them
  IF has_function_privilege('anon', 'public.captain_report_customer_refused(uuid,text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.captain_report_customer_refused(uuid,text,boolean)', 'EXECUTE') THEN
    RAISE EXCEPTION '1386 postcheck: anon can execute a refusal report';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.captain_report_customer_refused(uuid,text)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.captain_report_customer_refused(uuid,text,boolean)', 'EXECUTE') THEN
    RAISE EXCEPTION '1386 postcheck: authenticated cannot execute a refusal report';
  END IF;
END $post$;
