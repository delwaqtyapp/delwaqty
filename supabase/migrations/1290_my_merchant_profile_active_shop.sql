-- 1290: the merchant app opens into the active shop, deterministically.
--
-- NUMBERING RULE (main's ruling, 2026-12-09): a migration number is the highest of the tree top and
-- production's applied high-water, plus one, skipping every number already claimed by a pushed file
-- on an open PR. At authoring: tree top 1286, production high-water 1285, so 1287 (#1497), 1288
-- (#1498) and 1289 (#1508) are claimed, 1290 is this branch, 1291 belongs to the DB keeper.
--
-- WHAT THIS FIXES
-- public.get_my_merchant_profile() (449:321) reads the caller's merchant rows with
-- `ORDER BY created_at LIMIT 1` and no status filter. For an owner whose suspended shop is the older
-- one it returns the suspended shop - every time, not sometimes - so the merchant app opens into a
-- closed shop. 449's own suite passed because the two shops in its seed are inserted in one
-- statement and share one created_at, and the planner happened to walk the active one first. A coin
-- landing, not a rule. 1290's test (supabase/tests/1290_my_merchant_profile_active_shop_test.sql)
-- was written first, against the unfixed body, and failed on it in CI at acaaa547.
--
-- THE FIX
-- `ORDER BY (status = 'active') DESC, created_at, id LIMIT 1`: active first, then oldest, then id.
--
-- LIMITATION, written down because the ORDER BY is not a decision about what a merchant should see:
-- when an owner has more than one ACTIVE shop, the oldest is returned. The merchant cannot choose,
-- and the app has no surface to reach the other one. That is a known gap, not a rule. Whoever builds
-- shop switching replaces this ORDER BY, and the test covers the two-active case so that they can
-- see what they are replacing instead of silently changing a behaviour nobody wrote down.
--
-- The id-taking overload public.get_my_merchant_profile(uuid) (451:46) already returns the row the
-- caller asked for, and is untouched here. The legacy `id = auth.uid()` branch in the zero-argument
-- body is kept: the capability provider's or-filter reads that shape today.
--
-- No top-level BEGIN/COMMIT: migration_txn_lint requires it, and the applier wraps this file in one
-- transaction with the registry insert, so the apply stays abort-whole.

-- ─── A0: the body this file patches, and the overload it must not disturb ─────────────
DO $a0$
DECLARE v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.get_my_merchant_profile()'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1290 A0: public.get_my_merchant_profile() is not present; 449 is not applied';
  END IF;
  -- Idempotence by marker, not by md5: the md5 of the body this file installs cannot be known
  -- without a server, and a guard that needs a value the author could not compute is a guard that
  -- gets filled in with a guess later.
  IF position('(status = ''active'') DESC' in v_src) > 0 THEN
    RAISE NOTICE '1290: already applied - the body already orders active shops first';
    RETURN;
  END IF;
  IF md5(v_src) <> 'fe66200c4aaf34bbb88dc6bd1a8ccbb1' THEN
    RAISE EXCEPTION '1290 A0: public.get_my_merchant_profile() has drifted (prosrc md5 %, length %) from the 449 body this file was written against (fe66200c4aaf34bbb88dc6bd1a8ccbb1, 338). Nothing has been changed by this attempt.', md5(v_src), length(v_src);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_proc
                  WHERE oid = 'public.get_my_merchant_profile(uuid)'::regprocedure) THEN
    RAISE EXCEPTION '1290 A0: the id-taking overload get_my_merchant_profile(uuid) is missing; 451 is not applied';
  END IF;
END $a0$;

-- ─── the replacement ─────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.get_my_merchant_profile()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$

DECLARE
  v_row public.merchants%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'not authenticated';
  END IF;
  -- Active first, then oldest, then id. Deterministic, not a ruling: an owner with two active shops
  -- still gets the older one, and cannot reach the other (see the limitation in this file's header).
  SELECT * INTO v_row FROM public.merchants
   WHERE owner_user_id = auth.uid() OR id = auth.uid()
   ORDER BY (status = 'active') DESC, created_at, id
   LIMIT 1;
  IF NOT FOUND THEN
    RETURN NULL;
  END IF;
  RETURN to_jsonb(v_row);
END;

$function$;

-- ─── PC: the body carries what it claims, and the parts it must not lose ─────────────
DO $pc1290$
DECLARE v_src text; v_def text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.get_my_merchant_profile()'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1290 PC: public.get_my_merchant_profile() is missing after this file ran';
  END IF;
  IF position('(status = ''active'') DESC' in v_src) = 0
     OR position('created_at, id' in v_src) = 0 THEN
    RAISE EXCEPTION '1290 PC: the body does not carry the active-first tie-break (active, then created_at, then id)';
  END IF;
  IF position('ORDER BY created_at LIMIT 1' in v_src) > 0 THEN
    RAISE EXCEPTION '1290 PC: the 449 ordering is still in the body beside the new one, so which of them runs is decided by position';
  END IF;
  IF position('OR id = auth.uid()' in v_src) = 0 THEN
    RAISE EXCEPTION '1290 PC: the legacy id = auth.uid() branch was lost; the capability provider''s or-filter reads it today';
  END IF;
  IF position('not authenticated' in v_src) = 0 THEN
    RAISE EXCEPTION '1290 PC: the unauthenticated refusal was lost';
  END IF;
  IF position('SECURITY DEFINER' in (SELECT pg_get_functiondef('public.get_my_merchant_profile()'::regprocedure))) = 0 THEN
    RAISE EXCEPTION '1290 PC: the function is no longer SECURITY DEFINER';
  END IF;
  SELECT pg_get_functiondef('public.get_my_merchant_profile()'::regprocedure) INTO v_def;

  -- A body pin belongs in the migration that installs the body. 451:37 and 556:55 pin this
  -- function at their own point in the chain, where the body is still 449's, so writing these
  -- values there would make both false on the next clean build. The pin goes here, next to the
  -- install that produced it.
  --
  -- prosrc is a literal because it is computable from this file: change the body and this fails.
  IF md5(v_src) IS DISTINCT FROM 'a531936e982d5803908e011fab6464be'
     OR length(v_src) IS DISTINCT FROM 576 THEN
    RAISE EXCEPTION '1290 PC: the installed body is prosrc md5 % length %, not the md5 a531936e982d5803908e011fab6464be length 576 this file was written against. If the body changed on purpose, re-pin it; if not, something else rewrote the function.',
      md5(v_src), length(v_src);
  END IF;

  -- The pg_get_functiondef md5 is NOT guarded, and this is why rather than an omission: it is the
  -- server's own deparse of the definition, so there is no literal that stays true across server
  -- versions, and the only comparison available inside this file would compare the value to itself
  -- in the same statement - a check that cannot fail, which is worse than none. The NOTICE below
  -- records what this apply produced; a reader who needs the number for a guard elsewhere takes it
  -- from there.
  RAISE NOTICE '1290: public.get_my_merchant_profile() reinstalled. pg_get_functiondef md5 = %, prosrc md5 = %, prosrc length = %. The prosrc value is pinned above; the pg_get_functiondef value is not, and the comment above says why.', md5(v_def), md5(v_src), length(v_src);
END $pc1290$;
