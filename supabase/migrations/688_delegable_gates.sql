-- 688: open three owner-only gates to the admins who hold the code (ADM-006 + ADM-007 + ADM-009).
--
-- These three findings share one root cause: the server hard-codes
-- "owner only" and never consults the granted code.
--
-- ADM-006 manage_offer: the RPC admits only the merchant owner
-- (_is_merchant_owner_only). An admin holding OFFER_CREATE gets
-- FORBIDDEN. Fix: the platform owner or an admin holding OFFER_CREATE
-- for the merchant's region may manage the offer; the merchant owner
-- keeps their own path. (The admin app creates offers through the
-- "offers admin manage" table policy today; this opens the
-- merchant-path RPC to OFFER_CREATE admins, as the finding requires.)
-- The 617 test (a customer gets FORBIDDEN, the merchant owner
-- succeeds) still passes: the customer holds no OFFER_CREATE.
--
-- ADM-007 radar: overview / drilldown / list_rules raise FORBIDDEN
-- for every non-owner. There is no RADAR_* code in the 49, so the
-- reads open to ANALYTICS_VIEW (the closest existing code — radar is
-- analytics/intelligence). The writes (radar_set_threshold,
-- radar_set_rule) STAY owner-only. The 527 test (a customer and a
-- merchant are refused) still passes: neither holds ANALYTICS_VIEW.
--
-- ADM-009 penalty-day setters: set_cancel_suspension_days and
-- set_refusal_suspension_days are owner-only although SETTINGS_EDIT
-- exists (radius editing already works that way). Fix: the owner or a
-- SETTINGS_EDIT holder may set them. The denial message is unchanged,
-- so the 393 test (the country-admin fixture, which holds no grants,
-- is refused with exactly that message) still passes.
--
-- Delegation scope: the three ANALYTICS_VIEW reads and the two SETTINGS_EDIT
-- setters ask has_permission per region the actor is assigned to, never with a
-- NULL region. 803 stopped a NULL region from widening: it resolves to the
-- actor's own region only when he holds exactly one assignment, so a
-- multi-region admin would silently lose radar reads and both setters.
-- manage_offer already passes an explicit region (the merchant's).
--
-- Anchor-patched in the 658 style: each anchor must occur exactly
-- once in its function, else the migration aborts. No BEGIN/COMMIT
-- (from 470).

DO $m688$
DECLARE
  r record;
  v_def text;
BEGIN
  FOR r IN
    SELECT * FROM (VALUES
      -- ─── manage_offer: admit the platform owner / OFFER_CREATE admins ─
      ('public.manage_offer(text,jsonb)',
       $a$  IF v_merchant IS NULL
     OR NOT public._is_merchant_owner_only(v_merchant) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;$a$,
       $i$  -- 688: the merchant owner keeps their own path; the platform owner
  -- or an admin holding OFFER_CREATE for the merchant's region may also
  -- manage the offer (ADM-006).
  IF v_merchant IS NULL
     OR NOT (public._is_merchant_owner_only(v_merchant)
             OR public.has_permission('OFFER_CREATE',
                    public._ops_scope_region(public._merchant_region_id(v_merchant)))) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;$i$),
      -- ─── radar_overview: reads open to ANALYTICS_VIEW ──────────────────
      ('public.radar_overview(integer)',
       $a$  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;$a$,
       $i$  -- 688: radar is analytics/intelligence: the owner passes, as does an
  -- admin holding ANALYTICS_VIEW (there is no RADAR_* code in the 49).
  -- Writes stay owner-only.
  IF auth.uid() IS NULL OR NOT (public._is_owner_uid(auth.uid())
     OR EXISTS (SELECT 1 FROM public.admin_region_assignments a
                WHERE a.admin_id = auth.uid()
                  AND public.has_permission('ANALYTICS_VIEW', a.region_id))) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;$i$),
      -- ─── radar_drilldown: reads open to ANALYTICS_VIEW ─────────────────
      ('public.radar_drilldown(text,integer,integer)',
       $a$  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;$a$,
       $i$  -- 688: radar is analytics/intelligence: the owner passes, as does an
  -- admin holding ANALYTICS_VIEW (there is no RADAR_* code in the 49).
  -- Writes stay owner-only.
  IF auth.uid() IS NULL OR NOT (public._is_owner_uid(auth.uid())
     OR EXISTS (SELECT 1 FROM public.admin_region_assignments a
                WHERE a.admin_id = auth.uid()
                  AND public.has_permission('ANALYTICS_VIEW', a.region_id))) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;$i$),
      -- ─── radar_list_rules: reads open to ANALYTICS_VIEW ────────────────
      ('public.radar_list_rules()',
       $a$  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;$a$,
       $i$  -- 688: radar is analytics/intelligence: the owner passes, as does an
  -- admin holding ANALYTICS_VIEW (there is no RADAR_* code in the 49).
  -- Writes stay owner-only.
  IF auth.uid() IS NULL OR NOT (public._is_owner_uid(auth.uid())
     OR EXISTS (SELECT 1 FROM public.admin_region_assignments a
                WHERE a.admin_id = auth.uid()
                  AND public.has_permission('ANALYTICS_VIEW', a.region_id))) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;$i$),
      -- ─── set_cancel_suspension_days: admit SETTINGS_EDIT ───────────────
      ('public.set_cancel_suspension_days(integer,text)',
       $a$  IF NOT public._is_owner_uid(v_uid) THEN
    RAISE EXCEPTION 'Only the platform owner can change the cancellation suspension duration';
  END IF;$a$,
       $i$  -- 688: the owner passes; a delegate must hold SETTINGS_EDIT (radius
  -- editing already works this way). The denial message is unchanged.
  IF NOT (public._is_owner_uid(v_uid)
          OR EXISTS (SELECT 1 FROM public.admin_region_assignments a
                     WHERE a.admin_id = v_uid
                       AND public.has_permission('SETTINGS_EDIT', a.region_id))) THEN
    RAISE EXCEPTION 'Only the platform owner can change the cancellation suspension duration';
  END IF;$i$),
      -- ─── set_refusal_suspension_days: admit SETTINGS_EDIT ──────────────
      ('public.set_refusal_suspension_days(integer,text)',
       $a$  IF NOT public._is_owner_uid(v_uid) THEN
    RAISE EXCEPTION 'Only the platform owner can change the refusal suspension duration';
  END IF;$a$,
       $i$  -- 688: the owner passes; a delegate must hold SETTINGS_EDIT (radius
  -- editing already works this way). The denial message is unchanged.
  IF NOT (public._is_owner_uid(v_uid)
          OR EXISTS (SELECT 1 FROM public.admin_region_assignments a
                     WHERE a.admin_id = v_uid
                       AND public.has_permission('SETTINGS_EDIT', a.region_id))) THEN
    RAISE EXCEPTION 'Only the platform owner can change the refusal suspension duration';
  END IF;$i$)
    ) AS t(sig, anchor, ins)
  LOOP
    v_def := pg_get_functiondef(r.sig::regprocedure);
    IF (length(v_def) - length(replace(v_def, r.anchor, ''))) / length(r.anchor) <> 1 THEN
      RAISE EXCEPTION '688 aborted: anchor not found exactly once in %', r.sig;
    END IF;
    EXECUTE replace(v_def, r.anchor, r.ins);
  END LOOP;
END $m688$;
