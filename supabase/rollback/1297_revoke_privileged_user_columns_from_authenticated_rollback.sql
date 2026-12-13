-- 1297 rollback: give `authenticated` back the UPDATE grants 1297 took away.
--
-- This restores the exact pre-1297 state: 1297 changes no trigger, no policy and no row, so putting
-- the column grants back is the whole of the undo. The escalation this closure guards against was
-- already refused by users_guard_account_fields before 1297 and is refused by it after the rollback;
-- what the rollback gives up is the second layer, not the first.
--
-- Run as the applier (postgres). Guarded the same way as the forward file: it skips when the role
-- does not exist here, and refuses when a named column is gone.

DO $1297_rollback$
DECLARE
  v_cols text[] := ARRAY[
    'role', 'role_key', 'user_type', 'account_status', 'status', 'verification_status',
    'verified_badge', 'verified_badge_at', 'verified_badge_by', 'id', 'created_at',
    'refusal_count'
  ];
  v_missing text[];
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    RAISE NOTICE '1297 rollback: role authenticated does not exist here; nothing to re-grant';
    RETURN;
  END IF;

  SELECT array_agg(c) INTO v_missing
    FROM unnest(v_cols) c
   WHERE NOT EXISTS (
           SELECT 1 FROM pg_attribute a
            WHERE a.attrelid = 'public.users'::regclass
              AND a.attname = c
              AND a.attnum > 0
              AND NOT a.attisdropped);
  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION '1297 rollback: public.users has no column(s) %', v_missing;
  END IF;

  EXECUTE format('GRANT UPDATE (%s) ON public.users TO authenticated', array_to_string(v_cols, ', '));
  RAISE NOTICE '1297 rollback: re-granted UPDATE on % column(s) of public.users to authenticated', array_length(v_cols, 1);
END $1297_rollback$;
