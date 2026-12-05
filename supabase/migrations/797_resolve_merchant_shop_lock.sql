-- 797: resolve_my_merchant() takes the cashier shop lock.
--
-- The gap this closes. Two paths create a merchant for an account that has no
-- shop: cashier_create_shop (796) and this resolver's own insert branch. Only
-- 796 took the advisory lock, so for a merchant, provider, owner or admin
-- account with no shop, a startup resolve and a create call (or two devices
-- resolving at once) could both read "no shop" and both insert. Nothing
-- rejects the second row: merchants.owner_user_id carries a non-unique index
-- (idx_merchants_owner) and no trigger checks ownership. The till then links to
-- the id cashier_create_shop returned, while a later resolve returns the
-- earliest-created shop, so the shop's cashier data splits across two ids.
--
-- The fix is one statement: take the same key 796 takes, before any read of
-- the caller's shops, so the two paths serialize on the account. It is taken
-- for every caller, including the provider branch that never inserts, so the
-- key means the same thing everywhere.
--
-- Not a unique index on merchants.owner_user_id: a provider can legitimately
-- own more than one shop (the provider branch below picks one by category), so
-- a uniqueness constraint would be a behaviour change, not a fix.
--
-- The body is the definition production runs today, with the lock added and
-- nothing else touched. The rollback pins this body and restores that one.
--
-- No top-level BEGIN/COMMIT (the applier wraps the batch).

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

  -- 797: the cashier's create path (796) serializes on this same key. Without
  -- it a startup resolve and a create-my-shop call, or two devices, can both
  -- read "no shop" and both insert. merchants.owner_user_id has no unique
  -- constraint, so nothing rejects the second row and later resolves can pick
  -- the other shop. One shop per account is the contract; this is where it is
  -- enforced.
  perform pg_catalog.pg_advisory_xact_lock(hashtext('cashier_shop:' || v_uid::text)::bigint);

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
