-- Test for migration 674: get_active_campaigns(p_locale, p_region_id).
-- Run after migration 674. Fixtures and rows roll back.
-- Verifies: NULL p_region_id keeps the saved-preference behavior, an explicit
-- region overrides it, a guest (auth.uid() NULL) sees national campaigns only
-- and a guest's explicit p_region_id cannot unlock regional campaigns, the
-- ACL matches the live set after the recreate, and the old signature is gone.
-- Rows visible only via the override keep the banner but lose the CTA code;
-- a garbage region returns national only.
-- Note: campaigns_set_creator forces status 'draft' on INSERT, so fixtures
-- publish with an UPDATE after the insert.
BEGIN;
DO $$
DECLARE
  cu uuid := gen_random_uuid();          -- customer with a saved preference
  rc uuid := gen_random_uuid();          -- country region
  g1 uuid := gen_random_uuid();          -- governorate 1 (the preference)
  g2 uuid := gen_random_uuid();          -- governorate 2 (the override)
  c_nat uuid := gen_random_uuid();       -- national campaign
  c_g1 uuid := gen_random_uuid();        -- targets g1
  c_g2 uuid := gen_random_uuid();        -- targets g2
  c_country uuid := gen_random_uuid();   -- targets the country (ancestor)
  v_cnt int;
  v_code text;
  v_type text;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (cu, cu::text || '@example.invalid');
  INSERT INTO public.users(id, email, role)
    VALUES (cu, cu::text || '@example.invalid', 'customer')
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'customer' WHERE id = cu;

  INSERT INTO public.regions(id, code, parent_region_id, type, name_ar) VALUES
    (rc, 'T674-EG', NULL, 'country', 'مصر'),
    (g1, 'T674-G1', rc, 'governorate', 'القاهرة'),
    (g2, 'T674-G2', rc, 'governorate', 'الإسكندرية');
  INSERT INTO public.user_region_preferences(user_id, region_id, source)
    VALUES (cu, g1, 'manual');

  INSERT INTO public.campaigns(id, code, campaign_type, name_ar) VALUES
    (c_nat, 'T674-NAT', 'announcement', 'وطني'),
    (c_g1, 'T674-G1', 'announcement', 'جي ١'),
    (c_g2, 'T674-G2', 'announcement', 'جي ٢'),
    (c_country, 'T674-C', 'announcement', 'دولة');
  -- campaigns_set_creator forces status 'draft' on INSERT; publish stepwise:
  -- the guard allows draft -> pending_review -> approved -> published only.
  UPDATE public.campaigns SET status = 'pending_review'
   WHERE id IN (c_nat, c_g1, c_g2, c_country);
  UPDATE public.campaigns SET status = 'approved'
   WHERE id IN (c_nat, c_g1, c_g2, c_country) AND status = 'pending_review';
  UPDATE public.campaigns
     SET status = 'published', published_at = now()
   WHERE id IN (c_nat, c_g1, c_g2, c_country) AND status = 'approved';
  INSERT INTO public.campaign_targets(campaign_id, region_id) VALUES
    (c_nat, NULL),
    (c_g1, g1),
    (c_g2, g2),
    (c_country, rc);
  INSERT INTO public.campaign_banners(campaign_id, placement, is_active, locale, priority, image_path, cta) VALUES
    (c_g1, 'home_carousel', true, 'ar', 1, 't674/g1.png', '{"type":"copy_code","code":"T674-G1CODE"}'::jsonb),
    (c_g2, 'home_carousel', true, 'ar', 1, 't674/g2.png', '{"type":"copy_code","code":"T674-G2CODE"}'::jsonb);

  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);

  -- 1. NULL region: the saved preference (g1) decides, as before 674.
  SELECT count(*) INTO v_cnt FROM public.get_active_campaigns('ar')
   WHERE id IN (c_nat, c_g1, c_country);
  IF v_cnt <> 3 THEN
    RAISE EXCEPTION 'NULL region: expected national + g1 + country, got %', v_cnt;
  END IF;
  SELECT count(*) INTO v_cnt FROM public.get_active_campaigns('ar')
   WHERE id = c_g2;
  IF v_cnt <> 0 THEN
    RAISE EXCEPTION 'NULL region: g2 campaign leaked into a g1 member feed';
  END IF;

  -- 2. Explicit region overrides the saved preference.
  SELECT count(*) INTO v_cnt FROM public.get_active_campaigns('ar', g2)
   WHERE id IN (c_nat, c_g2, c_country);
  IF v_cnt <> 3 THEN
    RAISE EXCEPTION 'explicit g2: expected national + g2 + country, got %', v_cnt;
  END IF;
  SELECT count(*) INTO v_cnt FROM public.get_active_campaigns('ar', g2)
   WHERE id = c_g1;
  IF v_cnt <> 0 THEN
    RAISE EXCEPTION 'explicit g2: g1 campaign did not drop out of the feed';
  END IF;

  -- 2b. Override-visible campaign keeps the banner but loses the redeemable code.
  SELECT cta ->> 'code' INTO v_code FROM public.get_active_campaigns('ar', g2)
   WHERE id = c_g2;
  IF v_code IS NOT NULL THEN
    RAISE EXCEPTION 'override: promo code leaked cross-region: %', v_code;
  END IF;
  SELECT cta ->> 'type' INTO v_type FROM public.get_active_campaigns('ar', g2)
   WHERE id = c_g2;
  IF v_type <> 'copy_code' THEN
    RAISE EXCEPTION 'override: CTA type lost on stripped banner';
  END IF;
  -- Saved-region campaign keeps its code.
  SELECT cta ->> 'code' INTO v_code FROM public.get_active_campaigns('ar')
   WHERE id = c_g1;
  IF v_code <> 'T674-G1CODE' THEN
    RAISE EXCEPTION 'saved region: promo code missing, got %', v_code;
  END IF;

  -- 2c. Garbage region: national only, no error.
  SELECT count(*) INTO v_cnt FROM public.get_active_campaigns('ar', gen_random_uuid())
   WHERE id = c_nat;
  IF v_cnt <> 1 THEN
    RAISE EXCEPTION 'garbage region: national campaign missing';
  END IF;
  SELECT count(*) INTO v_cnt FROM public.get_active_campaigns('ar', gen_random_uuid())
   WHERE id IN (c_g1, c_g2, c_country);
  IF v_cnt <> 0 THEN
    RAISE EXCEPTION 'garbage region: regional campaign leaked';
  END IF;

  -- 3. Guest (no JWT subject): national campaigns only.
  PERFORM set_config('request.jwt.claim.sub', '', true);
  SELECT count(*) INTO v_cnt FROM public.get_active_campaigns('ar')
   WHERE id = c_nat;
  IF v_cnt <> 1 THEN
    RAISE EXCEPTION 'guest: national campaign missing';
  END IF;
  SELECT count(*) INTO v_cnt FROM public.get_active_campaigns('ar')
   WHERE id IN (c_g1, c_g2, c_country);
  IF v_cnt <> 0 THEN
    RAISE EXCEPTION 'guest: a regional campaign leaked into the guest feed';
  END IF;
  -- A guest's explicit region must NOT unlock regional campaigns.
  SELECT count(*) INTO v_cnt FROM public.get_active_campaigns('ar', g1)
   WHERE id IN (c_g1, c_g2, c_country);
  IF v_cnt <> 0 THEN
    RAISE EXCEPTION 'guest: explicit p_region_id unlocked regional campaigns';
  END IF;
  SELECT count(*) INTO v_cnt FROM public.get_active_campaigns('ar', g1)
   WHERE id = c_nat;
  IF v_cnt <> 1 THEN
    RAISE EXCEPTION 'guest: national campaign missing with explicit region';
  END IF;

  -- 4. Zero-argument and one-argument calls resolve to the new signature.
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  SELECT count(*) INTO v_cnt FROM public.get_active_campaigns()
   WHERE id = c_g1;
  IF v_cnt <> 1 THEN
    RAISE EXCEPTION 'zero-argument call did not keep the saved-preference behavior';
  END IF;

  -- 5. The ACL matches the live set on the recreated function.
  IF NOT has_function_privilege(
       'authenticated', 'public.get_active_campaigns(text,uuid)', 'EXECUTE')
     OR NOT has_function_privilege(
       'service_role', 'public.get_active_campaigns(text,uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'ACL: a live role lost EXECUTE on get_active_campaigns';
  END IF;
  IF has_function_privilege(
       'anon', 'public.get_active_campaigns(text,uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'ACL: get_active_campaigns is executable beyond the live set';
  END IF;

  -- 6. The old one-argument signature is gone (no ambiguous overload).
  IF EXISTS (
    SELECT 1 FROM pg_proc p
      JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public'
       AND p.proname = 'get_active_campaigns'
       AND p.pronargs = 1
  ) THEN
    RAISE EXCEPTION 'the pre-674 one-argument signature still exists';
  END IF;
END $$;
ROLLBACK;
