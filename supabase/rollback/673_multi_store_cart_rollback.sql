-- Rollback for 673. Reverses the create_order surgery on the LIVE 10-arg
-- body: removes the 673 block, its declares, the insert columns/values and
-- the extra parameter, restoring the exact post-672 9-arg body - NOT a
-- verbatim 526 body, which predates 566/617/623/672. Anchored; aborts on
-- drift before any change. Then restores the 449 merchants_public view and
-- drops the 673 RPCs and columns.

DO $undo$
DECLARE
  v_oid10 oid;
  v_def text;
  v_new text;
  v_sig_new text := 'p_idempotency_key text DEFAULT NULL::text, p_checkout_group_id uuid DEFAULT NULL::uuid)';
  v_sig_old text := 'p_idempotency_key text DEFAULT NULL::text)';
  v_decl_add text := E'  v_group_count int := 0;\n  v_group_oldest timestamptz;\n  v_group_has_shipping boolean;\n  v_group_has_merchant boolean;\n  v_group_foreign boolean;\n';
  v_fee_anchor text := E'  v_delivery_fee := coalesce(v_merchant.delivery_fee, 0);\n';
  v_cols_new text := E'      stock_decremented, checkout_group_id\n    ) values (';
  v_cols_old text := E'      stock_decremented\n    ) values (';
  v_vals_new text := E'      v_stock_touched, p_checkout_group_id\n    )\n    returning id into v_order_id;';
  v_vals_old text := E'      v_stock_touched\n    )\n    returning id into v_order_id;';
  -- BYTE-IDENTICAL to the v_block copy in supabase/migrations/673_multi_store_cart.sql
  -- (the anchor below matches on it); the documentation lives with that
  -- copy so this text carries no comments.
  v_block text := $b$  if p_checkout_group_id is not null then
    if not public.feature_enabled('multi_store_cart') then
      raise exception 'FEATURE_DISABLED';
    end if;
    perform pg_advisory_xact_lock(hashtext('checkout_group:' || p_checkout_group_id::text));
    if v_merchant.fulfillment_type is distinct from 'delivery' then
      raise exception 'MIXED_FULFILLMENT';
    end if;
    select count(*),
           min(o.created_at),
           coalesce(bool_or(m2.fulfillment_type is distinct from 'delivery'), false),
           coalesce(bool_or(o.merchant_id = p_merchant_id), false),
           coalesce(bool_or(o.user_id is distinct from v_uid), false)
      into v_group_count, v_group_oldest, v_group_has_shipping,
           v_group_has_merchant, v_group_foreign
      from public.orders o
      join public.merchants m2 on m2.id = o.merchant_id
     where o.checkout_group_id = p_checkout_group_id;
    if v_group_foreign then
      raise exception 'CHECKOUT_GROUP_FORBIDDEN';
    end if;
    if v_group_oldest is not null
       and v_group_oldest < now() - interval '30 minutes' then
      raise exception 'CHECKOUT_GROUP_EXPIRED';
    end if;
    if v_group_has_shipping then
      raise exception 'MIXED_FULFILLMENT';
    end if;
    if v_group_has_merchant then
      raise exception 'MERCHANT_ALREADY_IN_GROUP';
    end if;
    if v_group_count > 0 then
      v_delivery_fee := v_delivery_fee + 5;
    end if;
  end if;
$b$;
BEGIN
  -- to_regprocedure, not a DECLARE cast: a ::regprocedure cast would throw
  -- 42883 on a re-run, where the 10-arg is already gone.
  v_oid10 := to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)');
  IF v_oid10 IS NULL THEN
    RAISE NOTICE '673 rollback: the 10-arg create_order is absent, nothing to undo';
    RETURN;
  END IF;
  v_def := pg_get_functiondef(v_oid10);
  IF position('checkout_group:' in v_def) = 0 THEN
    RAISE EXCEPTION '673 rollback: create_order carries no 673 block - drifted, undo by hand';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_sig_new, ''))) / length(v_sig_new) <> 1
     OR (length(v_def) - length(replace(v_def, v_decl_add, ''))) / length(v_decl_add) <> 1
     OR (length(v_def) - length(replace(v_def, v_fee_anchor || E'\n' || v_block, ''))) / length(v_fee_anchor || E'\n' || v_block) <> 1
     OR (length(v_def) - length(replace(v_def, v_cols_new, ''))) / length(v_cols_new) <> 1
     OR (length(v_def) - length(replace(v_def, v_vals_new, ''))) / length(v_vals_new) <> 1 THEN
    RAISE EXCEPTION '673 rollback: an anchor is not unique - drifted, undo by hand';
  END IF;

  v_new := replace(v_def, v_sig_new, v_sig_old);
  v_new := replace(v_new, v_decl_add, '');
  v_new := replace(v_new, v_fee_anchor || E'\n' || v_block, v_fee_anchor);
  v_new := replace(v_new, v_cols_new, v_cols_old);
  v_new := replace(v_new, v_vals_new, v_vals_old);

  EXECUTE 'DROP FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)';
  EXECUTE v_new;
  REVOKE ALL ON FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text) FROM PUBLIC, anon;
  GRANT EXECUTE ON FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text) TO authenticated;

  IF to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '673 rollback: the 10-arg create_order survived the drop';
  END IF;
  IF position('checkout_group:' in pg_get_functiondef('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '673 rollback: the 673 block survived';
  END IF;
END
$undo$;

-- Restore the live 22-column view and its ACL; the 22nd column is the 526
-- expression CASE WHEN busy_until > now() THEN busy_until END (expired busy
-- marks read NULL), copied from the live definition (Management API
-- 2026-12-03). CREATE OR REPLACE cannot drop the 673 column, so drop and
-- recreate.
DROP VIEW IF EXISTS public.merchants_public;
CREATE VIEW public.merchants_public
WITH (security_barrier = true) AS
SELECT id, name, type, status, description, logo_url, cover_url, phone,
       address, latitude, longitude, rating, total_reviews, total_orders,
       delivery_fee, min_order, delivery_time_min, is_featured, is_open,
       created_at, updated_at,
       CASE WHEN busy_until > now() THEN busy_until ELSE NULL::timestamp with time zone END AS busy_until
  FROM public.merchants
 WHERE status = 'active';
-- CREATE VIEW resets ACLs, so set them explicitly: revoke first, then
-- grant exactly the live set (anon r, authenticated r, service_role all).
REVOKE ALL ON public.merchants_public FROM anon, authenticated, service_role;
GRANT SELECT ON public.merchants_public TO anon, authenticated;
GRANT ALL ON public.merchants_public TO service_role;
-- DROP VIEW also dropped the 449 comment; restore it verbatim.
COMMENT ON VIEW public.merchants_public IS
  '449: public merchant browse shape. Active merchants only; phone and '
  'coords are public by product decision (main agent, owner delegation, '
  '2026-11-26); no owner_user_id/email/settlement_model.';

-- Restore the 470 guard body BEFORE dropping fulfillment_type, otherwise
-- the 673 guard keeps referencing a column that no longer exists and every
-- merchants UPDATE fails.
CREATE OR REPLACE FUNCTION public.merchants_guard_sensitive_fields()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin
  if current_user in ('authenticated', 'anon') and not public.is_admin() then
    -- 470/id-created_at: identity and creation time are immutable for clients
    if NEW.id is distinct from OLD.id then
      raise exception 'id is immutable';
    end if;
    if NEW.created_at is distinct from OLD.created_at then
      raise exception 'created_at is immutable';
    end if;
    if NEW.owner_user_id is distinct from OLD.owner_user_id then
      raise exception 'owner_user_id is immutable';
    end if;
    if NEW.status is distinct from OLD.status then
      raise exception 'status is managed by the admin RPCs';
    end if;
    if NEW.rating is distinct from OLD.rating then
      raise exception 'rating is managed by the rating engine';
    end if;
    if NEW.total_reviews is distinct from OLD.total_reviews then
      raise exception 'total_reviews is managed by the rating engine';
    end if;
    if NEW.total_orders is distinct from OLD.total_orders then
      raise exception 'total_orders is managed by the order engine';
    end if;
    if NEW.delivery_fee is distinct from OLD.delivery_fee then
      raise exception 'delivery_fee is managed by the admin RPCs';
    end if;
    if NEW.min_order is distinct from OLD.min_order then
      raise exception 'min_order is managed by the admin RPCs';
    end if;
    if NEW.is_featured is distinct from OLD.is_featured then
      raise exception 'is_featured is managed by the admin RPCs';
    end if;
    if NEW.settlement_model is distinct from OLD.settlement_model then
      raise exception 'settlement_model is managed by the merchant_set_settlement_model RPC';
    end if;
    if NEW.delivery_time_min is distinct from OLD.delivery_time_min then
      raise exception 'delivery_time_min is managed by the admin RPCs';
    end if;
    if NEW.email is distinct from OLD.email then
      raise exception 'email is managed by the admin RPCs';
    end if;
    if NEW.type is distinct from OLD.type then
      raise exception 'type is managed by the admin RPCs';
    end if;
  end if;
  return NEW;
end;
$function$;
-- search_path sweep: the restore above sets search_path without pg_temp, and a pg_temp
-- that is not listed is searched FIRST, so 'public' alone is the vulnerable form, not the
-- hardened one. Listing it explicitly is what 550/549/840 do; this line keeps the rollback
-- from quietly undoing them.
ALTER FUNCTION public.merchants_guard_sensitive_fields() SET search_path TO public, pg_temp;

DO $search_path_sweep$
BEGIN
  IF to_regprocedure('public.merchants_guard_sensitive_fields()') IS NULL THEN
    RAISE EXCEPTION 'search_path sweep: public.merchants_guard_sensitive_fields() is not in the database after the restore above';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_proc p CROSS JOIN LATERAL unnest(p.proconfig) AS c
     WHERE p.oid = to_regprocedure('public.merchants_guard_sensitive_fields()')
       AND c ILIKE 'search_path=%pg_temp%'
  ) THEN
    RAISE EXCEPTION 'search_path sweep: public.merchants_guard_sensitive_fields() restored with search_path that does not list pg_temp';
  END IF;
END
$search_path_sweep$;


DROP FUNCTION IF EXISTS public.multi_store_cart_enabled();
DROP FUNCTION IF EXISTS public.admin_set_merchant_fulfillment_type(uuid, text, text);

ALTER TABLE public.orders DROP COLUMN IF EXISTS checkout_group_id;
ALTER TABLE public.merchants DROP COLUMN IF EXISTS fulfillment_type;

-- ─── Proof: apply-then-rollback restores every touched object exactly ───
DO $proof$
DECLARE
  v_prosrc text;
BEGIN
  -- create_order back to a known post-672 9-arg body (live pin or the
  -- fresh-chain replay body - same acceptance set as the migration's A0).
  SELECT p.prosrc INTO v_prosrc FROM pg_proc p
   WHERE p.oid = 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text)'::regprocedure;
  IF v_prosrc IS NULL OR NOT (
       (length(v_prosrc) = 12798 AND md5(v_prosrc) LIKE '4518feb3%')
    OR (length(v_prosrc) = 12797 AND md5(v_prosrc) = 'd45c33d46f452cfe3890c65327283da7')
    OR (length(v_prosrc) = 12796 AND md5(v_prosrc) = 'd749984c68860a52941b03555a4f43c3')
  ) THEN
    RAISE EXCEPTION '673 rollback proof: create_order not restored to a known post-672 body (len %, md5 %)', length(v_prosrc), md5(v_prosrc);
  END IF;
  -- Guard back to the pinned 470 body.
  -- prosrc, not pg_get_functiondef: the footer carries the search_path setting this file
  -- sets in the $search_path_sweep$ block above, so a digest of the definition would move
  -- with it. The body is what this proof is about. Digest computed from the literal body
  -- restored above (2068 characters); the definition digest cf919755 is the 470 pin.
  IF (SELECT md5(p.prosrc) FROM pg_proc p
       WHERE p.oid = 'public.merchants_guard_sensitive_fields()'::regprocedure)
     IS DISTINCT FROM '5d4656402f35947f0ba250f5f46a2306' THEN
    RAISE EXCEPTION '673 rollback proof: merchants_guard_sensitive_fields not restored';
  END IF;
  -- View back to the pinned live definition, barrier option and ACL.
  IF md5(pg_get_viewdef('public.merchants_public'::regclass, true))
     IS DISTINCT FROM '6b79b9f58a38006937914fd48bef079a' THEN
    RAISE EXCEPTION '673 rollback proof: merchants_public definition not restored';
  END IF;
  IF coalesce((SELECT c.reloptions::text FROM pg_class c
                WHERE c.oid = 'public.merchants_public'::regclass), '')
     NOT LIKE '%security_barrier=true%' THEN
    RAISE EXCEPTION '673 rollback proof: merchants_public lost security_barrier';
  END IF;
  IF NOT has_table_privilege('anon', 'public.merchants_public', 'SELECT')
     OR NOT has_table_privilege('authenticated', 'public.merchants_public', 'SELECT')
     OR NOT has_table_privilege('service_role', 'public.merchants_public',
           'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') THEN
    RAISE EXCEPTION '673 rollback proof: merchants_public ACL not restored';
  END IF;
  IF coalesce(obj_description('public.merchants_public'::regclass, 'pg_class'), '')
     NOT LIKE '449: public merchant browse shape%' THEN
    RAISE EXCEPTION '673 rollback proof: merchants_public lost its 449 comment';
  END IF;
  -- 673 columns and constraint gone.
  IF EXISTS (SELECT 1 FROM pg_attribute
              WHERE attrelid = 'public.merchants'::regclass
                AND attname = 'fulfillment_type' AND NOT attisdropped)
     OR EXISTS (SELECT 1 FROM pg_attribute
                 WHERE attrelid = 'public.orders'::regclass
                   AND attname = 'checkout_group_id' AND NOT attisdropped)
     OR EXISTS (SELECT 1 FROM pg_constraint
                 WHERE conname = 'merchants_fulfillment_type_check') THEN
    RAISE EXCEPTION '673 rollback proof: a 673 column or constraint survived';
  END IF;
  -- 673 RPCs gone.
  IF to_regprocedure('public.multi_store_cart_enabled()') IS NOT NULL
     OR to_regprocedure('public.admin_set_merchant_fulfillment_type(uuid,text,text)') IS NOT NULL THEN
    RAISE EXCEPTION '673 rollback proof: a 673 RPC survived';
  END IF;
END
$proof$;
