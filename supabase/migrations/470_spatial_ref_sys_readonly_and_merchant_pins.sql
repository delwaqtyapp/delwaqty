-- 470: two small hardening fixes found by the staff write-path audit.
--
-- A) public.spatial_ref_sys (PostGIS reference table, 8500 rows, RLS off, owned
--    by supabase_admin) granted INSERT/UPDATE/DELETE/TRUNCATE/REFERENCES/TRIGGER
--    to anon and authenticated, so anyone holding the public anon key could
--    rewrite or empty the projection table that ST_Transform reads.
--    The owner is supabase_admin, so postgres cannot REVOKE (no grant option:
--    a REVOKE is a silent no-op) and cannot ENABLE ROW LEVEL SECURITY ("must be
--    owner"). What postgres CAN do is create triggers (it holds TRIGGER on the
--    table). Row triggers on INSERT/UPDATE/DELETE and a statement trigger on
--    TRUNCATE refuse the anon and authenticated roles. SELECT stays open, and
--    postgres, service_role and supabase_admin are untouched.
--    The grants themselves can only be removed by supabase_admin (Supabase
--    support); the triggers close the hole without that.
--    Skipped when the table is not in public (local CI keeps PostGIS elsewhere).
-- B) merchants.id and merchants.created_at were writable by the signed-in owner
--    (column UPDATE grant; trg_merchant_guard_sensitive did not cover them).
--    The guard function now refuses both. A column REVOKE would not work: the
--    role holds the table-level UPDATE grant.
-- Pre-image pins (prod, 2026-11-28): merchants_guard_sensitive_fields md5
--    3556653a225599e861e35d3577a79a9c; spatial_ref_sys 8500 rows, content md5
--    86bda0c499a8f5eabedd1c50c3641749 (srid||auth_name||srtext ordered by srid).
-- Re-runnable: already-patched is accepted. The 8500 row count is the hard pin;
-- the content md5 is informational.

-- B) merchants guard
DO $$
DECLARE v_def text := pg_get_functiondef('public.merchants_guard_sensitive_fields()'::regprocedure);
BEGIN
  IF position('470/id-created_at' in v_def) = 0
     AND md5(v_def) <> '3556653a225599e861e35d3577a79a9c' THEN
    RAISE EXCEPTION '470 precondition failed: merchants_guard_sensitive_fields drifted from the pinned pre-image (md5 %)', md5(v_def);
  END IF;
END $$;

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

-- A) spatial_ref_sys write block
CREATE OR REPLACE FUNCTION public.spatial_ref_sys_block_writes()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if current_user in ('anon', 'authenticated') then
    raise exception 'spatial_ref_sys is read-only' using errcode = '42501';
  end if;
  if TG_OP = 'DELETE' then
    return OLD;
  end if;
  return NEW;
end;
$function$;
REVOKE ALL ON FUNCTION public.spatial_ref_sys_block_writes() FROM PUBLIC, anon, authenticated;

DO $$
BEGIN
  IF to_regclass('public.spatial_ref_sys') IS NULL THEN
    RAISE NOTICE '470: public.spatial_ref_sys not present, skipping the write block';
    RETURN;
  END IF;
  -- No DROP TRIGGER: dropping needs table ownership (supabase_admin), CREATE
  -- only needs the TRIGGER privilege postgres holds. Create only when absent.
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid = 'public.spatial_ref_sys'::regclass AND tgname = 'spatial_ref_sys_block_row') THEN
    CREATE TRIGGER spatial_ref_sys_block_row
      BEFORE INSERT OR UPDATE OR DELETE ON public.spatial_ref_sys
      FOR EACH ROW EXECUTE FUNCTION public.spatial_ref_sys_block_writes();
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid = 'public.spatial_ref_sys'::regclass AND tgname = 'spatial_ref_sys_block_trunc') THEN
    CREATE TRIGGER spatial_ref_sys_block_trunc
      BEFORE TRUNCATE ON public.spatial_ref_sys
      FOR EACH STATEMENT EXECUTE FUNCTION public.spatial_ref_sys_block_writes();
  END IF;
END $$;
