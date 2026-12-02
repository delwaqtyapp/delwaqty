-- 599: badge document sources + platform-owner doc-less grant. Transaction-wrapped;
-- every fixture and resulting row rolls back.
-- Verifies:
--  * users-table document columns satisfy their document requirement;
--  * verification_status='approved' alone does NOT satisfy documents
--    (review #1140/#1141), so a doc-less approved member reports missing docs;
--  * commercial_register stays work_request-only (no users column);
--  * the approved work_request + storage file path still satisfies;
--  * a non-owner admin is refused DOCUMENTS_INCOMPLETE on a doc-less approved
--    member (review #1142);
--  * the platform owner can grant the badge to an approved member without
--    documents, audited as granted_without_documents_by_owner (review #1142);
--  * an admin with VERIFICATION_GRANT can grant once requirements are satisfied;
--  * a pending member still fails REVIEW_INCOMPLETE.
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
  d6 uuid := gen_random_uuid();
  wr uuid := gen_random_uuid();
  v_err text; v_state text; v_b boolean; v_s jsonb;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (o,o::text||'@x.i'),(adm,adm::text||'@x.i');
  UPDATE public.users SET role='owner' WHERE id=o;
  UPDATE public.users SET role='admin' WHERE id=adm;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (adm, o, true);
  INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by) VALUES (adm, 'VERIFICATION_GRANT', o);

  INSERT INTO auth.users(id,email) SELECT u, u::text||'@x.i' FROM unnest(ARRAY[d1,d2,d3,m1,d4,d5,d6]) u;
  UPDATE public.users SET role='driver', account_status='active', verification_status='approved' WHERE id IN (d1,d5,d6);
  UPDATE public.users SET role='driver', account_status='active', verification_status='pending' WHERE id IN (d2,d3,d4);
  UPDATE public.users SET role='merchant', account_status='active', verification_status='pending' WHERE id=m1;
  UPDATE public.users SET id_card_url=d2::text||'/id_card/1.jpg' WHERE id=d2;
  UPDATE public.users SET id_card_url=m1::text||'/id_card/1.jpg',
                          driving_license_url=m1::text||'/dl/1.jpg',
                          trade_license_url=m1::text||'/tl/1.jpg' WHERE id=m1;
  UPDATE public.users SET id_card_url=d5::text||'/id_card/1.jpg',
                          driving_license_url=d5::text||'/dl/1.jpg' WHERE id=d5;

  -- document sources
  ASSERT public._badge_missing_docs(d1) = '{driving_license,id_card}'::text[],
    '599A: approved status alone must not satisfy documents: ' || public._badge_missing_docs(d1)::text;
  ASSERT public._badge_missing_docs(d2) = '{driving_license}'::text[],
    '599B: id_card_url should satisfy id_card: ' || public._badge_missing_docs(d2)::text;
  ASSERT public._badge_missing_docs(d3) = '{driving_license,id_card}'::text[],
    '599C: pending driver with nothing set: ' || public._badge_missing_docs(d3)::text;
  ASSERT public._badge_missing_docs(m1) = '{commercial_register}'::text[],
    '599D: commercial_register has no users column: ' || public._badge_missing_docs(m1)::text;

  INSERT INTO storage.buckets(id, name) VALUES ('identity-documents', 'identity-documents') ON CONFLICT DO NOTHING;
  INSERT INTO storage.objects(bucket_id, name) VALUES
    ('identity-documents', d4::text||'/id_card/1.jpg'),
    ('identity-documents', d4::text||'/driving_license/1.jpg');
  INSERT INTO public.work_requests(id, user_id, account_type, service, display_name, status, id_card_path, driving_license_path)
    VALUES (wr, d4, 'driver', 'rides', 'Synthetic driver', 'approved',
            d4::text||'/id_card/1.jpg', d4::text||'/driving_license/1.jpg');
  ASSERT public._badge_missing_docs(d4) = '{}'::text[],
    '599E: work_request path must keep satisfying: ' || public._badge_missing_docs(d4)::text;

  -- 599F (#1142): a non-owner admin is refused on a doc-less approved member
  PERFORM set_config('request.jwt.claim.sub', adm::text, true);
  PERFORM set_config('role','authenticated',true);
  v_err := NULL; v_state := NULL;
  BEGIN
    PERFORM public.set_verified_badge(d6, true, 'admin grant attempt');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; v_state := SQLSTATE; END;
  ASSERT v_err = 'DOCUMENTS_INCOMPLETE',
    '599F: admin should be refused on doc-less approved member: ' || COALESCE(v_err,'<no error>');
  ASSERT (SELECT verified_badge FROM public.users WHERE id=d6) IS NOT TRUE,
    '599F: refused grant changed the badge';

  -- 599G (#1142): the platform owner grants the same member without
  -- documents; the grant is audited as granted_without_documents_by_owner.
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM public.set_verified_badge(d6, true, 'owner grant');
  v_b := (SELECT verified_badge FROM public.users WHERE id=d6);
  ASSERT v_b IS TRUE, '599G: owner grant on approved member without documents refused';
  ASSERT EXISTS (SELECT 1 FROM public.audit_log
                  WHERE action='VERIFIED_BADGE_GRANTED' AND resource_id=d6::text AND actor=o
                    AND after->>'granted_without_documents_by_owner' = 'true'
                    AND after->>'detail' = 'granted without documents by owner'),
    '599G: doc-less owner grant not audited with the bypass marker';

  -- 599H: the status the drawer reads: badge granted, still not "eligible"
  -- (documents stay missing) so the row keeps showing what is missing.
  v_s := public.get_verified_badge_status(d6);
  ASSERT (v_s->>'badge')::boolean IS TRUE, '599H: badge flag not reflected: ' || v_s::text;
  ASSERT (v_s->>'eligible')::boolean IS NOT TRUE, '599H: doc-less member must not read eligible: ' || v_s::text;
  ASSERT v_s->'missing_documents' @> '["driving_license","id_card"]'::jsonb
      OR v_s->'missing_documents' @> '["id_card","driving_license"]'::jsonb,
    '599H: missing documents not reported: ' || v_s::text;

  -- 599I: admin with VERIFICATION_GRANT grants once requirements are satisfied
  PERFORM set_config('request.jwt.claim.sub', adm::text, true);
  PERFORM public.set_verified_badge(d5, true, 'admin grant');
  v_b := (SELECT verified_badge FROM public.users WHERE id=d5);
  ASSERT v_b IS TRUE, '599I: admin grant on documented approved member refused';

  -- 599J: a pending member still fails the review gate (documents never reached)
  v_err := NULL; v_state := NULL;
  BEGIN
    PERFORM public.set_verified_badge(d2, true, NULL);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; v_state := SQLSTATE; END;
  ASSERT v_err = 'REVIEW_INCOMPLETE', '599J: pending member should fail review: ' || COALESCE(v_err,'<no error>');

  PERFORM set_config('role','none',true);
END $$;
SELECT '599 badge docs users flow + owner bypass passed' AS result;
ROLLBACK;
