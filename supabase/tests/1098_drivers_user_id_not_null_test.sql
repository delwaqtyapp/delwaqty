-- Run after migration 1098. Everything is rolled back.
--
-- What this proves: drivers.user_id is NOT NULL in the tree, the foreign key production carries is
-- present rather than duplicated, and a driver with no account is refused by the column rather than
-- by a guard somewhere above it. The insert is the case that fails on the tree before this migration,
-- which is why it is here: an assertion about the catalog alone would have passed on a database that
-- accepted the row.
BEGIN;

DO $t$
DECLARE
  v_notnull boolean;
  v_def text;
  v_msg text;
  v_raised boolean;
BEGIN
  SELECT attnotnull INTO v_notnull
    FROM pg_attribute
   WHERE attrelid = 'public.drivers'::regclass AND attname = 'user_id';
  IF v_notnull IS NOT TRUE THEN
    RAISE EXCEPTION '1098 test: drivers.user_id is nullable, so the tree accepts a driver with no account';
  END IF;

  -- Asserted by definition and not by name alone: a constraint named drivers_user_id_fkey that
  -- points somewhere else would satisfy a name check and enforce nothing that matters.
  SELECT pg_get_constraintdef(oid) INTO v_def
    FROM pg_constraint
   WHERE conrelid = 'public.drivers'::regclass
     AND contype = 'f'
     AND conkey = ARRAY[(SELECT attnum FROM pg_attribute
                          WHERE attrelid = 'public.drivers'::regclass AND attname = 'user_id')]::smallint[];
  IF v_def IS NULL THEN
    RAISE EXCEPTION '1098 test: drivers.user_id has no foreign key, so a driver can name a user that does not exist';
  END IF;
  IF v_def NOT LIKE '%REFERENCES users(id)%' THEN
    RAISE EXCEPTION '1098 test: the foreign key on drivers.user_id is %, which is not the constraint production carries', v_def;
  END IF;

  -- The row that must not be insertable. id has a default, and user_id comes second in the column
  -- order, so this is the column the server names when it refuses.
  v_raised := false;
  BEGIN
    INSERT INTO public.drivers(user_id, full_name)
    VALUES (NULL, '1098 test driver with no account');
  EXCEPTION WHEN not_null_violation THEN
    v_raised := true; v_msg := SQLERRM;
  END;
  IF NOT v_raised THEN
    RAISE EXCEPTION '1098 test: a driver with no user_id was inserted, so the column is not the thing refusing it';
  END IF;
  IF v_msg NOT LIKE '%user_id%' THEN
    RAISE EXCEPTION '1098 test: the refusal does not name the column, so the reader cannot tell what to fix: %', v_msg;
  END IF;

  RAISE NOTICE '1098 test: passed';
END
$t$;

ROLLBACK;
