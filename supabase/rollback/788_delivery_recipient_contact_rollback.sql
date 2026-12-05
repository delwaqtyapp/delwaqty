-- Rollback for 788: the recipient guard comes out of create_order, dispatch and
-- the two direct-delivery RPCs, and create_order returns to its 10-arg shape.
--
-- Order matters: the RPCs and dispatch first, then create_order (the 12-arg is
-- dropped and the 10-arg restored in one transaction), then the helper.
--
-- WARNING: after this rollback a delivery can again be created with no
-- recipient phone and a 'User' name - that is the hole 788 closed, restored
-- deliberately.
--
-- The two orders columns are NOT dropped. They hold real recipient numbers
-- written while 788 was live; dropping them would destroy customer data to undo
-- a constraint. A re-applied 788 finds them already there (ADD COLUMN IF NOT
-- EXISTS) and simply starts enforcing again.
--
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT.

-- ─── 1. the two direct-delivery RPCs ─────────────────────────────────────
DO $rollback$
DECLARE
  v_sigs text[] := ARRAY[
    'public.request_delivery(numeric,numeric,text,numeric,numeric,text,text,numeric,text,text,text,boolean,text)',
    'public.request_courier_delivery(numeric,numeric,text,numeric,numeric,text,text,text,text)'
  ];
  v_sig text;
  v_oid oid;
  v_def text;
  v_new text;
  v_hits int;
  v_add text := E'  -- 788: these paths deliver to the rider, so the rider must be reachable.\n'
             || E'  IF public.delivery_contact_reason(v_uid) IS NOT NULL THEN\n'
             || E'    RETURN jsonb_build_object(\'ok\', false, \'reason\', public.delivery_contact_reason(v_uid));\n'
             || E'  END IF;\n';
BEGIN
  FOREACH v_sig IN ARRAY v_sigs LOOP
    v_oid := to_regprocedure(v_sig);
    IF v_oid IS NULL THEN
      RAISE NOTICE '788 rollback: % missing, skipped', v_sig;
      CONTINUE;
    END IF;
    v_def := pg_get_functiondef(v_oid);
    IF position('788: these paths deliver to the rider' in v_def) = 0 THEN
      RAISE NOTICE '788 rollback: % carries no 788 guard, left alone', v_sig;
      CONTINUE;
    END IF;
    v_hits := (length(v_def) - length(replace(v_def, v_add, ''))) / length(v_add);
    IF v_hits <> 1 THEN
      RAISE EXCEPTION '788 rollback: % guard appears % times (expected 1) - body drifted', v_sig, v_hits;
    END IF;
    v_new := replace(v_def, v_add, '');
    EXECUTE v_new;
    IF position('788: these paths deliver to the rider' in pg_get_functiondef(v_oid)) > 0 THEN
      RAISE EXCEPTION '788 rollback: % kept the guard', v_sig;
    END IF;
  END LOOP;
END
$rollback$;

-- ─── 2. dispatch back to the profile-only recipient ──────────────────────
DO $rollback$
DECLARE
  v_oid oid := to_regprocedure('public.merchant_dispatch_order_driver(uuid)');
  v_def text;
  v_new text;
  v_hits int;
  v_rep text := E'      -- 788: the recipient on the order wins; the profile is the fallback\n'
             || E'      -- for orders created before this migration.\n'
             || E'      coalesce(nullif(btrim(v_order.recipient_name), \'\'), v_customer.full_name),\n'
             || E'      coalesce(nullif(btrim(v_order.recipient_phone), \'\'), v_customer.phone),\n';
  v_old text := E'      v_customer.full_name,\n      v_customer.phone,\n';
BEGIN
  IF v_oid IS NULL THEN
    RAISE NOTICE '788 rollback: merchant_dispatch_order_driver missing, skipped';
    RETURN;
  END IF;
  v_def := pg_get_functiondef(v_oid);
  IF position('788: the recipient on the order wins' in v_def) = 0 THEN
    RAISE NOTICE '788 rollback: dispatch carries no 788 patch, left alone';
    RETURN;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_rep, ''))) / length(v_rep);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '788 rollback: dispatch patch appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_new := replace(v_def, v_rep, v_old);
  EXECUTE v_new;
END
$rollback$;

-- ─── 3. create_order back to the 10-arg, guardless body ──────────────────
DO $rollback$
DECLARE
  v_oid12 oid := to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)');
  v_oid10 oid := to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)');
  v_def text;
  v_new text;
  v_hits int;
  v_sig_new text := 'p_checkout_group_id uuid DEFAULT NULL::uuid, p_recipient_name text DEFAULT NULL::text, p_recipient_phone text DEFAULT NULL::text)';
  v_sig_old text := 'p_checkout_group_id uuid DEFAULT NULL::uuid)';
  v_decl_add text := E'  v_recipient_name text;\n  v_recipient_phone text;\n';
  v_cols_new text := E'      stock_decremented, checkout_group_id, recipient_name, recipient_phone\n    ) values (';
  v_cols_old text := E'      stock_decremented, checkout_group_id\n    ) values (';
  v_vals_new text := E'      v_stock_touched, p_checkout_group_id, v_recipient_name, v_recipient_phone\n    )\n    returning id into v_order_id;';
  v_vals_old text := E'      v_stock_touched, p_checkout_group_id\n    )\n    returning id into v_order_id;';
  v_guard text;
BEGIN
  IF v_oid12 IS NULL THEN
    RAISE NOTICE '788 rollback: the 12-arg create_order is missing, nothing to restore';
    RETURN;
  END IF;
  IF v_oid10 IS NOT NULL THEN
    RAISE EXCEPTION '788 rollback: both create_order overloads exist - refusing to guess';
  END IF;

  v_guard := E'  -- 788: a delivery needs a reachable recipient. The typed value wins,\n'
          || E'  -- then the profile phone, then the contact phone collected at sign-up (472).\n'
          || E'  select coalesce(nullif(btrim(p_recipient_name), \'\'), nullif(btrim(u.full_name), \'\')),\n'
          || E'         coalesce(nullif(btrim(p_recipient_phone), \'\'), nullif(btrim(u.phone), \'\'), nullif(btrim(u.contact_phone), \'\'))\n'
          || E'    into v_recipient_name, v_recipient_phone\n'
          || E'    from public.users u\n'
          || E'   where u.id = v_uid;\n'
          || E'  v_recipient_phone := public._normalize_egypt_phone(v_recipient_phone);\n'
          || E'  if v_recipient_phone !~ \'^\\+201[0-9]{9}$\' then\n'
          || E'    raise exception \'RECIPIENT_PHONE_REQUIRED\';\n'
          || E'  end if;\n'
          || E'  if v_recipient_name is null or lower(v_recipient_name) = \'user\' then\n'
          || E'    raise exception \'RECIPIENT_NAME_REQUIRED\';\n'
          || E'  end if;\n';

  v_def := pg_get_functiondef(v_oid12);
  IF position('788: a delivery needs a reachable recipient' in v_def) = 0 THEN
    RAISE EXCEPTION '788 rollback: the 12-arg create_order carries no 788 guard - body drifted';
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_guard, ''))) / length(v_guard);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '788 rollback: the create_order guard appears % times (expected 1) - body drifted', v_hits;
  END IF;

  v_new := replace(v_def, v_guard, '');
  v_new := replace(v_new, v_sig_new, v_sig_old);
  v_new := replace(v_new, v_decl_add, '');
  v_new := replace(v_new, v_cols_new, v_cols_old);
  v_new := replace(v_new, v_vals_new, v_vals_old);

  EXECUTE 'DROP FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)';
  EXECUTE v_new;
  REVOKE ALL ON FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid) FROM PUBLIC, anon;
  GRANT EXECUTE ON FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid) TO authenticated;

  IF to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)') IS NOT NULL THEN
    RAISE EXCEPTION '788 rollback: the 12-arg create_order survived the drop';
  END IF;
  IF position('RECIPIENT_PHONE_REQUIRED' in pg_get_functiondef('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '788 rollback: create_order kept the recipient guard';
  END IF;
END
$rollback$;

-- ─── 4. the helper ───────────────────────────────────────────────────────
DROP FUNCTION IF EXISTS public.delivery_contact_reason(uuid);

NOTIFY pgrst, 'reload schema';
