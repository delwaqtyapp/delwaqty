-- 599: badge document sources + platform-owner doc-less grant. Transaction-wrapped;
-- every fixture and resulting row rolls back.
-- Verifies:
--  * an approved member has no missing documents (verification already reviewed them);
--  * users-table document columns satisfy their document requirement;
--  * commercial_register stays work_request-only (no users column);
--  * the approved work_request + storage file path still satisfies;
--  * the platform owner can grant the badge to an approved member without documents;
--  * an admin with VERIFICATION_GRANT can grant once requirements are satisfied;
--  * a pending member still fails REVIEW_INCOMPLETE;
--  * get_verified_badge_status reports eligible for an approved member without documents.
-- Note: badge-eligible members are verification_status='approved', which itself
-- satisfies every document requirement, so DOCUMENTS_INCOMPLETE and the owner
-- bypass branch are unreachable through set_verified_badge by construction;
-- the bypass is defense-in-depth if the review gate ever loosens.
BEGIN;
DO $$
DECLARE
  o uuid := gen_random_uuid();
  adm uuid := gen_random_uuid();
  d1 uuid := gen_random_uuid();
  d2 uuid := gen_random_uuid();
  d3 uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid();
  d4 uuid := gen_random_uuid();
  d5 uuid := gen_random_uuid();
  wr uuid := gen_random_uuid();
  v_err text; v_state text; v_b boolean; v_s jsonb;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (o,o::text||'@x.i'),(adm,adm::text||'@x.i');
  UPDATE public.users SET role='owner' WHERE id=o;
  UPDATE public.users SET role='admin' WHERE id=adm;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (adm, o, true);
  INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by) VALUES (adm, 'VERIFICATION_GRANT', o);

  INSERT INTO auth.users(id,email) SELECT u, u::text||'@x.i' FROM unnest(ARRAY[d1,d2,d3,m1,d4,d5]) u;
  UPDATE public.users SET role='driver', account_status='active', verification_status='approved' WHERE id IN (d1,d5);
  UPDATE public.users SET role='driver', account_status='active', verification_status='pending' WHERE id IN (d2,d3,d4);
  UPDATE public.users SET role='merchant', account_status='active', verification_status='pending' WHERE id=m1;
  UPDATE public.users SET id_card_url=d2::text||'/id_card/1.jpg' WHERE id=d2;
  UPDATE public.users SET id_card_url=m1::text||'/id_card/1.jpg',
                          driving_license_url=m1::text||'/dl/1.jpg',
                          trade_license_url=m1::text||'/tl/1.jpg' WHERE id=m1;
  UPDATE public.users SET id_card_url=d5::text||'/id_card/1.jpg',
                          driving_license_url=d5::text||'/dl/1.jpg' WHERE id=d5;

  -- document sources
  ASSERT public._badge_missing_docs(d1) = '{}'::text[],
    '599A: approved member should have no missing documents: ' || public._badge_missing_docs(d1)::text;
  ASSERT public._badge_missing_docs(d2) = '{driving_license}'::text[],
    '599B: id_card_url should satisfy id_card: ' || public._badge_missing_docs(d2)::text;
  ASSERT public._badge_missing_docs(d3) = '{driving_license,id_card}'::text[],
    '599C: pending driver with nothing set: ' || public._badge_missing_docs(d3)::text;
  ASSERT public._badge_missing_docs(m1) = '{commercial_register}'::text[],
    '599D: commercial_register has no users column: ' || public._badge_missing_docs(m1)::text;

  INSERT INTO storage.objects(bucket_id, name) VALUES
    ('identity-documents', d4::text||'/id_card/1.jpg'),
    ('identity-documents', d4::text||'/driving_license/1.jpg');
  INSERT INTO public.work_requests(id, user_id, account_type, service, display_name, status, id_card_path, driving_license_path)
    VALUES (wr, d4, 'driver', 'rides', 'Synthetic driver', 'approved',
            d4::text||'/id_card/1.jpg', d4::text||'/driving_license/1.jpg');
  ASSERT public._badge_missing_docs(d4) = '{}'::text[],
    '599E: work_request path must keep satisfying: ' || public._badge_missing_docs(d4)::text;

  -- platform owner grants an approved member with no documents at all
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('role','authenticated',true);
  PERFORM public.set_verified_badge(d1, true, 'owner grant');
  v_b := (SELECT verified_badge FROM public.users WHERE id=d1);
  ASSERT v_b IS TRUE, '599F: owner grant on approved member without documents refused';
  ASSERT EXISTS (SELECT 1 FROM public.audit_log
                  WHERE action='VERIFIED_BADGE_GRANTED' AND resource_id=d1::text AND actor=o),
    '599F: grant not audited';

  -- eligible flag the drawer reads
  v_s := public.get_verified_badge_status(d1);
  ASSERT (v_s->>'eligible')::boolean IS TRUE, '599G: approved member should read eligible: ' || v_s::text;
  ASSERT (v_s->>'badge')::boolean IS TRUE, '599G: badge flag not reflected';

  -- admin with VERIFICATION_GRANT grants once requirements are satisfied
  PERFORM set_config('request.jwt.claim.sub', adm::text, true);
  PERFORM public.set_verified_badge(d5, true, 'admin grant');
  v_b := (SELECT verified_badge FROM public.users WHERE id=d5);
  ASSERT v_b IS TRUE, '599H: admin grant on documented approved member refused';

  -- a pending member still fails the review gate (documents never reached)
  v_err := NULL; v_state := NULL;
  BEGIN
    PERFORM public.set_verified_badge(d2, true, NULL);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; v_state := SQLSTATE; END;
  ASSERT v_err = 'REVIEW_INCOMPLETE', '599I: pending member should fail review: ' || COALESCE(v_err,'<no error>');

  PERFORM set_config('role','none',true);
END $$;
SELECT '599 badge docs users flow + owner bypass passed' AS result;
ROLLBACK;
