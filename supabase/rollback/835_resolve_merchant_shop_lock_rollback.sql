-- Rollback for 835: resolve_my_merchant() goes back to its pre-835 body.
--
-- A rollback pins the body the migration installs. The PR that changes a body
-- re-pins that body's rollback in the same commit. No child PR re-pins an
-- ancestor's rollback; it inherits the re-pinned file.
--
-- The pin below is the 835 body (md5 1eaff56f669f9bf9b1bfb7125d0f4030, length 3495), computed from the
-- migration file's own text with the same extraction the 690/693/796 rollbacks
-- use (bytes between AS $function$ and $function$;). A database holding a
-- different body refuses this rollback: the function was revised somewhere, and
-- the revision needs its own rollback.
--
-- Restoring the pre-835 body means the shop lock is gone again, so concurrent
-- first calls for one account can again create two shops. That is the state
-- 796 alone leaves behind; it is not made worse.
--
-- The restored body (md5 9186fcf6a4404e6c19397738f8b5b5d4) is the same body
-- 617's rollback guards on, so rolling 835 back first leaves 617's guard
-- matching again and the two rollbacks chain in the right order.
--
-- One file, one call, no hand-splitting. The restore is a TOP-LEVEL
-- CREATE OR REPLACE: an earlier version had it inside the DO block, and the
-- Management API splits a DO block at a nested CREATE OR REPLACE FUNCTION, so
-- the file only ran when a person split it by hand. 803 had the same defect.
-- The guard and the postcheck stay DO blocks because neither contains DDL, and
-- the whole file runs in one transaction, so a guard that raises stops the
-- restore from committing.


-- Guard: the database must hold the 835 body. Otherwise the function was
-- revised somewhere and this rollback is not the right one for it.

--
-- Every refusal in this file is RAISE EXCEPTION, never ASSERT: plpgsql.check_asserts is a
-- session setting, and a refusal that a session setting can disable is not a refusal. The
-- message is passed as a parameter to a bare '%' rather than written as the format string,
-- so a message that later gains a percent sign still raises the sentence it means to.

DO $guard$
DECLARE
  v_oid oid := to_regprocedure('public.resolve_my_merchant()');
  v_src text;
  c_body_md5 constant text := '1eaff56f669f9bf9b1bfb7125d0f4030';
  c_body_len constant integer := 3495;
BEGIN
  IF v_oid IS NULL THEN
    RAISE NOTICE '835 rollback: resolve_my_merchant is absent; nothing to restore';
    RETURN;
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = v_oid;
  IF v_src IS NULL THEN
    RETURN;
  END IF;
  IF NOT (md5(v_src) = c_body_md5 AND length(v_src) = c_body_len) THEN
    RAISE EXCEPTION '%', '835 rollback: resolve_my_merchant body drifted; this rollback was written for the 835 body only';
  END IF;
END
$guard$;

-- Restore the pre-835 body.
CREATE OR REPLACE FUNCTION public.resolve_my_merchant()
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_active_cat text;
  v_owned uuid;
  v_user record;
  v_seeded uuid;
  v_seeded_count integer;
  v_is_staff boolean;
  v_approved boolean;
begin
  if v_uid is null then
    return null;
  end if;

  select id, full_name, email, phone, role, user_type, verification_status,
         active_provider_category
    into v_user from public.users where id = v_uid;
  v_active_cat := v_user.active_provider_category;

  -- Provider app entry is a lookup only. Approval owns target provisioning.
  if v_user.role = 'provider' or v_user.user_type = 'provider' then
    if public._is_home_service_category(v_active_cat) then return null; end if;
    select m.id into v_owned
      from public.provider_business_profiles p
      join public.merchants m on m.id = p.merchant_id
     where p.user_id = v_uid and p.status = 'approved'
       and m.owner_user_id = v_uid
       and not public._is_home_service_category(p.category_type)
       and (nullif(btrim(v_active_cat), '') is null
            or lower(p.category_type) = lower(v_active_cat))
     order by p.created_at asc limit 1;
    return v_owned;
  end if;

  if v_active_cat is not null and btrim(v_active_cat) <> '' and not public._is_home_service_category(v_active_cat) then
    select id into v_owned
      from public.merchants
     where owner_user_id = v_uid and lower(type) = lower(v_active_cat)
     order by created_at asc
     limit 1;
    if v_owned is not null then
      return v_owned;
    end if;
  end if;

  select id into v_owned
    from public.merchants
   where owner_user_id = v_uid
   order by (owner_user_id = v_uid) desc, created_at asc
   limit 1;

  if v_owned is not null then
    return v_owned;
  end if;

  select id, full_name, email, phone, role, user_type, verification_status
    into v_user
    from public.users
   where id = v_uid;

  v_is_staff := v_user.role in ('owner', 'admin');
  v_approved := v_user.verification_status = 'approved';

  -- 617: staff never auto-create a store (was: active + open).
  if v_user.id is not null and (
    v_user.role in ('merchant', 'provider')
    or v_user.user_type in ('merchant', 'provider')
  ) then
    insert into public.merchants (
      owner_user_id, name, email, phone, type, status, is_open,
      delivery_fee, min_order, delivery_time_min, rating
    )
    values (
      v_uid,
      coalesce(nullif(btrim(v_user.full_name), ''), 'Delwaqty Store'),
      coalesce(v_user.email, ''),
      v_user.phone,
      case
        when v_active_cat is not null and not public._is_home_service_category(v_active_cat) then v_active_cat
        when v_user.user_type = 'provider' or v_user.role = 'provider' then 'service'
        else 'restaurant'
      end,
      case when v_is_staff or v_approved then 'active' else 'pending' end,
      case when v_is_staff or v_approved then true else false end,
      15,
      0,
      30,
      0
    )
    returning id into v_owned;

    return v_owned;
  end if;

  return null;
end;
$function$;

-- Postcheck: the body in place is the pre-image this rollback pins.
DO $verify$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public.resolve_my_merchant()');
  IF NOT (v_src IS NOT NULL
     AND md5(v_src) = '9186fcf6a4404e6c19397738f8b5b5d4'
     AND length(v_src) = 2995) THEN
    RAISE EXCEPTION '%', '835 rollback: the restored body is not the pre-835 body';
  END IF;
END
$verify$;

