-- 1416: the view's comment states the scope and where it came from, and no
-- longer claims a founder decision that no message carries.
--
-- Read from the database, not from the file: 1407's file still says the old
-- sentence (R17), so a check that read the file would be checking the wrong
-- place.
begin;
select plan(3);

select ok(
  coalesce(obj_description('public.pharmacies_public'::regclass, 'pg_class'), '')
    not ilike '%founder decision%',
  '1: the view comment does not claim a founder decision');

select ok(
  coalesce(obj_description('public.pharmacies_public'::regclass, 'pg_class'), '')
    ilike '%scope decision of 2026-12-19%',
  '2: the comment names the scope decision and its date');

select ok(
  coalesce(obj_description('public.pharmacies_public'::regclass, 'pg_class'), '')
    ilike '%1355%',
  '3: the comment cites the decision it narrows');

select * from finish();
rollback;
