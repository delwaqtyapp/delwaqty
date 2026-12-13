-- 1098: a driver is an account, so drivers.user_id is NOT NULL in the tree
--
-- WHAT THIS FIXES
--   Production carries drivers.user_id NOT NULL. The tree does not: 000_baseline:90 declares the
--   column nullable, and no migration in supabase/migrations ever sets it NOT NULL. So every
--   database built from this tree - which is every database CI builds - has a column that accepts a
--   driver with no account, while production would reject one. A schema that is stricter in the
--   database than in the tree is the worst of the two, because the tests pass on a shape that cannot
--   exist where the code runs.
--
-- WHY IT COMES AFTER 1097, AND NOT BEFORE
--   1097 refuses an approval for a withdrawal whose driver resolves to no user, and the tree could
--   only reproduce that state because the column was nullable. The guard protects a database the
--   constraint has not reached yet - a database mid-chain, a restore from before this file, or a
--   fixture that builds the state deliberately - so the order is guard first, constraint second.
--   Reversed, the guard would be unreachable in every database this tree builds and nobody would
--   ever see it fire.
--
-- WHAT IT DOES NOT DO
--   It does not create the foreign key. drivers_user_id_fkey has existed since 000_baseline:545 and
--   has never been dropped; this file asserts it is present rather than adding a second one, because
--   a migration that re-adds a constraint it did not find is how a tree ends up with two definitions
--   of the same rule.
--
--   It does not delete or repair a driver that has no user. If any row would violate the constraint,
--   this file refuses and names the rows. Choosing whether such a driver is real is a decision about
--   somebody's account, and a migration is the wrong place to make it.

-- ─── 1. preflight: refuse rather than guess, and name what would block it ───────────────
DO $preflight$
DECLARE
  v_total integer;
  v_list text;
BEGIN
  SELECT count(*) INTO v_total FROM public.drivers WHERE user_id IS NULL;
  IF v_total > 0 THEN
    SELECT string_agg(format('%s (name %s, phone %s, created %s)', id, COALESCE(full_name, '<null>'),
                             COALESCE(phone, '<null>'), created_at), '; ' ORDER BY created_at)
      INTO v_list
      FROM (SELECT id, full_name, phone, created_at
              FROM public.drivers WHERE user_id IS NULL
             ORDER BY created_at, id
             LIMIT 20) s;
    RAISE EXCEPTION '1098: % driver row(s) have no user_id, so the constraint cannot be added. The first %: %. Each of these is a driver with no account. Give each one its user, or remove the row if it is not a real driver, then run this file again. This file will not choose for you: deleting a driver is a decision about somebody''s account, and so is attaching one to a user.',
      v_total, LEAST(v_total, 20), v_list;
  END IF;
END
$preflight$;

-- ─── 2. the constraint, idempotent ─────────────────────────────────────────────────────
DO $constraint$
DECLARE
  v_notnull boolean;
BEGIN
  SELECT attnotnull INTO v_notnull
    FROM pg_attribute
   WHERE attrelid = 'public.drivers'::regclass AND attname = 'user_id';
  IF v_notnull IS NOT TRUE THEN
    ALTER TABLE public.drivers ALTER COLUMN user_id SET NOT NULL;
  END IF;
END
$constraint$;

-- ─── 3. postcheck ──────────────────────────────────────────────────────────────────────
DO $postcheck$
DECLARE
  v_notnull boolean;
  v_fk record;
BEGIN
  SELECT attnotnull INTO v_notnull
    FROM pg_attribute
   WHERE attrelid = 'public.drivers'::regclass AND attname = 'user_id';
  IF v_notnull IS NOT TRUE THEN
    RAISE EXCEPTION '1098: drivers.user_id is still nullable after this file ran';
  END IF;

  SELECT conname, pg_get_constraintdef(oid) AS def INTO v_fk
    FROM pg_constraint
   WHERE conrelid = 'public.drivers'::regclass
     AND contype = 'f'
     AND conkey = ARRAY[(SELECT attnum FROM pg_attribute
                          WHERE attrelid = 'public.drivers'::regclass AND attname = 'user_id')]::smallint[];
  IF v_fk.conname IS NULL THEN
    RAISE EXCEPTION '1098: drivers.user_id has no foreign key to users, so a non-null value can name an account that does not exist. Production has drivers_user_id_fkey; this tree does not';
  END IF;
  IF v_fk.def NOT LIKE '%REFERENCES users(id)%' THEN
    RAISE EXCEPTION '1098: the foreign key on drivers.user_id is %, which is not the constraint production carries', v_fk.def;
  END IF;

  -- Recorded, not asserted: the FK carries no ON DELETE clause, so the default NO ACTION applies and
  -- deleting a user with a driver row is refused. That is the behaviour this file found, and a later
  -- migration that changes it should be the one to say so.
  RAISE NOTICE '1098: drivers.user_id is NOT NULL and carries % (%); ON DELETE is the default NO ACTION', v_fk.conname, v_fk.def;
END
$postcheck$;
