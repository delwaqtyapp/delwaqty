-- 1046_finalize_driver_earnings_boundary_rollback.sql
--
-- Restores the body 1046 replaced: public.finalize_driver_earnings as shipped in
-- supabase/migrations/000_baseline.sql:9129 (prosrc md5 86e71a325a1bb7623a40501e0a3e74f6,
-- length 2822). The body below is that text verbatim, not a retyped copy.
--
-- The guard refuses to run unless the installed body is the one 1046 wrote
-- (md5 c99f90ed2b13f8b17dbe6b88558bdc8b, length 3507), so a rollback cannot discard a
-- later replacement. Restoring this body also restores the defect 1046 closes: a payout
-- can mark a commission settled whose money it does not carry, and a mixed-currency
-- period pays one currency's amount under another's label.
--
-- The EXECUTE grants are not touched: CREATE OR REPLACE keeps the pg_proc row and its
-- ACL, and both bodies are SECURITY DEFINER with search_path pinned to public, pg_temp.
-- The pins block at the end asserts exactly that.

do $verify$
declare
  v_md5 text;
  v_len int;
begin
  select md5(p.prosrc), length(p.prosrc)
    into v_md5, v_len
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public'
     and p.proname = 'finalize_driver_earnings'
     and pg_get_function_identity_arguments(p.oid) = 'p_period_end timestamp with time zone';

  if v_md5 is null then
    raise exception '1046 rollback aborted: public.finalize_driver_earnings is absent; there is nothing of 1046 to undo.';
  end if;

  if v_md5 <> 'c99f90ed2b13f8b17dbe6b88558bdc8b' or v_len <> 3507 then
    raise exception '1046 rollback aborted: the installed body is md5 %, length %, not the one 1046 wrote (c99f90ed2b13f8b17dbe6b88558bdc8b, 3507). Something replaced it after 1046; read the current body before rolling back over it.', v_md5, v_len;
  end if;
end;
$verify$;

CREATE OR REPLACE FUNCTION public.finalize_driver_earnings(p_period_end timestamp with time zone DEFAULT now())
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid       uuid := auth.uid();
  v_settlement_id uuid;
  v_drivers   int := 0;
  v_commissions int := 0;
  v_rec       record;
BEGIN
  -- A NULL uid is the trusted system path (service_role / pg_cron). anon is
  -- blocked outright by the REVOKE ... FROM anon grant on this function. An
  -- authenticated (non-null uid) caller must hold owner or SETTLE.
  IF v_uid IS NOT NULL
     AND NOT (public._is_owner_uid(v_uid) OR public.has_permission('SETTLE', NULL)) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'FORBIDDEN');
  END IF;

  IF p_period_end IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'INVALID_PERIOD');
  END IF;

  -- Serialize: a second overlapping run (Owner UI + cron, or two SETTLE admins)
  -- blocks until the first commits, then sees settlement_id already set on the
  -- commissions and finds nothing left to finalize. This removes the race where
  -- two runs each INSERT a payout for the same unlinked commissions -> double pay.
  PERFORM pg_advisory_xact_lock(hashtext('delwaqty_finalize_driver_earnings'));

  FOR v_rec IN
    SELECT pc.member_id AS driver_uid,
           d.id        AS driver_id,
           d.user_id,
           SUM(pc.net_amount)::numeric AS payout_total,
           min(pc.currency)            AS currency
      FROM public.platform_commissions pc
      JOIN public.drivers d ON d.user_id = pc.member_id
     WHERE pc.status IN ('computed')
       AND pc.settlement_id IS NULL
       AND pc.created_at < p_period_end
     GROUP BY pc.member_id, d.id, d.user_id
     ORDER BY pc.member_id
  LOOP
    IF v_rec.payout_total <= 0 THEN
      CONTINUE;
    END IF;

    INSERT INTO public.platform_settlements
      (admin_id, member_id, payout_type, amount, currency, payment_method,
       reference, status, message)
    VALUES
      (v_uid, v_rec.driver_uid, 'driver', v_rec.payout_total,
       COALESCE(v_rec.currency, 'EGP'), 'bank_transfer',
       'driver-settlement', 'pending',
       'Driver earnings payout (period ends ' || p_period_end::text || ')')
    RETURNING id INTO v_settlement_id;

    UPDATE public.platform_commissions
       SET status = 'settled',
           settlement_id = v_settlement_id,
           fulfilled_at = now(),
           updated_at = now()
     WHERE member_id = v_rec.driver_uid
       AND status IN ('computed')
       AND settlement_id IS NULL
       AND created_at < p_period_end;

    v_drivers := v_drivers + 1;
    v_commissions := v_commissions + (
      SELECT count(*) FROM public.platform_commissions
       WHERE settlement_id = v_settlement_id
    );
  END LOOP;

  RETURN jsonb_build_object(
    'ok', true,
    'reason', CASE WHEN v_drivers = 0 THEN 'NO_PENDING' ELSE 'OK' END,
    'period_end', p_period_end,
    'drivers', v_drivers,
    'commissions', v_commissions
  );
END;
$function$
;

do $pins$
declare
  v_md5 text;
  v_len int;
  v_def boolean;
  v_cfg text;
  v_acl text;
begin
  select md5(p.prosrc), length(p.prosrc), p.prosecdef,
         coalesce(array_to_string(p.proconfig, ','), ''),
         coalesce(array_to_string(p.proacl, ' '), '')
    into v_md5, v_len, v_def, v_cfg, v_acl
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public'
     and p.proname = 'finalize_driver_earnings'
     and pg_get_function_identity_arguments(p.oid) = 'p_period_end timestamp with time zone';

  if v_md5 <> '86e71a325a1bb7623a40501e0a3e74f6' or v_len <> 2822 then
    raise exception '1046 rollback post-pin failed: the restored body is md5 %, length %, not the shipped one (86e71a325a1bb7623a40501e0a3e74f6, 2822).', v_md5, v_len;
  end if;

  if not v_def or v_cfg <> 'search_path=public, pg_temp' then
    raise exception '1046 rollback post-pin failed: SECURITY DEFINER is % and search_path is % after the restore.', v_def, v_cfg;
  end if;

  if v_acl not like '%authenticated=X%'
     or v_acl not like '%service_role=X%'
     or position(' =X' in ' ' || v_acl) > 0 then
    raise exception '1046 rollback post-pin failed: the EXECUTE grants changed across the restore. Found: %', v_acl;
  end if;
end;
$pins$;
