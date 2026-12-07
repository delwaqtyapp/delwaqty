-- 971: the region that decides authority over money cannot be written by the
-- member it decides about, and the money exits read the authority helper.
--
-- Four things are proved here, in this order:
--   1. authenticated holds no direct write on user_region_preferences;
--   2. set_my_region refuses 'verified' and refuses an inactive region, and is
--      the only member-facing write;
--   3. the six money exits call _member_verified_region_id and none of them
--      calls _member_region_id;
--   4. the set of functions that read the discovery helper is PINNED. A new
--      function that starts reading it fails this test, which forces the
--      question "is this a money decision?" at the moment the function is
--      added rather than the first time it is abused. A grep would pass for a
--      function that does not exist yet; a pin does not.

DO $t$
DECLARE
  v_targets regprocedure[] := ARRAY[
    'public.admin_review_payout(uuid,boolean,text)'::regprocedure,
    'public.admin_mark_payout_paid(uuid,text)'::regprocedure,
    'public.admin_reverse_payout(uuid,text)'::regprocedure,
    'public.admin_direct_topup(text,uuid,numeric,text)'::regprocedure,
    'public.admin_create_settlement_code(uuid)'::regprocedure,
    'public.admin_set_grace(uuid,integer,text)'::regprocedure
  ];
  -- The set this test pins is the set in the database CI builds from this tree,
  -- not the set in production. They differ, and the difference is why this list
  -- is shorter: production still runs pre-803 bodies for ten of these functions,
  -- and the tree's latest definitions of them (803, 791) do not read the
  -- discovery helper at all. Pinning production's set made this test fail on a
  -- tree where the ten do not read it; the honest list is the tree's.
  --
  -- That drift is a finding in its own right rather than something this test
  -- should absorb silently: for those ten functions what production executes is
  -- not what the tree says it executes. None of the ten decides money, so
  -- nothing is exposed by it - but it is the same class as "merged is not
  -- applied". Order does not matter.
  v_pinned text[] := ARRAY[
    '_admin_member_scope','_storage_doc_admin_scope','admin_delete_service_review',
    'admin_list_payout_requests','admin_lookup_wallet_holder','assign_complaint',
    'delete_member_account','escalate_complaint','get_active_campaigns',
    'get_driver_documents','get_escalation_events','get_live_share_session',
    'get_member_profile','get_member_status','get_member_timeline',
    'get_unread_notification_count','issue_sanction','notify_campaign_events',
    'notify_complaint_notifications','request_member_deletion','revoke_sanction',
    'run_member_engines','set_commission_rate','submit_appeal','wallet_adjust'
  ];
  v_actual text[];
  v_added text[];
  v_removed text[];
  v_fn regprocedure;
  v_def text;
  v_res jsonb;
BEGIN
  -- 1. The write path.
  IF has_table_privilege('authenticated','public.user_region_preferences','INSERT')
     OR has_table_privilege('authenticated','public.user_region_preferences','UPDATE')
     OR has_table_privilege('authenticated','public.user_region_preferences','DELETE') THEN
    RAISE EXCEPTION '971: authenticated still holds a direct write on user_region_preferences';
  END IF;
  IF NOT has_table_privilege('authenticated','public.user_region_preferences','SELECT') THEN
    RAISE EXCEPTION '971: authenticated lost SELECT on user_region_preferences';
  END IF;
  IF has_function_privilege('anon','public.set_my_region(uuid,text)','EXECUTE') THEN
    RAISE EXCEPTION '971: anon can execute set_my_region';
  END IF;

  -- 2. The RPC refuses the source that carries authority.
  PERFORM set_config('request.jwt.claim.sub', gen_random_uuid()::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.set_my_region(gen_random_uuid(), 'verified');
  IF v_res->>'code' IS DISTINCT FROM 'SOURCE_NOT_ALLOWED' THEN
    RAISE EXCEPTION '971: set_my_region accepted source=verified: %', v_res;
  END IF;
  v_res := public.set_my_region(gen_random_uuid(), 'manual');
  IF v_res->>'code' IS DISTINCT FROM 'REGION_INVALID' THEN
    RAISE EXCEPTION '971: set_my_region accepted a region that does not exist: %', v_res;
  END IF;
  PERFORM set_config('role','none',true);

  -- 3. The money exits read authority, not discovery.
  FOREACH v_fn IN ARRAY v_targets LOOP
    v_def := pg_get_functiondef(v_fn);
    IF position('_member_verified_region_id(' in v_def) = 0 THEN
      RAISE EXCEPTION '971: % does not call the authority helper', v_fn;
    END IF;
    IF position('_member_region_id(' in v_def) > 0 THEN
      RAISE EXCEPTION '971: % still calls the discovery helper', v_fn;
    END IF;
  END LOOP;

  -- 4. The discovery-helper consumer set is pinned.
  SELECT array_agg(p.proname ORDER BY p.proname) INTO v_actual
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname <> '_member_region_id'
     AND p.prosrc LIKE '%_member_region_id(%';

  SELECT array_agg(x ORDER BY x) INTO v_added
    FROM unnest(COALESCE(v_actual,'{}')) x WHERE x <> ALL (v_pinned);
  SELECT array_agg(x ORDER BY x) INTO v_removed
    FROM unnest(v_pinned) x WHERE x <> ALL (COALESCE(v_actual,'{}'));

  IF v_added IS NOT NULL THEN
    RAISE EXCEPTION '971: new consumer(s) of the DISCOVERY helper: %. Ask whether it is a money decision; if it is not, add it to the pinned list in this test, if it is, use _member_verified_region_id.', v_added;
  END IF;
  IF v_removed IS NOT NULL THEN
    RAISE EXCEPTION '971: consumer(s) no longer read the discovery helper: %. Remove them from the pinned list in this test.', v_removed;
  END IF;
END
$t$;

-- The authority helper must answer from verified rows only. Asserted on the
-- body because the fixture cannot create members here; the behavioural proof
-- is in the integration path, the definition is pinned so a later edit that
-- drops the filter fails here.
DO $t2$
DECLARE v_def text;
BEGIN
  v_def := pg_get_functiondef('public._member_verified_region_id(uuid)'::regprocedure);
  IF position('source = ''verified''' in v_def) = 0 THEN
    RAISE EXCEPTION '971: the authority helper no longer filters on source = verified';
  END IF;
  IF position('_member_verified_region_id' in pg_get_functiondef('public._member_region_id(uuid)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '971: the discovery helper now calls the authority helper; the two questions must stay separate';
  END IF;
END
$t2$;

select 'PASS 971: member write path closed, authority helper is the only region the money exits read, and the discovery-helper consumer set is pinned' as result;
