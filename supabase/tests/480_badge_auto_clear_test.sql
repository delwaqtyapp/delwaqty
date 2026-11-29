-- Run after 480. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
BEGIN;
DO $$
DECLARE
  d uuid := gen_random_uuid(); e uuid := gen_random_uuid(); b boolean; n int;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (d, 'z480.d@example.invalid'), (e, 'z480.e@example.invalid');
  UPDATE public.users SET role = 'driver', user_type = 'driver', verification_status = 'approved',
         verified_badge = true, verified_badge_by = e, verified_badge_at = now() WHERE id IN (d, e);
  -- unchanged account keeps its badge on unrelated updates
  UPDATE public.users SET full_name = 'x' WHERE id = d;
  SELECT verified_badge INTO b FROM public.users WHERE id = d;
  ASSERT b IS TRUE, '480 a: unrelated update must keep the badge';
  -- suspended -> cleared, stamps cleared, audit written
  UPDATE public.users SET account_status = 'suspended' WHERE id = d;
  ASSERT (SELECT verified_badge = false AND verified_badge_by IS NULL AND verified_badge_at IS NULL FROM public.users WHERE id = d),
    '480 b: suspension must clear the badge';
  SELECT count(*) INTO n FROM public.audit_log WHERE action = 'VERIFIED_BADGE_AUTO_REVOKED' AND resource_id = d::text;
  ASSERT n = 1, '480 c: one audit row expected, got ' || n;
  -- reactivation does not bring it back
  UPDATE public.users SET account_status = 'active' WHERE id = d;
  ASSERT (SELECT verified_badge FROM public.users WHERE id = d) IS FALSE, '480 d: reactivation must not re-grant';
  -- rejection clears too
  UPDATE public.users SET verification_status = 'rejected' WHERE id = e;
  ASSERT (SELECT verified_badge FROM public.users WHERE id = e) IS FALSE, '480 e: rejection must clear the badge';
END $$;
ROLLBACK;
