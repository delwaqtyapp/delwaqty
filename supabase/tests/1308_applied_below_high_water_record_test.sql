-- 1308_applied_below_high_water_record_test.sql
-- What this file tests: that the gap-fill record is a record. The table exists with the seven
-- columns the applier writes and the surrogate it reads them by, `id` is the primary key and
-- `version` is deliberately not unique, so a file gap-filled twice has two records,
-- `reason` cannot be empty or whitespace, the two defaults fill themselves, and no client role
-- can write to it.
--
-- THIS IS A RUN AGAINST THE REAL FILE: 1308 is applied to the database this test runs on, and
-- every case below reads or writes that table. It was run on a scratch database whose
-- supabase_migrations schema held a registry table with one row at 1310, so the table this file
-- creates is the one a gap-fill at 1300 would write into.
--
-- The cases, and what each is for:
--   1-2. the table is there, in supabase_migrations, and so is each column.
--   3-5. the three types that decide what the applier can write: text, bigint, timestamptz.
--   6.    the surrogate id is the primary key, and version carries no unique constraint.
--   7.    reason is NOT NULL.
--   8.    a row with a real reason inserts, and the two defaults fill themselves.
--   9.    an empty reason is refused: a gap filled with no sentence is the thing this prevents.
--  10.    a whitespace-only reason is refused too, because a space is not a sentence.
--  11.    a second row for the same version appends, and both are there: history, not a
--         contradiction. This is the case that would have caught a primary key on version.
--  12.    neither anon nor authenticated can write the record.
--
-- Runs in one transaction and rolls back, so the rehearsal database is left as it was found.

BEGIN;

SELECT plan(21);

SELECT has_table('supabase_migrations', 'applied_below_high_water',
  'the gap-fill record table exists');

SELECT has_column('supabase_migrations', 'applied_below_high_water', c,
  'the column ' || c || ' exists')
  FROM unnest(ARRAY['id','version','name','high_water','applied_at','applied_by','reason']) c;

SELECT col_type_is('supabase_migrations', 'applied_below_high_water', 'version', 'text',
  'version is text, the same type as the registry''s version column');
SELECT col_type_is('supabase_migrations', 'applied_below_high_water', 'high_water', 'bigint',
  'high_water is a bigint, because the mark is computed as one');
SELECT col_type_is('supabase_migrations', 'applied_below_high_water', 'applied_at',
  'timestamp with time zone', 'applied_at carries a time zone');

SELECT col_is_pk('supabase_migrations', 'applied_below_high_water', 'id',
  'the surrogate id is the primary key: the record is append-only');

SELECT has_index('supabase_migrations', 'applied_below_high_water',
  'applied_below_high_water_version_idx',
  'the (version, applied_at) index exists, so one file''s history reads in order');

SELECT col_not_null('supabase_migrations', 'applied_below_high_water', 'reason',
  'reason is NOT NULL');

SELECT lives_ok($$
  INSERT INTO supabase_migrations.applied_below_high_water
    (version, name, high_water, reason)
  VALUES ('1300', '1300_probe', 1310, 'cut early, merged late, on the allocator word')
$$, 'a row with a real reason inserts, and applied_at and applied_by fill themselves');

-- bool_and, not a bare subquery: this version can have more than one record once the append
-- case below runs, and a scalar subquery over two rows is an error, not a pass.
SELECT is(
  (SELECT bool_and(applied_by IS NOT NULL AND applied_at IS NOT NULL)
     FROM supabase_migrations.applied_below_high_water WHERE version = '1300'),
  true, 'the two defaults filled themselves');

SELECT throws_ok($$
  INSERT INTO supabase_migrations.applied_below_high_water
    (version, name, high_water, reason)
  VALUES ('1301', '1301_probe', 1310, '')
$$, '23514', NULL, 'an empty reason is refused');

SELECT throws_ok($$
  INSERT INTO supabase_migrations.applied_below_high_water
    (version, name, high_water, reason)
  VALUES ('1302', '1302_probe', 1310, '   ')
$$, '23514', NULL, 'a whitespace-only reason is refused');

SELECT lives_ok($$
  INSERT INTO supabase_migrations.applied_below_high_water
    (version, name, high_water, reason)
  VALUES ('1300', '1300_probe', 1310, 'applied again after a rollback, on the allocator word')
$$, 'a second record for the same version appends rather than being refused');

-- Scoped to the two reasons this transaction wrote, not to the version: a database that has
-- already recorded a real gap-fill at 1300 is not a failing database.
SELECT is(
  (SELECT count(*)::int FROM supabase_migrations.applied_below_high_water
    WHERE version = '1300'
      AND reason IN ('cut early, merged late, on the allocator word',
                     'applied again after a rollback, on the allocator word')),
  2, 'both records for one version are there, which is the whole point of the surrogate key');

SELECT ok(
  coalesce((
    SELECT bool_and(NOT has_table_privilege(
             r, 'supabase_migrations.applied_below_high_water',
             'INSERT, UPDATE, DELETE, TRUNCATE'))
      FROM unnest(ARRAY['anon','authenticated']) r
     WHERE EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r)), true),
  'neither anon nor authenticated holds write privilege on the record');

SELECT * FROM finish();

ROLLBACK;
