-- 1206_public_references_grants_revoked_rollback.sql
--
-- Restores exactly the grants 1206 recorded that it found, and nothing else.
--
-- A rollback restores what the migration recorded, not what someone assumes was there. 1206
-- writes one object_snapshot row per (relation, grantee) pair before it revokes anything, at
-- table level and at column level. This file re-grants those rows and refuses if the number it
-- restored does not match the number it recorded - a partial restore is the state where half
-- the database trusts one record and half trusts another.
--
-- It does NOT re-grant REFERENCES anywhere 1206 recorded no row. If the grant was never there,
-- putting it back would be this file performing a change the migration never made.
DO $restore$
DECLARE
  n_recorded int;
  n_restored int := 0;
  r record;
BEGIN
  SELECT count(*) INTO n_recorded
    FROM supabase_migrations.object_snapshot
   WHERE version = '1206' AND present
     AND object_kind IN ('grant', 'column_grant');

  FOR r IN SELECT object_kind, relname, object_name
             FROM supabase_migrations.object_snapshot
            WHERE version = '1206' AND present AND object_kind = 'grant'
  LOOP
    EXECUTE format('GRANT REFERENCES ON %s TO %I',
                   r.relname, replace(r.object_name, 'references_', ''));
    n_restored := n_restored + 1;
  END LOOP;

  FOR r IN SELECT object_kind, relname, object_name
             FROM supabase_migrations.object_snapshot
            WHERE version = '1206' AND present AND object_kind = 'column_grant'
  LOOP
    EXECUTE format('GRANT REFERENCES (%I) ON %s TO %I',
                   split_part(r.object_name, '_references_', 1),
                   r.relname,
                   split_part(r.object_name, '_references_', 2));
    n_restored := n_restored + 1;
  END LOOP;

  IF n_restored <> n_recorded THEN
    RAISE EXCEPTION '1206 rollback: recorded % grant(s) and restored % - refusing a partial restore',
      n_recorded, n_restored;
  END IF;
END
$restore$;
