-- 562: financial_receiving_accounts policy split.
--
-- Pre-image (baseline): two policies, both TO public:
--   "Anyone can view active receiving accounts"  FOR SELECT USING (is_active)
--   "Financial admins can manage receiving accounts" FOR ALL
--       USING / WITH CHECK has_financial_permission(auth.uid(),'manage_receiving_accounts')
-- The FOR ALL policy covers SELECT too and is evaluated for anon (which has no
-- EXECUTE on has_financial_permission), mixing the guest path with the admin
-- gate. New posture:
--   SELECT  active rows            TO authenticated (guests do not need the
--                                  payment receiving details; no client reads
--                                  the table directly, the RPCs are definer)
--   SELECT  all rows               TO authenticated for holders of the manage
--                                  permission (keeps what FOR ALL gave admins)
--   INSERT / UPDATE / DELETE       TO authenticated, same permission gate.
-- Table grants are not changed here.

DO $$
DECLARE v_n int;
BEGIN
  SELECT count(*) INTO v_n FROM pg_policies
   WHERE schemaname='public' AND tablename='financial_receiving_accounts';
  IF v_n = 2
     AND EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='financial_receiving_accounts'
                  AND policyname='Anyone can view active receiving accounts' AND cmd='SELECT'
                  AND roles = '{public}' AND qual ~ 'is_active')
     AND EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='financial_receiving_accounts'
                  AND policyname='Financial admins can manage receiving accounts' AND cmd='ALL'
                  AND roles = '{public}' AND qual ~ 'has_financial_permission'
                  AND with_check ~ 'has_financial_permission') THEN
    NULL; -- pre-image
  ELSIF EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='financial_receiving_accounts'
                 AND policyname='receiving_accounts_insert_admin') THEN
    NULL; -- already applied
  ELSE
    RAISE EXCEPTION '562 A0: financial_receiving_accounts policies drifted from the pinned pre-image (% policies)', v_n;
  END IF;
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid='public.financial_receiving_accounts'::regclass) THEN
    RAISE EXCEPTION '562 A0: RLS is off on financial_receiving_accounts';
  END IF;
END $$;

DROP POLICY IF EXISTS "Anyone can view active receiving accounts" ON public.financial_receiving_accounts;
DROP POLICY IF EXISTS "Financial admins can manage receiving accounts" ON public.financial_receiving_accounts;
DROP POLICY IF EXISTS receiving_accounts_select_active ON public.financial_receiving_accounts;
DROP POLICY IF EXISTS receiving_accounts_select_admin ON public.financial_receiving_accounts;
DROP POLICY IF EXISTS receiving_accounts_insert_admin ON public.financial_receiving_accounts;
DROP POLICY IF EXISTS receiving_accounts_update_admin ON public.financial_receiving_accounts;
DROP POLICY IF EXISTS receiving_accounts_delete_admin ON public.financial_receiving_accounts;

CREATE POLICY receiving_accounts_select_active ON public.financial_receiving_accounts
  FOR SELECT TO authenticated USING (is_active = true);
CREATE POLICY receiving_accounts_select_admin ON public.financial_receiving_accounts
  FOR SELECT TO authenticated
  USING (public.has_financial_permission(auth.uid(), 'manage_receiving_accounts'));
CREATE POLICY receiving_accounts_insert_admin ON public.financial_receiving_accounts
  FOR INSERT TO authenticated
  WITH CHECK (public.has_financial_permission(auth.uid(), 'manage_receiving_accounts'));
CREATE POLICY receiving_accounts_update_admin ON public.financial_receiving_accounts
  FOR UPDATE TO authenticated
  USING (public.has_financial_permission(auth.uid(), 'manage_receiving_accounts'))
  WITH CHECK (public.has_financial_permission(auth.uid(), 'manage_receiving_accounts'));
CREATE POLICY receiving_accounts_delete_admin ON public.financial_receiving_accounts
  FOR DELETE TO authenticated
  USING (public.has_financial_permission(auth.uid(), 'manage_receiving_accounts'));

DO $$
BEGIN
  ASSERT (SELECT count(*) FROM pg_policies WHERE schemaname='public' AND tablename='financial_receiving_accounts') = 5,
    '562: expected exactly 5 policies';
  ASSERT NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='financial_receiving_accounts'
                      AND (cmd='ALL' OR roles <> '{authenticated}')),
    '562: a policy is FOR ALL or not scoped to authenticated';
END $$;
