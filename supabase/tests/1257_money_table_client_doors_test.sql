-- 1257: the two doors are shut for a client role. Each assertion is a statement that SUCCEEDED
-- before this migration and must now be refused - which is the only thing that proves a revoke did
-- anything. Run as `authenticated`, not as the owner: a superuser bypasses every grant.
BEGIN;

DO $$
DECLARE
  v_refused boolean;
  v_msg     text;
BEGIN
  -- 1. a client role inserting an approved settlement.
  --    Two assertions, because a bare insufficient_privilege is not evidence: an unrelated missing
  --    EXECUTE grant also raises 42501, and in an early run of this file that satisfied the check
  --    while the table grant was still in place. The privilege must be gone BY NAME, and the
  --    refusal must name the table.
  IF has_table_privilege('authenticated', 'public.platform_settlements', 'INSERT') THEN
    RAISE EXCEPTION '1257: authenticated still holds INSERT on platform_settlements';
  END IF;
  v_refused := false;
  BEGIN
    SET LOCAL ROLE authenticated;
    INSERT INTO public.platform_settlements (admin_id, amount, status)
      VALUES (auth.uid(), 1, 'approved');
    RESET ROLE;
  EXCEPTION WHEN insufficient_privilege THEN
    v_refused := true;
    v_msg := SQLERRM;
    RESET ROLE;
  END;
  IF NOT v_refused THEN
    RAISE EXCEPTION '1257: authenticated can still insert into platform_settlements';
  END IF;
  IF v_msg NOT LIKE '%platform_settlements%' THEN
    RAISE EXCEPTION '1257: the INSERT was refused for a reason other than the table grant: %', v_msg;
  END IF;

  -- 2. a client role deleting a pos_sales row.
  IF has_table_privilege('authenticated', 'public.pos_sales', 'DELETE') THEN
    RAISE EXCEPTION '1257: authenticated still holds DELETE on pos_sales';
  END IF;
  v_refused := false;
  v_msg := '';
  BEGIN
    SET LOCAL ROLE authenticated;
    DELETE FROM public.pos_sales WHERE false;
    RESET ROLE;
  EXCEPTION WHEN insufficient_privilege THEN
    v_refused := true;
    v_msg := SQLERRM;
    RESET ROLE;
  END;
  IF NOT v_refused THEN
    RAISE EXCEPTION '1257: authenticated can still delete from pos_sales';
  END IF;
  IF v_msg NOT LIKE '%pos_sales%' THEN
    RAISE EXCEPTION '1257: the DELETE was refused for a reason other than the table grant: %', v_msg;
  END IF;

  -- 2b. the other two write verbs on pos_sales. Until this file they were closed only by the old
  --     policy being replaced with a FOR SELECT one, which means the next FOR UPDATE or FOR ALL
  --     policy would have reopened them with nothing to notice. They are revoked now, and asserted
  --     by privilege name rather than by row count: an update that touches zero rows because RLS
  --     filtered them passes for the wrong reason.
  IF has_table_privilege('authenticated', 'public.pos_sales', 'INSERT') THEN
    RAISE EXCEPTION '1257: authenticated still holds INSERT on pos_sales';
  END IF;
  IF has_table_privilege('authenticated', 'public.pos_sales', 'UPDATE') THEN
    RAISE EXCEPTION '1257: authenticated still holds UPDATE on pos_sales';
  END IF;
  v_refused := false;
  v_msg := '';
  BEGIN
    SET LOCAL ROLE authenticated;
    UPDATE public.pos_sales SET merchant_id = merchant_id WHERE false;
    RESET ROLE;
  EXCEPTION WHEN insufficient_privilege THEN
    v_refused := true;
    v_msg := SQLERRM;
    RESET ROLE;
  END;
  IF NOT v_refused THEN
    RAISE EXCEPTION '1257: authenticated can still issue an UPDATE against pos_sales';
  END IF;
  IF v_msg NOT LIKE '%pos_sales%' THEN
    RAISE EXCEPTION '1257: the UPDATE was refused for a reason other than the table grant: %', v_msg;
  END IF;

  -- 3. the SELECT half of the old admin policy is still there, so admin reads did not go with it.
  IF NOT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname='public' AND tablename='pos_sales'
                    AND policyname='pos_sales_admin' AND cmd='SELECT') THEN
    RAISE EXCEPTION '1257: pos_sales_admin is not SELECT-only';
  END IF;

  RAISE NOTICE '1257 money-table doors: both refused, admin read policy intact';
END $$;

ROLLBACK;
