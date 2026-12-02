-- 611: platform-owner doc-less badge grant. Transaction-wrapped; every
-- fixture and resulting row rolls back. 477's document rule is unchanged
-- (_badge_missing_docs untouched); the owner bypass is the only new path.
-- Verifies:
--  * a non-owner admin is refused DOCUMENTS_INCOMPLETE on a doc-less
--    approved member (477 rule for everyone else);
--  * the platform owner grants the same member without documents, audited
--    with granted_without_documents_by_owner + detail + missing list;
--  * the status read-back shows badge granted, still not eligible, with the
--    missing documents listed;
--  * an admin with VERIFICATION_GRANT grants once 477's work_request +
--    storage path is satisfied;
--  * a pending member still fails REVIEW_INCOMPLETE.
-- Pattern note: after acting as 'authenticated', reads reset role to
-- postgres first - the read-back is subject to RLS otherwise (the CI
-- failure behind #1157's report).
BEGIN;
DO $$
DECLARE
  o uuid := gen_random_uuid();
  adm uuid := gen_random_uuid();
  d6 uuid := gen_random_uuid();
  d5 uuid := gen_random_uuid();
  d2 uuid := gen_random_uuid();
  wr uuid := gen_random_uuid();
  v_err text; v_state text; v_b boolean; v_s jsonb;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (o,o::text||'@x.i'),(adm,adm::text||'@x.i');
  UPDATE public.users SET role='owner' WHERE id=o;
  UPDATE public.users SET role='admin' WHERE id=adm;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (adm, o, true);
  INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by) VALUES (adm, 'VERIFICATION_GRANT', o);

  INSERT INTO auth.users(id,email) SELECT u, u::text||'@x.i' FROM unnest(ARRAY[d6,d5,d2]) u;
  UPDATE public.users SET role='driver', account_status='active', verification_status='approved' WHERE id IN (d6,d5);
  UPDATE public.users SET role='driver', account_status='active', verification_status='pending' WHERE id=d2;
  UPDATE public.users SET id_card_url=d2::text||'/id_card/1.jpg' WHERE id=d2;

  -- 611A: doc-less approved member reports all required documents missing
  -- (477 rule: member-written users-table URLs do not count).
  ASSERT public._badge_missing_docs(d6) = '{driving_license,id_card}'::text[],
    '611A: doc-less approved member should report all required docs: ' || public._badge_missing_docs(d6)::text;

  -- 611B (#1142): a non-owner admin is refused on the doc-less member.
  PERFORM set_config('request.jwt.claim.sub', adm::text, true);
  PERFORM set_config('role','authenticated',true);
  v_err := NULL; v_state := NULL;
  BEGIN
    PERFORM public.set_verified_badge(d6, true, 'admin grant attempt');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; v_state := SQLSTATE; END;
  PERFORM set_config('role','postgres',true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  ASSERT v_err = 'DOCUMENTS_INCOMPLETE',
    '611B: admin should be refused on doc-less approved member: ' || COALESCE(v_err,'<no error>');
  ASSERT (SELECT verified_badge FROM public.users WHERE id=d6) IS NOT TRUE,
    '611B: refused grant changed the badge';

  -- 611C (#1142): the platform owner grants the same member without
  -- documents; the grant is audited as granted_without_documents_by_owner.
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('role','authenticated',true);
  PERFORM public.set_verified_badge(d6, true, 'owner grant');
  PERFORM set_config('role','postgres',true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  v_b := (SELECT verified_badge FROM public.users WHERE id=d6);
  ASSERT v_b IS TRUE, '611C: owner grant on approved member without documents refused';
  ASSERT EXISTS (SELECT 1 FROM public.audit_log
                  WHERE action='VERIFIED_BADGE_GRANTED' AND resource_id=d6::text AND actor=o
                    AND after->>'granted_without_documents_by_owner' = 'true'
                    AND after->>'detail' = 'granted without documents by owner'
                    AND after->'missing_documents' @> '["driving_license"]'::jsonb),
    '611C: doc-less owner grant not audited with the bypass marker';

  -- 611D: the status the drawer reads: badge granted, still not eligible,
  -- missing documents still listed. get_verified_badge_status requires an
  -- active-admin uid (481), so call it as the owner (role stays postgres).
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  v_s := public.get_verified_badge_status(d6);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  ASSERT (v_s->>'badge')::boolean IS TRUE, '611D: badge flag not reflected: ' || v_s::text;
  ASSERT (v_s->>'eligible')::boolean IS NOT TRUE, '611D: doc-less member must not read eligible: ' || v_s::text;
  ASSERT v_s->'missing_documents' @> '["driving_license","id_card"]'::jsonb
      OR v_s->'missing_documents' @> '["id_card","driving_license"]'::jsonb,
    '611D: missing documents not reported: ' || v_s::text;

  -- 611E: admin with VERIFICATION_GRANT grants once 477's work_request +
  -- storage path satisfies every required document.
  INSERT INTO storage.buckets(id, name) VALUES ('identity-documents', 'identity-documents') ON CONFLICT DO NOTHING;
  INSERT INTO storage.objects(bucket_id, name) VALUES
    ('identity-documents', d5::text||'/id_card/1.jpg'),
    ('identity-documents', d5::text||'/driving_license/1.jpg');
  INSERT INTO public.work_requests(id, user_id, account_type, service, display_name, status, id_card_path, driving_license_path)
    VALUES (wr, d5, 'driver', 'rides', 'Synthetic driver', 'approved',
            d5::text||'/id_card/1.jpg', d5::text||'/driving_license/1.jpg');
  PERFORM set_config('request.jwt.claim.sub', adm::text, true);
  PERFORM set_config('role','authenticated',true);
  PERFORM public.set_verified_badge(d5, true, 'admin grant');
  PERFORM set_config('role','postgres',true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  v_b := (SELECT verified_badge FROM public.users WHERE id=d5);
  ASSERT v_b IS TRUE, '611E: admin grant on documented approved member refused';

  -- 611F: a pending member still fails the review gate.
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM set_config('role','authenticated',true);
  v_err := NULL; v_state := NULL;
  BEGIN
    PERFORM public.set_verified_badge(d2, true, NULL);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; v_state := SQLSTATE; END;
  PERFORM set_config('role','postgres',true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  ASSERT v_err = 'REVIEW_INCOMPLETE', '611F: pending member should fail review: ' || COALESCE(v_err,'<no error>');
END $$;
SELECT '611 badge owner doc-less grant passed' AS result;
ROLLBACK;
