-- Rollback for 688: manage_offer goes back to merchant-owner-only,
-- the radar reads go back to owner-only, and the penalty-day setters
-- go back to owner-only (ADM-006/007/009 return). No BEGIN/COMMIT.

DO $rollback688$
DECLARE
  r record;
  v_def text;
BEGIN
  FOR r IN
    SELECT * FROM (VALUES
      ('public.manage_offer(text,jsonb)',
       $a$  -- 688: the merchant owner keeps their own path; the platform owner
  -- or an admin holding OFFER_CREATE for the merchant's region may also
  -- manage the offer (ADM-006).
  IF v_merchant IS NULL
     OR NOT (public._is_merchant_owner_only(v_merchant)
             OR public.has_permission('OFFER_CREATE',
                    public._ops_scope_region(public._merchant_region_id(v_merchant)))) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;$a$,
       $i$  IF v_merchant IS NULL
     OR NOT public._is_merchant_owner_only(v_merchant) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;$i$),
      ('public.radar_overview(integer)',
       $a$  -- 688: radar is analytics/intelligence: the owner passes, as does an
  -- admin holding ANALYTICS_VIEW (there is no RADAR_* code in the 49).
  -- Writes stay owner-only.
  IF auth.uid() IS NULL OR NOT (public._is_owner_uid(auth.uid())
     OR public.has_permission('ANALYTICS_VIEW', NULL)) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;$a$,
       $i$  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;$i$),
      ('public.radar_drilldown(text,integer,integer)',
       $a$  -- 688: radar is analytics/intelligence: the owner passes, as does an
  -- admin holding ANALYTICS_VIEW (there is no RADAR_* code in the 49).
  -- Writes stay owner-only.
  IF auth.uid() IS NULL OR NOT (public._is_owner_uid(auth.uid())
     OR public.has_permission('ANALYTICS_VIEW', NULL)) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;$a$,
       $i$  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;$i$),
      ('public.radar_list_rules()',
       $a$  -- 688: radar is analytics/intelligence: the owner passes, as does an
  -- admin holding ANALYTICS_VIEW (there is no RADAR_* code in the 49).
  -- Writes stay owner-only.
  IF auth.uid() IS NULL OR NOT (public._is_owner_uid(auth.uid())
     OR public.has_permission('ANALYTICS_VIEW', NULL)) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;$a$,
       $i$  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;$i$),
      ('public.set_cancel_suspension_days(integer,text)',
       $a$  -- 688: the owner passes; a delegate must hold SETTINGS_EDIT (radius
  -- editing already works this way). The denial message is unchanged.
  IF NOT (public._is_owner_uid(v_uid)
          OR public.has_permission('SETTINGS_EDIT', NULL)) THEN
    RAISE EXCEPTION 'Only the platform owner can change the cancellation suspension duration';
  END IF;$a$,
       $i$  IF NOT public._is_owner_uid(v_uid) THEN
    RAISE EXCEPTION 'Only the platform owner can change the cancellation suspension duration';
  END IF;$i$),
      ('public.set_refusal_suspension_days(integer,text)',
       $a$  -- 688: the owner passes; a delegate must hold SETTINGS_EDIT (radius
  -- editing already works this way). The denial message is unchanged.
  IF NOT (public._is_owner_uid(v_uid)
          OR public.has_permission('SETTINGS_EDIT', NULL)) THEN
    RAISE EXCEPTION 'Only the platform owner can change the refusal suspension duration';
  END IF;$a$,
       $i$  IF NOT public._is_owner_uid(v_uid) THEN
    RAISE EXCEPTION 'Only the platform owner can change the refusal suspension duration';
  END IF;$i$)
    ) AS t(sig, anchor, ins)
  LOOP
    v_def := pg_get_functiondef(r.sig::regprocedure);
    IF (length(v_def) - length(replace(v_def, r.anchor, ''))) / length(r.anchor) <> 1 THEN
      RAISE EXCEPTION '688 rollback aborted: anchor not found exactly once in %', r.sig;
    END IF;
    EXECUTE replace(v_def, r.anchor, r.ins);
  END LOOP;
END $rollback688$;
