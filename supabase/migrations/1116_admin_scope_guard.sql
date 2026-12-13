-- ---------- measured pins, 2026-12-07 (local PG 16.2, in the 1116 state) ----------
-- Every policy below renders to its pin after 1116, and re-applying 1116's five
-- ALTER POLICY expressions restores exactly these values, so a re-apply cannot drift one:
--   merchant_ledger.merchant_ledger_read_own                qual       a7864a43c33f163f8b44118e8c1460e7
--   merchant_payout_requests.merchant_payout_requests_read_own qual    a7864a43c33f163f8b44118e8c1460e7
--   driver_obligations.driver_obligations_read_own          qual       f1b34983c53d1c2977fff76fabd3ed8d
--   order_tracking.ot_insert_participants                   with_check a2068368ce58572cf5543c55c457c018
--   order_tracking.ot_view_participants                     qual       981f4f9985061676f79b0e99350fc248
-- Perturbed to USING (true) or WITH CHECK (true), all five render
-- b326b5062b2f0e69046810717534cb09, so no pin above is satisfiable by a loosened policy.

-- 1116_admin_scope_guard.sql
--
-- WHY THIS EXISTS. Five policies put an admin arm in _ops_scope_region as the first
-- arm of an OR whose later arms are the merchant owner, the driver or the order
-- participant:
--
--   merchant_ledger_read_own, merchant_payout_requests_read_own,
--   driver_obligations_read_own, order_tracking ot_insert_participants,
--   order_tracking ot_view_participants
--
-- A function argument is evaluated before the call, and Postgres does not guarantee
-- the evaluation order of OR, so the region call runs for readers it was never
-- written for. With one root region that is invisible: the call resolves to the root
-- and the later arm answers. With two roots it raises, and it raises for them.
--
-- MEASURED, on staging, one rolled-back transaction, 1007 applied, a second root
-- region inserted, a merchant with no coordinates, each read under SET LOCAL ROLE
-- authenticated with the JWT sub set per actor:
--
--   merchant owner reads merchant_ledger   => RAISED: ops_scope_region: 2 root regions exist
--   driver reads driver_obligations        => RAISED: ops_scope_region: 2 root regions exist
--   customer reads order_tracking          => RAISED: ops_scope_region: 2 root regions exist
--   owner reads merchant_ledger            => RAISED: ops_scope_region: 2 root regions exist
--
-- The raise in all four lines is 1007's, not master's. The body on master is 361's:
-- LANGUAGE sql, 259 characters, which cannot RAISE at all and returns the first root
-- instead. So the four lines above are a property of a database with 1007 applied, and
-- without it the defect this file repairs cannot be observed - the region call answers
-- quietly and the later arm answers with it. The preflight below refuses to run where
-- 1007's body is not the installed one, rather than repairing a database where the
-- symptom cannot appear and the control in the test cannot pass.
--
-- The fourth is the one that decides the shape of the fix: the owner raises too,
-- because the wrapper's argument is evaluated before _admin_write_scope can
-- short-circuit for him. So the repair cannot lean on that short-circuit; it has to
-- stop the argument being evaluated at all.
--
-- WHAT IT DOES. Adds public._admin_scope_guard(p_region uuid) and rewrites the admin
-- arm of those five policies to call it. The guard is a CASE, and CASE evaluates only
-- the branch it selects:
--
--   owner            -> true, without evaluating the region call;
--   active admin     -> _admin_write_scope(_ops_scope_region(p_region)), which is
--                       exactly today's answer for an admin, including the refusal
--                       when a NULL-region row meets more than one root;
--   everyone else    -> false, without evaluating the region call.
--
-- WHAT IT DOES NOT DO. It is not a region resolver and it does not decide what a
-- NULL region means. That is _ops_scope_region's question and the ADR's answer; this
-- only decides whether the region call runs. It also does not touch the later arms of
-- any policy: the merchant owner, the driver and the participant see exactly what
-- they saw before, and the test proves that by row count.
--
-- EXECUTE ON THIS HELPER IS GRANTED EXPLICITLY, AND THAT IS LOAD-BEARING. An RLS
-- policy calls the function as the querying role, so a role without EXECUTE does not
-- get a false - it gets "permission denied for function _admin_scope_guard" on a read
-- of a table it is otherwise allowed to read. Do not revoke it for consistency with
-- 1007, 1013 or 356; a later reader will find it precisely because it looks like an
-- oversight, and the repair would break five policies.
--
-- MEASURED, 2026-12-07, staging, one rolled-back transaction: a function created by
-- postgres in public today gets PUBLIC EXECUTE anyway (has_function_privilege for
-- authenticated and anon both true), so the five policies work with no grant at all;
-- and with EXECUTE revoked from PUBLIC, anon and authenticated, a read through such a
-- policy fails with 42501 permission denied for function. The second half is the point:
-- the file would otherwise be resting on a built-in default that 667's default-ACL
-- work exists to change, and the failure would arrive after a green migration as a
-- broken table. So the grant is written here rather than inherited from the default,
-- and the two helpers the same policies call carry the same explicit grants -
-- _merchant_region_id at 356:89 and _owns_merchant_row at 449:270, the latter after an
-- explicit REVOKE FROM PUBLIC at 449:267. This file was the odd one out.
--
-- ORDERING. 1116 requires 1007 and must apply after it. It changes no function that
-- 1007 defines, but its test's control asserts on the raise that only 1007's body can
-- produce, so "either order" is not true and the preflight enforces it by hash. 1007 is
-- 1007_ops_scope_region_single_root.sql, on sec/1007-ops-scope-single-root, PR #1071.
-- Consequence, stated plainly because a merge lane that finds this blocked will look for
-- a way round it: #1089 cannot land before #1071. There is no way round it that is not a
-- weaker test.

-- ---------- preflight: the five expressions must be the ones this file was cut against ----------
-- Pinned by md5 of the stored expression, not by substring: a LIKE passes an
-- expression that keeps the shape and changes who it lets in. The pins were read from
-- pg_policy on staging on 2026-12-07, where production is identical.
DO $pre1116$
DECLARE
  r record;
  v_q text; v_w text;
  v_ops_md5 text; v_ops_len int;
  -- 1007's body of public._ops_scope_region(uuid): PL/pgSQL, and the only body that can
  -- raise "N root regions exist". Measured from the file, not from a database - and from the
  -- FOLDED body, which is what 1007 installs on a master carrying #1071: the pre-fold body
  -- (8cf90cc021370faf0b3b81611d0fcbb6 / 1125) is not what any target runs, so pinning it made
  -- this file refuse a correct database. Re-cut from
  -- 1007_ops_scope_region_single_root.sql on sec/1007-ops-scope-single-root at de2926da.
  c_1007_md5 constant text := 'a283d18a2f3422ea38a3a788d8dcbe36';
  c_1007_len constant int  := 1142;
BEGIN
  -- The dependency, enforced rather than assumed.
  SELECT md5(p.prosrc), length(p.prosrc) INTO v_ops_md5, v_ops_len
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.oid = to_regprocedure('public._ops_scope_region(uuid)');

  IF v_ops_md5 IS NULL THEN
    RAISE EXCEPTION '1116 preflight: public._ops_scope_region(uuid) does not exist, so this file is being applied to a database it was not written against'
      USING ERRCODE='raise_exception';
  END IF;

  IF v_ops_md5 <> c_1007_md5 OR v_ops_len <> c_1007_len THEN
    RAISE EXCEPTION '1116 preflight: _ops_scope_region is not 1007''s body (md5 %, % chars; 1007 installs % / %). Without 1007 a region-less entity with more than one root resolves quietly to the first root instead of raising, so this file''s control asserts on an error nothing would raise. Apply 1007_ops_scope_region_single_root.sql first: #1089 cannot land before #1071.',
      v_ops_md5, v_ops_len, c_1007_md5, c_1007_len
      USING ERRCODE='raise_exception';
  END IF;
  FOR r IN
    SELECT * FROM (VALUES
      ('merchant_ledger','merchant_ledger_read_own','708b5fbb79c05a71196d9d550d367530','d41d8cd98f00b204e9800998ecf8427e','a7864a43c33f163f8b44118e8c1460e7','d41d8cd98f00b204e9800998ecf8427e'),
      ('merchant_payout_requests','merchant_payout_requests_read_own','708b5fbb79c05a71196d9d550d367530','d41d8cd98f00b204e9800998ecf8427e','a7864a43c33f163f8b44118e8c1460e7','d41d8cd98f00b204e9800998ecf8427e'),
      ('driver_obligations','driver_obligations_read_own','650e70b14b534a1690ccbde46724db19','d41d8cd98f00b204e9800998ecf8427e','f1b34983c53d1c2977fff76fabd3ed8d','d41d8cd98f00b204e9800998ecf8427e'),
      ('order_tracking','ot_insert_participants','d41d8cd98f00b204e9800998ecf8427e','b755f0b60fc34e86e9bd779afc3e9029','d41d8cd98f00b204e9800998ecf8427e','a2068368ce58572cf5543c55c457c018'),
      ('order_tracking','ot_view_participants','7a931fefd1008e9d06824d357b75b264','d41d8cd98f00b204e9800998ecf8427e','981f4f9985061676f79b0e99350fc248','d41d8cd98f00b204e9800998ecf8427e')
    ) v(tbl, pol, qmd5, wmd5, post_qmd5, post_wmd5)
  LOOP
    SELECT COALESCE(pg_get_expr(p.polqual,p.polrelid),''), COALESCE(pg_get_expr(p.polwithcheck,p.polrelid),'')
      INTO v_q, v_w
      FROM pg_policy p JOIN pg_class c ON c.oid=p.polrelid JOIN pg_namespace ns ON ns.oid=c.relnamespace
     WHERE ns.nspname='public' AND c.relname=r.tbl AND p.polname=r.pol;

    -- NOT FOUND is the case this branch exists for, and it is the only one that can
    -- detect it: a dropped or renamed policy returns no row, and the pin below would
    -- otherwise report "not the expression this file was cut against" when the truth
    -- is "this policy is not here". The COALESCE above means v_q and v_w are the empty
    -- string, never NULL, on both paths - a policy with no USING clause and a policy
    -- that does not exist are indistinguishable through those two variables, which is
    -- why the row's absence is the condition and not the value.
    IF NOT FOUND THEN
      RAISE EXCEPTION '1116 preflight: policy %.% does not exist. Refusing to guess what to replace.', r.tbl, r.pol
        USING ERRCODE='raise_exception';
    END IF;

    -- A policy that already carries the guard is "already applied" only when the rendered
    -- expression is the one this file installs. Presence of the name is not that: a policy
    -- can mention _admin_scope_guard and still let someone in, so the pin decides and the
    -- substring does not. The post-image pins are filled from a rehearsal run of this file;
    -- while they are unfilled this branch refuses rather than skipping on a name.
    IF v_q LIKE '%_admin_scope_guard(%' OR v_w LIKE '%_admin_scope_guard(%' THEN
      IF r.post_qmd5 = '00000000000000000000000000000000' OR r.post_wmd5 = '00000000000000000000000000000000' THEN
        RAISE EXCEPTION '1116 preflight: policy %.% already mentions _admin_scope_guard, and this file cannot tell whether it is the expression 1116 installs because the post-image pins are unfilled. Fill post_qmd5 and post_wmd5 from a rehearsal run, or put the policy back to the pinned pre-image. A name is not a match.', r.tbl, r.pol
          USING ERRCODE='raise_exception';
      END IF;
      IF md5(v_q) = r.post_qmd5 AND md5(v_w) = r.post_wmd5 THEN
        RAISE NOTICE '1116: %.% is already the expression this file installs - nothing to replace here', r.tbl, r.pol;
        CONTINUE;
      END IF;
      RAISE EXCEPTION '1116 preflight: policy %.% mentions _admin_scope_guard but is not the expression 1116 installs (qual md5 %, check md5 %; expected % / %). Refusing to treat a name as proof of a match.', r.tbl, r.pol, md5(v_q), md5(v_w), r.post_qmd5, r.post_wmd5
        USING ERRCODE='raise_exception';
    END IF;

    IF md5(v_q) <> r.qmd5 OR md5(v_w) <> r.wmd5 THEN
      RAISE EXCEPTION '1116 preflight: policy %.% is not the expression 1116 was cut against (qual md5 %, check md5 %). Refusing to replace it. Found qual: %', r.tbl, r.pol, md5(v_q), md5(v_w), left(v_q,300)
        USING ERRCODE='raise_exception';
    END IF;
  END LOOP;
END
$pre1116$;

-- ---------- the guard ----------
CREATE OR REPLACE FUNCTION public._admin_scope_guard(p_region uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- NOT a region resolver, and it does not decide what a NULL region means. That is
  -- _ops_scope_region's question, answered elsewhere. This decides whether the region
  -- call runs at all: CASE evaluates only the selected branch, so a non-admin reader
  -- never reaches _ops_scope_region, and the owner never reaches it either. The owner
  -- branch is first because _admin_write_scope's own short-circuit happens after its
  -- argument has already been evaluated.
  SELECT CASE
           WHEN public._is_owner_uid(auth.uid()) THEN true
           WHEN public._is_active_admin_uid(auth.uid())
             THEN public._admin_write_scope(public._ops_scope_region(p_region))
           ELSE false
         END;
$function$;

-- The five policies call this as the querying role, so authenticated needs EXECUTE or
-- the read errors instead of returning rows. Granted here, not inherited from the
-- default ACL: see the header. anon is revoked because it holds no privilege on any of
-- the five tables, so the policy never runs for it; if that changes, this line has to
-- change with it.
REVOKE ALL ON FUNCTION public._admin_scope_guard(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._admin_scope_guard(uuid) TO authenticated, service_role;

-- ---------- the five admin arms ----------
ALTER POLICY "merchant_ledger_read_own" ON public.merchant_ledger
  USING ((_admin_scope_guard(_merchant_region_id(merchant_id)) OR _owns_merchant_row(merchant_id)));

ALTER POLICY "merchant_payout_requests_read_own" ON public.merchant_payout_requests
  USING ((_admin_scope_guard(_merchant_region_id(merchant_id)) OR _owns_merchant_row(merchant_id)));

ALTER POLICY "driver_obligations_read_own" ON public.driver_obligations
  USING ((_admin_scope_guard(_merchant_region_id(merchant_id)) OR (EXISTS ( SELECT 1
   FROM drivers d
  WHERE ((d.id = driver_obligations.driver_id) AND (d.user_id = auth.uid())))) OR _owns_merchant_row(merchant_id)));

ALTER POLICY "ot_insert_participants" ON public.order_tracking
  WITH CHECK (((EXISTS ( SELECT 1
   FROM orders oa
  WHERE ((oa.id = order_tracking.order_id) AND _admin_scope_guard(_merchant_region_id(oa.merchant_id))))) OR (EXISTS ( SELECT 1
   FROM orders o
  WHERE ((o.id = order_tracking.order_id) AND (_owns_merchant_row(o.merchant_id) OR (o.driver_id IN ( SELECT d.id
           FROM drivers d
          WHERE (d.user_id = auth.uid())))))))));

ALTER POLICY "ot_view_participants" ON public.order_tracking
  USING (((EXISTS ( SELECT 1
   FROM orders oa
  WHERE ((oa.id = order_tracking.order_id) AND _admin_scope_guard(_merchant_region_id(oa.merchant_id))))) OR (EXISTS ( SELECT 1
   FROM orders o
  WHERE ((o.id = order_tracking.order_id) AND ((o.user_id = auth.uid()) OR _owns_merchant_row(o.merchant_id) OR (o.driver_id IN ( SELECT d.id
           FROM drivers d
          WHERE (d.user_id = auth.uid())))))))));
