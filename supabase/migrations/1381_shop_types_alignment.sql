-- 1381: shop-types alignment (number issued 2026-12-14 by the acting
-- DB keeper, DB-KEEPER-LEDGER.md; requested on issue #1933):
-- shop-types alignment - the cashier offers every cashier type, a strange
-- type is refused loudly, and "حاجة تانية" becomes an admin-approved request.
--
-- DRAFT from build lane A (shop-types alignment), written against master
-- 78b319ee; re-verified on master 816b0553 (2026-12-14, lane B3): the
-- 796/1207/445/371 blobs are byte-identical on both masters, so the
-- pre-image pin below is unchanged. Hold-fix re-verified on master
-- da1540f4 (2026-12-14, lane F2-1935): section 4 gains the decision's
-- _admin_write_scope conjunct and section 6 pins its token; the section 1
-- body and both pins are unchanged (recomputed, see lane report).
-- Numbered form: this file is 1381_shop_types_alignment.sql, the test is
-- supabase/tests/1381_shop_types_alignment_test.sql, and the
-- DEPENDENCIES.txt line below is in place.
--
-- DEPENDENCIES.txt line:
--   1381 requires 796 1207 356 655
-- (796 created cashier_create_shop; 1207 installed the is_cashier_type body
-- this migration calls; 356/655 are 1035's declared deps for the admin
-- permission helpers mirrored here.)
--
-- WHY. Three measured mismatches on master 78b319ee (blobs verified
-- 2026-12-14 18:15 EET):
--   * is_cashier_type (1207:103-116) classifies 29 cashier types, but
--     cashier_create_shop (796:61-64) whitelists 14. The other 16 cashier
--     types (pharmacy, meat, seafood, clothing, perfumes, petShop, ...)
--     can never be stored by a cashier signup.
--   * 796:79-82 converts any value outside the whitelist to 'general'
--     silently. A mis-typed shop is indistinguishable from a chosen one,
--     and a client bug that sends 'petshop' instead of 'petShop' stores
--     'general' with no signal anywhere.
--   * 'other' is whitelisted and offered on the screen, but 'other' is a
--     simple-service type (445): the staff gates call is_cashier_type on
--     the shop's current type and refuse every staff shift and sale at
--     such a shop. The screen was manufacturing shops that cannot sell
--     with staff.
--
-- WHAT.
--   1. cashier_create_shop keeps its signature, locks, idempotency and
--      license behaviour. Only the type gate changes: the local 14-value
--      array and the silent fallback are replaced by
--      public.is_cashier_type(v_type) - the same predicate the 445 staff
--      gates call, so "the screen offers it", "the server stores it" and
--      "the staff gates accept it" are one list by construction. A value
--      that is not a cashier type returns
--      {ok:false, reason:'TYPE_NOT_CASHIER'} and creates nothing.
--      Validation stays before the existing-shop lookup, as in 796: a
--      retry after a lost answer resends the same valid type, and a
--      strange value is refused even when a shop already exists.
--   2. shop_type_requests: the written activity of a shop whose type is
--      not in the list, recorded for admin approval. RPC-written only
--      (the 428 suggestions v2 shape): no client INSERT/UPDATE/DELETE
--      grant at all, owners read their own rows through a SELECT policy
--      with column grants that exclude reviewed_by. The suggestions table
--      cannot carry this: it has no merchant link, its app_role CHECK has
--      no cashier value, and shop creation + request recording must be one
--      call, not two that can half-fail.
--   3. cashier_create_shop_with_type_request(p_name, p_requested_type):
--      creates the shop as 'general' (a cashier type, so the shop sells
--      and passes the staff gates while it waits) and records the request
--      in the same call. Idempotent like 796: a retry returns the same
--      shop and the same pending request. After a rejection the owner may
--      ask again; the partial unique index allows exactly one pending
--      request per merchant.
--   4. admin_list_shop_type_requests / admin_decide_shop_type_request,
--      gated exactly like 1035's admin_set_merchant_status
--      (admin_has_permission('MERCHANT_EDIT'), then _admin_write_scope +
--      admin_has_row_permission on the merchant's region), every decision
--      written to log_admin_action. Approval flips merchants.type to the
--      approved value. Approval into a value is_cashier_type refuses -
--      an unknown slug or a simple-service type - is refused by name and
--      the request stays pending. The list is region-scoped like 371's
--      merchant list (is_admin_for_region over _ops_scope_region of the
--      merchant's region) plus the same row-permission conjunct the
--      decision takes, so the queue shows exactly the requests the
--      caller could decide - a region-scoped admin never reads another
--      region's shop names or written activities (B1, fixed 2026-12-14
--      before numbering; pgTAP section H2 pins it). The list also
--      carries the decision's _admin_write_scope conjunct verbatim: an
--      unplaced merchant (NULL region) stays invisible to every admin
--      except owner/country-level, including an admin assigned
--      scope='self' at the root, whom the 371 coalesce-to-root pattern
--      alone would let through while the decision refuses the same row
--      (security review 7711250972 on 04d8eb1e; pgTAP section H3 pins
--      the unplaced case).
--
-- BOUNDARY, stated plainly: approval can only flip a shop to a type value
-- that already exists in merchants_type_check. A genuinely new type value
-- still needs a numbered migration that adds it to the CHECK and to the
-- 445 partition together (1207 is the template). Making type values
-- admin-panel data is the phase-2 registry and is deliberately not this
-- migration. What the admin panel gains here is the queue, the decision,
-- and the flip - no programming per request for any type the platform
-- already knows.
--
-- MERGE ORDER. PR #1935 (the client) must not merge before this migration
-- is added to it. The new client against the old server would send types
-- like 'pharmacy' into 796's silent fallback and store 'general' - the
-- defect this migration removes. Server first, or the same merge.
--
-- The pre-image pin below is 796's installed body (md5
-- 4d431d7a1ef120029ee7a5127b4af2ef, length 2570, the pin 796's own
-- rollback carries). A database holding a different body aborts before
-- any mutation: the function was revised somewhere and that revision
-- needs its own alignment.
--
-- No top-level BEGIN/COMMIT: the applier wraps the batch.
-- Rollback: rollback/<number>_shop_types_alignment_rollback.sql (draft
-- alongside this file in the lane report).

DO $pre$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.cashier_create_shop(text, text)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION 'shop_types_alignment: cashier_create_shop is missing - schema drift, aborting before any mutation';
  END IF;
  IF md5(v_src) <> '4d431d7a1ef120029ee7a5127b4af2ef' OR length(v_src) <> 2570 THEN
    RAISE EXCEPTION 'shop_types_alignment: cashier_create_shop body drifted from the 796 pre-image (md5 %, length %), aborting before any mutation',
      md5(v_src), length(v_src);
  END IF;
  IF to_regclass('public.shop_type_requests') IS NOT NULL
     OR to_regprocedure('public.cashier_create_shop_with_type_request(text,text)') IS NOT NULL
     OR to_regprocedure('public.admin_list_shop_type_requests(text,integer,integer)') IS NOT NULL
     OR to_regprocedure('public.admin_decide_shop_type_request(uuid,boolean,text,text)') IS NOT NULL THEN
    RAISE EXCEPTION 'shop_types_alignment: request objects already exist; aborting';
  END IF;
END
$pre$;

-- ─── 1. cashier_create_shop: the type gate becomes is_cashier_type ───────
CREATE OR REPLACE FUNCTION public.cashier_create_shop(p_name text, p_type text DEFAULT 'general'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_name text;
  v_type text;
  v_shop uuid;
  v_email text;
  v_phone text;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.users u WHERE u.id = v_uid AND u.account_status = 'active') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'ACCOUNT_NOT_ACTIVE');
  END IF;

  v_name := btrim(COALESCE(p_name, ''));
  IF length(v_name) < 2 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'NAME_REQUIRED');
  END IF;
  v_name := left(v_name, 80);

  -- The whitelist is is_cashier_type itself, the predicate the 445 staff
  -- gates call: a type the server stores is a type staff can sell under,
  -- by construction. Anything else is refused by name. The 796 fallback
  -- to 'general' is gone: it stored mis-typed shops silently, and a
  -- client typo ('petshop' for 'petShop') must surface, not store.
  v_type := btrim(COALESCE(p_type, ''));
  IF NOT public.is_cashier_type(v_type) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'TYPE_NOT_CASHIER');
  END IF;

  -- One cashier shop per account. The lock makes two concurrent taps (or a
  -- retry after a lost answer) return the same row instead of two shops.
  PERFORM pg_catalog.pg_advisory_xact_lock(hashtext('cashier_shop:' || v_uid::text)::bigint);
  -- _cashier_grant() serializes on the per-user license key, not on this one, so
  -- a payment and a creation for the same account could each read before the
  -- other committed: the grant's merchant loop would see no shop, this insert's
  -- license trigger would see no active user license, and both would commit with
  -- the shop unlicensed and LICENSE_REQUIRED forever after. Take that key too,
  -- always after the shop key, so the two paths run in one order. The grant never
  -- takes the shop key, so this order cannot deadlock.
  PERFORM pg_catalog.pg_advisory_xact_lock(hashtext('cashier_user_lic:' || v_uid::text)::bigint);
  SELECT m.id INTO v_shop
    FROM public.merchants m
   WHERE m.owner_user_id = v_uid
   ORDER BY m.created_at
   LIMIT 1;
  IF FOUND THEN
    RETURN jsonb_build_object('ok', true, 'shop_id', v_shop, 'created', false);
  END IF;

  SELECT u.email, u.phone INTO v_email, v_phone FROM public.users u WHERE u.id = v_uid;

  INSERT INTO public.merchants (owner_user_id, name, type, status, is_open, email, phone)
  VALUES (v_uid, v_name, v_type, 'pending', false, v_email, v_phone)
  RETURNING id INTO v_shop;

  -- Same label cashier_register_account() writes, so the account is a cashier
  -- account whichever call comes first.
  INSERT INTO public.cashier_accounts (user_id) VALUES (v_uid) ON CONFLICT DO NOTHING;

  RETURN jsonb_build_object('ok', true, 'shop_id', v_shop, 'created', true);
END;
$function$;

REVOKE ALL ON FUNCTION public.cashier_create_shop(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_create_shop(text, text) TO authenticated;

-- ─── 2. shop_type_requests: the written activity, awaiting a decision ───
CREATE TABLE public.shop_type_requests (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  user_id uuid NOT NULL,
  merchant_id uuid NOT NULL,
  requested_name text NOT NULL,
  status text DEFAULT 'pending'::text NOT NULL,
  approved_type text,
  review_note text,
  reviewed_by uuid,
  reviewed_at timestamp with time zone,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  updated_at timestamp with time zone,
  CONSTRAINT shop_type_requests_pkey PRIMARY KEY (id),
  CONSTRAINT shop_type_requests_user_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE,
  CONSTRAINT shop_type_requests_merchant_fkey FOREIGN KEY (merchant_id) REFERENCES public.merchants(id) ON DELETE CASCADE,
  CONSTRAINT shop_type_requests_reviewer_fkey FOREIGN KEY (reviewed_by) REFERENCES public.users(id) ON DELETE SET NULL,
  CONSTRAINT shop_type_requests_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'approved'::text, 'rejected'::text]))),
  CONSTRAINT shop_type_requests_name_len CHECK ((char_length(btrim(requested_name)) BETWEEN 2 AND 80)),
  CONSTRAINT shop_type_requests_approved_shape CHECK (((status = 'approved') = (approved_type IS NOT NULL)))
);

-- One open question per shop. A decided request frees the slot, so a
-- rejected owner can ask again without an admin cleanup step.
CREATE UNIQUE INDEX shop_type_requests_one_pending_per_merchant
  ON public.shop_type_requests (merchant_id) WHERE status = 'pending';
CREATE INDEX shop_type_requests_status_created
  ON public.shop_type_requests (status, created_at);

ALTER TABLE public.shop_type_requests ENABLE ROW LEVEL SECURITY;

-- Owners read their own requests. There is deliberately no INSERT, UPDATE
-- or DELETE policy and no such grant: rows are created by
-- cashier_create_shop_with_type_request and decided by
-- admin_decide_shop_type_request, both SECURITY DEFINER, so a client
-- cannot forge a status, a reviewer or a backdated request.
CREATE POLICY shop_type_requests_owner_read ON public.shop_type_requests
  FOR SELECT TO authenticated
  USING (user_id = auth.uid());

REVOKE ALL ON TABLE public.shop_type_requests FROM PUBLIC, anon, authenticated;
-- Column-granted like suggestions (428 v2): reviewed_by is internal and
-- stays out of the owner's read. The decision itself (status,
-- approved_type, review_note, reviewed_at) is the owner's to see.
GRANT SELECT (id, user_id, merchant_id, requested_name, status, approved_type,
              review_note, reviewed_at, created_at)
  ON public.shop_type_requests TO authenticated;

-- ─── 3. create the shop and record the request in one call ──────────────
CREATE OR REPLACE FUNCTION public.cashier_create_shop_with_type_request(p_name text, p_requested_type text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_name text;
  v_requested text;
  v_shop uuid;
  v_req uuid;
  v_created boolean := false;
  v_email text;
  v_phone text;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.users u WHERE u.id = v_uid AND u.account_status = 'active') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'ACCOUNT_NOT_ACTIVE');
  END IF;

  v_name := btrim(COALESCE(p_name, ''));
  IF length(v_name) < 2 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'NAME_REQUIRED');
  END IF;
  v_name := left(v_name, 80);

  v_requested := btrim(COALESCE(p_requested_type, ''));
  IF length(v_requested) < 2 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'REQUESTED_TYPE_REQUIRED');
  END IF;
  v_requested := left(v_requested, 80);

  -- Same lock pair, same order as cashier_create_shop: the two creation
  -- paths serialize against each other and against _cashier_grant().
  PERFORM pg_catalog.pg_advisory_xact_lock(hashtext('cashier_shop:' || v_uid::text)::bigint);
  PERFORM pg_catalog.pg_advisory_xact_lock(hashtext('cashier_user_lic:' || v_uid::text)::bigint);
  SELECT m.id INTO v_shop
    FROM public.merchants m
   WHERE m.owner_user_id = v_uid
   ORDER BY m.created_at
   LIMIT 1;
  IF NOT FOUND THEN
    SELECT u.email, u.phone INTO v_email, v_phone FROM public.users u WHERE u.id = v_uid;

    -- 'general' is a cashier type: the shop sells and passes the staff
    -- gates while its real type waits for the admin. Storing the written
    -- activity as the type is not an option - merchants_type_check does
    -- not know it - and 'other' would strand the shop at the staff gates.
    INSERT INTO public.merchants (owner_user_id, name, type, status, is_open, email, phone)
    VALUES (v_uid, v_name, 'general', 'pending', false, v_email, v_phone)
    RETURNING id INTO v_shop;
    v_created := true;

    INSERT INTO public.cashier_accounts (user_id) VALUES (v_uid) ON CONFLICT DO NOTHING;
  END IF;

  -- Idempotent: a retry after a lost answer returns the pending request
  -- already before the admin, whatever text the retry carried.
  SELECT r.id INTO v_req
    FROM public.shop_type_requests r
   WHERE r.merchant_id = v_shop AND r.status = 'pending';
  IF NOT FOUND THEN
    INSERT INTO public.shop_type_requests (user_id, merchant_id, requested_name)
    VALUES (v_uid, v_shop, v_requested)
    RETURNING id INTO v_req;
  END IF;

  RETURN jsonb_build_object('ok', true, 'shop_id', v_shop, 'created', v_created,
                            'type_request_id', v_req, 'type_request_status', 'pending');
END;
$function$;

REVOKE ALL ON FUNCTION public.cashier_create_shop_with_type_request(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_create_shop_with_type_request(text, text) TO authenticated;

-- ─── 4. the admin queue ──────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_list_shop_type_requests(p_status text DEFAULT 'pending'::text, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_limit integer := LEAST(GREATEST(COALESCE(p_limit, 50), 1), 200);
  v_offset integer := GREATEST(COALESCE(p_offset, 0), 0);
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not authenticated' USING ERRCODE = '28000';
  END IF;
  IF NOT public.admin_has_permission('MERCHANT_EDIT') THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_status IS NULL OR p_status NOT IN ('pending', 'approved', 'rejected') THEN
    RAISE EXCEPTION 'Invalid request status: %', COALESCE(p_status, '(null)');
  END IF;

  RETURN (
    SELECT COALESCE(jsonb_agg(entry ORDER BY created_at), '[]'::jsonb)
      FROM (
        SELECT jsonb_build_object(
                 'id', r.id,
                 'merchant_id', r.merchant_id,
                 'merchant_name', m.name,
                 'merchant_type', m.type,
                 'requested_name', r.requested_name,
                 'status', r.status,
                 'approved_type', r.approved_type,
                 'review_note', r.review_note,
                 'created_at', r.created_at,
                 'reviewed_at', r.reviewed_at) AS entry,
               r.created_at
          FROM public.shop_type_requests r
          JOIN public.merchants m ON m.id = r.merchant_id
         WHERE r.status = p_status
           -- Region scope, the 371 pattern: 371 exists because an
           -- unscoped admin list exposed every merchant to a
           -- region-scoped admin. The same leak here would hand any
           -- MERCHANT_EDIT holder every region's shop names and written
           -- activities while the decision itself is region-scoped.
           AND (
             public._is_country_admin_uid(auth.uid())
             OR public.is_admin_for_region(
                  public._ops_scope_region(public._merchant_region_id(m.id)))
           )
           -- And the decision's own write gate (1035), verbatim. The 371
           -- pattern above coalesces an unplaced merchant's NULL region
           -- to the root, which an admin assigned scope='self' at the
           -- root passes, while the decision refuses that merchant
           -- outright (_admin_write_scope(NULL) is owner/country only).
           -- This conjunct makes the list gate the decide gate for every
           -- actor, placed or unplaced; the 371 part stays as depth.
           AND public._admin_write_scope(public._merchant_region_id(m.id))
           -- And the decision's own row gate (1035): a grant scoped away
           -- from this merchant's region, or denied on it, cannot even
           -- read the queue entry. List scope = decide scope.
           AND public.admin_has_row_permission('MERCHANT_EDIT', public._merchant_region_id(m.id))
         ORDER BY r.created_at
         LIMIT v_limit OFFSET v_offset
      ) s
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_list_shop_type_requests(text, integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_shop_type_requests(text, integer, integer) TO authenticated, service_role;

-- ─── 5. the decision ─────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_decide_shop_type_request(p_request_id uuid, p_approve boolean, p_type text DEFAULT NULL, p_note text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_req public.shop_type_requests%ROWTYPE;
  v_old_type text;
  v_new_type text;
  v_note text := NULLIF(btrim(p_note), '');
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not authenticated' USING ERRCODE = '28000';
  END IF;
  IF NOT public.admin_has_permission('MERCHANT_EDIT') THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_approve IS NULL THEN
    RAISE EXCEPTION 'Decision required';
  END IF;

  SELECT * INTO v_req FROM public.shop_type_requests WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Type request not found';
  END IF;
  -- The same region scope 1035 applies to a merchant edit: deciding a
  -- type request edits the merchant, so it takes the merchant-edit scope.
  IF NOT (public._admin_write_scope(public._merchant_region_id(v_req.merchant_id))
          AND public.admin_has_row_permission('MERCHANT_EDIT', public._merchant_region_id(v_req.merchant_id))) THEN
    RAISE EXCEPTION 'Outside authorized region';
  END IF;
  IF v_req.status <> 'pending' THEN
    RAISE EXCEPTION 'Request already decided';
  END IF;

  SELECT m.type INTO v_old_type FROM public.merchants m WHERE m.id = v_req.merchant_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Merchant not found';
  END IF;

  IF p_approve THEN
    -- Approval lands only on a real cashier type. An unknown slug and a
    -- simple-service type are refused by the same predicate, and the
    -- request stays pending: a genuinely new type value arrives through
    -- a numbered migration (CHECK + partition together), then the admin
    -- approves into it here.
    IF NOT public.is_cashier_type(p_type) THEN
      RAISE EXCEPTION 'Not a cashier type: %', COALESCE(p_type, '(null)');
    END IF;
    UPDATE public.merchants
       SET type = p_type,
           updated_at = now()
     WHERE id = v_req.merchant_id;
    UPDATE public.shop_type_requests
       SET status = 'approved',
           approved_type = p_type,
           review_note = v_note,
           reviewed_by = auth.uid(),
           reviewed_at = now(),
           updated_at = now()
     WHERE id = v_req.id;
    v_new_type := p_type;
    PERFORM public.log_admin_action(
      'SHOP_TYPE_REQUEST_APPROVED', 'merchants', v_req.merchant_id::text,
      jsonb_build_object('type', v_old_type),
      jsonb_build_object('type', v_new_type, 'requested_name', v_req.requested_name),
      v_note, NULL);
    RETURN jsonb_build_object('request_id', v_req.id, 'status', 'approved',
                              'merchant_id', v_req.merchant_id, 'type', v_new_type);
  END IF;

  UPDATE public.shop_type_requests
     SET status = 'rejected',
         review_note = v_note,
         reviewed_by = auth.uid(),
         reviewed_at = now(),
         updated_at = now()
   WHERE id = v_req.id;
  PERFORM public.log_admin_action(
    'SHOP_TYPE_REQUEST_REJECTED', 'merchants', v_req.merchant_id::text,
    jsonb_build_object('type', v_old_type),
    jsonb_build_object('type', v_old_type, 'requested_name', v_req.requested_name),
    v_note, NULL);
  RETURN jsonb_build_object('request_id', v_req.id, 'status', 'rejected',
                            'merchant_id', v_req.merchant_id, 'type', v_old_type);
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_decide_shop_type_request(uuid, boolean, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_decide_shop_type_request(uuid, boolean, text, text) TO authenticated, service_role;

-- ─── 6. postchecks ───────────────────────────────────────────────────────
DO $post$
DECLARE
  v_prosec boolean;
BEGIN
  SELECT p.prosecdef INTO v_prosec
    FROM pg_proc p
   WHERE p.oid = 'public.cashier_create_shop(text, text)'::regprocedure;
  ASSERT v_prosec, 'shop_types_alignment: cashier_create_shop must be SECURITY DEFINER';
  ASSERT NOT has_function_privilege('anon', 'public.cashier_create_shop(text, text)', 'EXECUTE'),
    'shop_types_alignment: anon must not execute cashier_create_shop';
  ASSERT has_function_privilege('authenticated', 'public.cashier_create_shop(text, text)', 'EXECUTE'),
    'shop_types_alignment: authenticated must execute cashier_create_shop';

  ASSERT NOT has_function_privilege('anon', 'public.cashier_create_shop_with_type_request(text, text)', 'EXECUTE'),
    'shop_types_alignment: anon must not execute cashier_create_shop_with_type_request';
  ASSERT has_function_privilege('authenticated', 'public.cashier_create_shop_with_type_request(text, text)', 'EXECUTE'),
    'shop_types_alignment: authenticated must execute cashier_create_shop_with_type_request';

  ASSERT NOT has_function_privilege('anon', 'public.admin_list_shop_type_requests(text, integer, integer)', 'EXECUTE'),
    'shop_types_alignment: anon must not execute admin_list_shop_type_requests';
  -- The list's region scope is pinned in its body: an edit that drops the
  -- 371 scope, the write-scope conjunct or the row-permission conjunct
  -- aborts the apply instead of reopening the cross-region read.
  ASSERT position('is_admin_for_region' in (SELECT prosrc FROM pg_proc
           WHERE oid = 'public.admin_list_shop_type_requests(text, integer, integer)'::regprocedure)) > 0,
    'shop_types_alignment: admin_list_shop_type_requests lost its 371 region scope';
  ASSERT position('admin_has_row_permission' in (SELECT prosrc FROM pg_proc
           WHERE oid = 'public.admin_list_shop_type_requests(text, integer, integer)'::regprocedure)) > 0,
    'shop_types_alignment: admin_list_shop_type_requests lost its row-permission gate';
  -- Pinned on the conjunct's full call form, not the bare token: the
  -- section 4 comment names _admin_write_scope(NULL), so a bare-token
  -- pin would still pass if the conjunct itself were dropped.
  ASSERT position('_admin_write_scope(public._merchant_region_id(m.id))' in (SELECT prosrc FROM pg_proc
           WHERE oid = 'public.admin_list_shop_type_requests(text, integer, integer)'::regprocedure)) > 0,
    'shop_types_alignment: admin_list_shop_type_requests lost its decide write-scope gate';
  ASSERT NOT has_function_privilege('anon', 'public.admin_decide_shop_type_request(uuid, boolean, text, text)', 'EXECUTE'),
    'shop_types_alignment: anon must not execute admin_decide_shop_type_request';

  ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.shop_type_requests'::regclass),
    'shop_types_alignment: shop_type_requests must have row security on';
  ASSERT NOT has_table_privilege('authenticated', 'public.shop_type_requests', 'INSERT'),
    'shop_types_alignment: authenticated must not insert type requests directly';
  ASSERT NOT has_table_privilege('authenticated', 'public.shop_type_requests', 'UPDATE'),
    'shop_types_alignment: authenticated must not decide type requests directly';

  -- The predicate the new gate and the staff gates share, spot-checked at
  -- the two spellings this alignment exists for.
  ASSERT public.is_cashier_type('petShop'), 'shop_types_alignment: petShop must be a cashier type';
  ASSERT NOT public.is_cashier_type('petshop'), 'shop_types_alignment: petshop must not be a cashier type';
  ASSERT NOT public.is_cashier_type('other'), 'shop_types_alignment: other must not be a cashier type';
  ASSERT public.is_cashier_type('fruits'), 'shop_types_alignment: fruits must be a cashier type';
END $post$;
