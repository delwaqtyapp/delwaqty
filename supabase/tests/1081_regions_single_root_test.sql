-- Run after 1081. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- 1081: at most one root region, and the four owner bypasses say what they mean.
-- Proves:
--   1. the constraint exists, is UNIQUE, and is DEFERRABLE INITIALLY IMMEDIATE;
--   2. root_marker is a stored generated column, so nothing can set it by hand;
--   3. the database has exactly one root, which is the state the file is written for;
--   4. a second root is refused, and the refusal names the constraint - a refusal that
--      does not say which rule stopped it is a refusal someone will work around;
--   5. a child region under the root is unaffected: the constraint is about roots only;
--   6. inside a transaction the constraint can be deferred, which is what lets 1007's
--      test build the two-root state it proves its refusal with;
--   7. the deferral cannot be used to keep a second root: forcing the check early
--      refuses the same way, and the check runs at commit whatever happens here;
--   8. all four payout doors carry the owner-is-the-root comment;
--   9. each comment carries this file's number, so the reason is findable from the
--      function rather than from a message.
--
-- The second root built in 6 and 7 lives only inside this transaction, and the
-- rollback at the bottom is the guarantee.

BEGIN;

SELECT plan(9);

-- 1
SELECT ok(EXISTS (SELECT 1 FROM pg_constraint c
                   WHERE c.conname = 'regions_single_root'
                     AND c.conrelid = 'public.regions'::regclass
                     AND c.contype = 'u'
                     AND c.condeferrable
                     AND NOT c.condeferred),
  'regions_single_root exists, is UNIQUE, and is DEFERRABLE INITIALLY IMMEDIATE');

-- 2
SELECT ok(EXISTS (SELECT 1 FROM pg_attribute a
                   WHERE a.attrelid = 'public.regions'::regclass
                     AND a.attname = 'root_marker'
                     AND a.attgenerated = 's'),
  'root_marker is a stored generated column, so no writer can set it and disagree with the tree');

-- 3
SELECT is((SELECT count(*) FROM public.regions WHERE parent_region_id IS NULL), 1::bigint,
  'exactly one root region exists, which is the state this file is written for');

-- 4
SELECT throws_ok($$
  INSERT INTO public.regions (code, parent_region_id, country_code, type, name_ar, name_en)
  VALUES ('1081-ROOT-2', NULL, 'EG', 'country', 'جذر ثان', 'Second root')
$$, '23505', 'duplicate key value violates unique constraint "regions_single_root"',
  'a second root is refused, and the refusal names regions_single_root');

-- 5
SELECT lives_ok($$
  INSERT INTO public.regions (code, parent_region_id, country_code, type, name_ar, name_en)
  SELECT '1081-CHILD', r.id, 'EG', 'city', 'مدينة', 'Child of the root'
    FROM public.regions r WHERE r.parent_region_id IS NULL
$$, 'a child region under the root is unaffected: the constraint is about roots, not about the tree');

-- 6: the deferral 1007's D case needs
DO $d1081$
BEGIN
  SET CONSTRAINTS regions_single_root DEFERRED;
  INSERT INTO public.regions (code, parent_region_id, country_code, type, name_ar, name_en)
  VALUES ('1081-ROOT-3', NULL, 'EG', 'country', 'جذر ثالث', 'Deferred second root');
END
$d1081$;

SELECT is((SELECT count(*) FROM public.regions WHERE parent_region_id IS NULL), 2::bigint,
  'deferred, a second root can exist inside a transaction, which is how 1007''s test proves its refusal');

-- 7: and the deferral is not a way to keep one
SELECT throws_ok('SET CONSTRAINTS regions_single_root IMMEDIATE', '23505', NULL,
  'forcing the check early refuses the second root, so a deferred constraint cannot be used to keep one');

-- 8 and 9
SELECT is((SELECT count(*) FROM unnest(ARRAY['public.admin_list_payout_requests(text,integer)',
                                             'public.admin_review_payout(uuid,boolean,text)',
                                             'public.admin_mark_payout_paid(uuid,text,text)',
                                             'public.admin_reverse_payout(uuid,text)']::regprocedure[]) AS f
            WHERE position('the owner is the root' in COALESCE(obj_description(f, 'pg_proc'), '')) > 0), 4::bigint,
  'all four payout doors carry the comment saying the owner is the root');

SELECT is((SELECT count(*) FROM unnest(ARRAY['public.admin_list_payout_requests(text,integer)',
                                             'public.admin_review_payout(uuid,boolean,text)',
                                             'public.admin_mark_payout_paid(uuid,text,text)',
                                             'public.admin_reverse_payout(uuid,text)']::regprocedure[]) AS f
            WHERE position('1081:' in COALESCE(obj_description(f, 'pg_proc'), '')) > 0), 4::bigint,
  'each comment carries this file''s number, so the reason is findable from the function');

SELECT * FROM finish();
ROLLBACK;
