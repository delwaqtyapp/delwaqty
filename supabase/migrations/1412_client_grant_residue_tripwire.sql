-- 1412: the client REFERENCES/TRIGGER residue is pinned where the drift would happen.
--
-- WHAT THIS IS. A tripwire, not a fix. It delivers no revoke and no grant: 1287 and then 1392
-- already carried the sweep to production, and a fourth copy would be a file that looks like work
-- and changes nothing. What was missing is not the revoke - it is a measurement of what the revoke
-- left behind, taken on the database that matters, at the moment this file applies.
--
-- WHY THAT IS NEEDED. 906 measured 119 public relations carrying a client REFERENCES or TRIGGER
-- grant, and that number has been repeated as a fact about production ever since. It is not one:
-- it was measured on a database built from this repository's migrations. Production, measured
-- read-only on 2026-12-22 at 09:53 EET, holds three:
--   public.spatial_ref_sys      table, owner supabase_admin
--   public.geography_columns    view,  owner supabase_admin
--   public.geometry_columns     view,  owner supabase_admin
-- None of the three is reachable, measured rather than argued: anon and authenticated both hold
-- CREATE = false in public, so neither can create a table for REFERENCES to apply to; TRIGGER
-- needs ownership of the table, which neither holds; and on the two views both privileges do
-- nothing at all. 1392 stopped at this residue because it was right to - the applier role cannot
-- revoke on a supabase_admin-owned object, the same wall that makes 1406's sequence work
-- unreachable from the SQL editor.
--
-- FOUR CORRECTIONS, each of them a defect in this file's first version, recorded here because the
-- next person to edit the comparison will otherwise reintroduce one:
--
--   1. A GRANT TO PUBLIC WAS INVISIBLE. aclexplode reports PUBLIC as grantee 0, and
--      pg_get_userbyid(0) returns the string 'unknown (OID=0)', not NULL - so a
--      coalesce(pg_get_userbyid(...), 'PUBLIC') never fires and a GRANT ... TO PUBLIC disappears
--      from the measurement, the print and the refusal. Every comparison here uses
--      CASE WHEN grantee = 0 THEN 'PUBLIC' ELSE pg_get_userbyid(grantee) END, the same form 1294,
--      1208 and 864 already use.
--   2. THE ALLOWLIST COULD NEVER MATCH IN AN ORDINARY APPLY SESSION. Names were built with
--      c.oid::regclass::text, which drops the schema when the relation is visible in the search
--      path; the applier connects as postgres with public in its path, so all three allowed
--      relations read as unexpected and the file raised on production's own residue. Names are now
--      built as n.nspname || '.' || c.relname, which does not depend on the session's search_path.
--   3. THE OWNER EXCLUSION EXCLUDED BY NAME WHILE ARGUING FROM REACHABILITY. It skipped
--      supabase_admin and nothing else, so any other owner the applier cannot act for -
--      supabase_auth_admin, dashboard_user, a role dropped later - would refuse every apply with no
--      repair available. The test is now what the caller can actually change:
--      pg_has_role(current_user, d.defaclrole, 'USAGE'), the form 864 uses. What the applier cannot
--      act for is printed by name and not refused.
--   4. THE ALLOWLIST COMPARED AT RELATION GRANULARITY, so a new grantee or a new privilege on one of
--      the three allowed relations was silent. The comparison is now the full tuple - relation,
--      grantee, privilege - so a fourth privilege on an allowed relation fires.
--
-- THE ALLOWLIST LIVES IN ONE PLACE: public._1412_allowed_residue(), twelve rows - the three
-- relations above, each with anon and authenticated holding REFERENCES and TRIGGER. A relation that
-- legitimately arrives carrying a client grant is added there, deliberately, in a new migration -
-- never by loosening the comparison, and never by adding a CI object to make a run go green.
--
-- WHAT THE ALLOWLIST IS NOT FOR. It states what production is allowed to have. If a database built
-- from this repository's migrations ends its sweeps at a different residue, that difference is the
-- finding - CI carrying an object production does not, or production missing one CI has - and it is
-- explained, not absorbed. Adding CI's objects here to make a run go green would leave a guard that
-- agrees with the wrong database, which is the exact failure this file exists to catch.
--
-- WHAT IT DOES NOT DO. No revoke and no grant on any existing object, and no DDL on one. It creates
-- three read-only functions, revokes the default PUBLIC EXECUTE on those three alone, and their
-- rollback drops them.
--
-- TWO THINGS A REVIEW OF THE FOURTH VERSION ADDED, recorded here for the same reason:
--
--   5. THE THREE FUNCTIONS WERE EXECUTABLE BY PUBLIC. PostgreSQL grants EXECUTE on a new function to
--      PUBLIC, and this file did not revoke it, so anon and authenticated could execute all three.
--      In effect that would have been harmless - none of them is SECURITY DEFINER, they run as the
--      caller, and every row they return is pg_class and aclexplode data a client can already read -
--      and it is revoked anyway. Two reasons, and neither is the harm: a tripwire that hands a client
--      role a new executable surface is the exact class of thing this file exists to notice, so it
--      will not do the thing it measures; and 1294 revokes on its three equivalents, so the
--      repository's own precedent is against leaving it. Three lines, spent rather than argued.
--   6. THE SELF-TEST'S FIRST MATCH ASSERTION OVERSTATED ITSELF. It compared a typed literal to the
--      allowlist and called that "the comparison is not dead", which it does not show: a literal
--      proves the allowlist holds a row, never that a measured row can match one. The test now
--      carries both - the literal probe, described as what it is, and a match on the fixture's own
--      measured tuples against an allowlist that names them, with the control that removing one of
--      them makes the other fire.
--
-- THE 1406 RECORD, WHICH HAS NO OTHER HOME. 1406 revoked EXECUTE on
-- public.request_whatsapp_otp(text,text) and public.whatsapp_otp_status(text,text,uuid) from anon
-- and authenticated, and the decision behind it was the owner's, dated 20 December 2026 on main's
-- record. It was first said that 588's sweep note mentions the revoke without saying who decided or
-- when; that was checked and it is not so - 588 contains no occurrence of 1406 at all, so there was
-- no clause to place there and nothing in 588 is left incomplete by this file. The record lives here
-- because an applied migration is never edited, not even a comment, and one named exception in this
-- repository's history (R17, 749) is a rule while two would be a habit.
--
-- WHAT IS MEASURED, and it is what stands: on production on 2026-12-22, has_function_privilege is
-- false for anon and false for authenticated on both functions, and their ACL holds only postgres
-- and service_role. The revoke is in force. No file in this repository grants either function back -
-- the only GRANT statements naming them sit in the baseline and in 118, 210, 386 and 387, all below
-- 1406. A record saying the owner reversed the revoke was checked against the database and the
-- database contradicts it, so this paragraph does not say "reversed": if it is ever reversed, the
-- reversal belongs in a new migration above this one, and this paragraph is the place to say so.

-- The three read-only functions below are what the tripwire and its pgTAP file both read, so the
-- comparison the test exercises is the comparison that runs.

CREATE OR REPLACE FUNCTION public._1412_client_grant_residue()
RETURNS TABLE (object_name text, grantee text, privilege text)
LANGUAGE sql STABLE
SET search_path TO 'public', 'pg_temp'
AS $fn$
  SELECT n.nspname || '.' || c.relname AS object_name,
         CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END AS grantee,
         a.privilege_type AS privilege
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    CROSS JOIN LATERAL aclexplode(c.relacl) a
   WHERE n.nspname = 'public'
     AND c.relkind IN ('r', 'p', 'v', 'm', 'f')
     AND a.privilege_type IN ('REFERENCES', 'TRIGGER')
     AND CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END
         IN ('anon', 'authenticated', 'PUBLIC')
   ORDER BY 1, 2, 3
$fn$;

COMMENT ON FUNCTION public._1412_client_grant_residue() IS
  '1412: every client REFERENCES/TRIGGER grant on a relation in public, as relation, grantee, privilege. Names are schema-qualified from the catalog, not from the search path.';

CREATE OR REPLACE FUNCTION public._1412_allowed_residue()
RETURNS TABLE (object_name text, grantee text, privilege text)
LANGUAGE sql IMMUTABLE
SET search_path TO 'public', 'pg_temp'
AS $fn$
  -- THE ALLOWLIST. One row per relation, grantee and privilege - twelve rows. Adding one is a
  -- deliberate edit in a new migration; it is never widened to make a run go green.
  SELECT v.object_name, v.grantee, v.privilege
    FROM (VALUES
      ('public.spatial_ref_sys',   'anon',          'REFERENCES'),
      ('public.spatial_ref_sys',   'anon',          'TRIGGER'),
      ('public.spatial_ref_sys',   'authenticated', 'REFERENCES'),
      ('public.spatial_ref_sys',   'authenticated', 'TRIGGER'),
      ('public.geography_columns', 'anon',          'REFERENCES'),
      ('public.geography_columns', 'anon',          'TRIGGER'),
      ('public.geography_columns', 'authenticated', 'REFERENCES'),
      ('public.geography_columns', 'authenticated', 'TRIGGER'),
      ('public.geometry_columns',  'anon',          'REFERENCES'),
      ('public.geometry_columns',  'anon',          'TRIGGER'),
      ('public.geometry_columns',  'authenticated', 'REFERENCES'),
      ('public.geometry_columns',  'authenticated', 'TRIGGER')
    ) AS v(object_name, grantee, privilege)
$fn$;

COMMENT ON FUNCTION public._1412_allowed_residue() IS
  '1412: the residue production is allowed to carry - three supabase_admin-owned relations, four client grants each. Compared as a full tuple, so a new privilege or a new grantee on an allowed relation fires.';

CREATE OR REPLACE FUNCTION public._1412_unexpected_residue()
RETURNS TABLE (object_name text, grantee text, privilege text)
LANGUAGE sql STABLE
SET search_path TO 'public', 'pg_temp'
AS $fn$
  SELECT r.object_name, r.grantee, r.privilege
    FROM public._1412_client_grant_residue() r
  EXCEPT
  SELECT a.object_name, a.grantee, a.privilege
    FROM public._1412_allowed_residue() a
   ORDER BY 1, 2, 3
$fn$;

COMMENT ON FUNCTION public._1412_unexpected_residue() IS
  '1412: residue rows outside the allowlist, as a set difference. This is the comparison the tripwire refuses on and the pgTAP file exercises, so a green and a never-matched comparison cannot look the same.';

-- None of the three functions is client surface. PUBLIC is revoked explicitly rather than relied on,
-- because PostgreSQL grants EXECUTE on a new function to PUBLIC and a default ACL in this very
-- database can grant it to client roles besides. This is 1294's shape, on 1294's reasoning: these
-- three are not SECURITY DEFINER and return nothing a client cannot already read, so the revoke
-- buys no secrecy - it buys the guarantee that a guard which notices new client surface is not
-- itself new client surface.
REVOKE ALL ON FUNCTION public._1412_client_grant_residue() FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public._1412_allowed_residue() FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public._1412_unexpected_residue() FROM PUBLIC, anon, authenticated, service_role;

-- The tripwire. It refuses on the tuple set difference, and it prints every row by name.
DO $tripwire_1412$
DECLARE
  v_unexpected text[];
  v_residue text;
  v_defaults_bad text[];
  v_defaults_elsewhere text;
BEGIN
  SELECT array_agg(format('%s | %s | %s', u.object_name, u.grantee, u.privilege)
                   ORDER BY u.object_name, u.grantee, u.privilege)
    INTO v_unexpected
    FROM public._1412_unexpected_residue() u;

  IF v_unexpected IS NOT NULL THEN
    RAISE EXCEPTION '1412: a client REFERENCES/TRIGGER grant in public is outside this file''s allowlist. Measured rows (object | grantee | privilege), one per line:%',
      E'\n  ' || array_to_string(v_unexpected, E'\n  ');
  END IF;

  -- A default ACL the applier can actually change, in public, handing a client role one of the two
  -- privileges on a future object. Reachability, not a name: pg_has_role is what decides whether this
  -- file could revoke it. Namespace 0 means the default applies in every schema, which is ours.
  SELECT array_agg(format('%s | %s | %s | %s', pg_get_userbyid(d.defaclrole),
                          coalesce(n.nspname, '-'),
                          CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END,
                          a.privilege_type)
                   ORDER BY 1, 2, 3, 4)
    INTO v_defaults_bad
    FROM pg_default_acl d
    LEFT JOIN pg_namespace n ON n.oid = d.defaclnamespace
    CROSS JOIN LATERAL aclexplode(d.defaclacl) a
   WHERE pg_has_role(current_user, d.defaclrole, 'USAGE')
     AND (n.nspname = 'public' OR d.defaclnamespace = 0)
     AND a.privilege_type IN ('REFERENCES', 'TRIGGER')
     AND CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END
         IN ('anon', 'authenticated', 'PUBLIC');

  IF v_defaults_bad IS NOT NULL THEN
    RAISE EXCEPTION '1412: a default ACL this session can change grants REFERENCES/TRIGGER to a client role, so every object created from now on inherits it. Measured rows (grantor | schema | grantee | privilege), one per line:%',
      E'\n  ' || array_to_string(v_defaults_bad, E'\n  ');
  END IF;

  -- Everything the applier cannot act for is printed, never refused: the platform's own schemas and
  -- supabase_admin's defaults are not this repository's to change, and a guard that refuses what
  -- nobody can fix blocks every apply forever. Production's storage default - postgres on storage
  -- (r) -> authenticated = REFERENCES, TRIGGER - is exactly such a row, and refusing it was this
  -- file's first-version defect.
  SELECT coalesce(string_agg(format('%s | %s | %s | %s', pg_get_userbyid(d.defaclrole),
                                    coalesce(n.nspname, '-'),
                                    CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END,
                                    a.privilege_type),
                             E'\n  ' ORDER BY 1, 2, 3, 4), '(none)')
    INTO v_defaults_elsewhere
    FROM pg_default_acl d
    LEFT JOIN pg_namespace n ON n.oid = d.defaclnamespace
    CROSS JOIN LATERAL aclexplode(d.defaclacl) a
   WHERE NOT pg_has_role(current_user, d.defaclrole, 'USAGE')
     AND a.privilege_type IN ('REFERENCES', 'TRIGGER')
     AND CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END
         IN ('anon', 'authenticated', 'PUBLIC');

  SELECT coalesce(string_agg(format('%s | %s | %s', r.object_name, r.grantee, r.privilege),
                             E'\n  ' ORDER BY 1, 2, 3), '(none)')
    INTO v_residue
    FROM public._1412_client_grant_residue() r;

  RAISE NOTICE '1412: client REFERENCES/TRIGGER grants in public, measured (object | grantee | privilege):%', E'\n  ' || v_residue;
  RAISE NOTICE '1412: default ACLs outside this session''s reach, printed and not refused (grantor | schema | grantee | privilege):%', E'\n  ' || v_defaults_elsewhere;
  RAISE NOTICE '1412: allowlist in force: % tuple(s) across three supabase_admin-owned relations. On production the residue is expected to equal it; anon and authenticated hold CREATE = false in public, TRIGGER needs table ownership, and the two views can carry neither privilege meaningfully.',
    (SELECT count(*) FROM public._1412_allowed_residue());
END
$tripwire_1412$;
