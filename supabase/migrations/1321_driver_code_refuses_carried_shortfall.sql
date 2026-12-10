-- 1321: the admin code cannot settle a carried shortfall.
--
-- THE DOOR, AND WHY IT IS SHUT BY ACCIDENT TODAY. driver_confirm_settlement settles any open
-- obligation whose settlement_code matches the code the captain typed (000_baseline.sql:8334, with
-- 570's lockout and 1289's settled_amount grafted on). It has no idea what the row is. The only
-- reason a carry cannot be closed through it today is that admin_create_settlement_code refuses to
-- mint a code for one: it requires owed_to = 'platform' (361:5480) while a carry is owed_to
-- 'merchant' (1286:138, 1289:754). So this door is shut by a check about something else, and it
-- opens the day someone legitimately mints a code for a merchant-owed row, or changes that guard,
-- or renumbers the migration that holds it. A door that is shut by a number or by a neighbouring
-- guard rather than by its own check is the same shape as 971_user_region_write_path.sql, which is
-- on master and can never apply because 971 is far below production's 1290: the file looks like a
-- guard and is not one.
--
-- WHAT THIS FILE CHANGES. One refusal, placed after the state check and before the lockout, the
-- attempt counter and the code comparison, so that a refusal writes nothing: no attempt is
-- counted, no lock is armed and no code is consumed. The refusal names itself, and it is the same
-- name 1286 uses for the delivery-code door, because it is the same sentence: this code is not a
-- cash route.
--
-- WHY carried_at AND NOT THE ABSENCE OF A CODE. A row with no code is refused today by a check
-- that is about codes. That is a property of the caller's data, not of the debt. carried_at is the
-- debt's own mark, written when the shortfall was carried, and it is what says this row holds cash
-- that did not arrive.
--
-- THE PRE-IMAGE. The installed body is 000_baseline.sql's function with 570's lockout block and
-- 1289's settled_amount/actual_amount/shortfall block grafted on, 1621 characters, prosrc md5
-- 31f892fd148935a873f21d41a2e9c7e6.
-- The pin was re-derived from the chain, not remembered: 000's body, then 570's anchor applied
-- exactly once, then 1289's anchor applied exactly once, hashed. Both files assert their anchor
-- occurs exactly once, so the composition is the live body and not an approximation of it. 570
-- patches through pg_get_functiondef and 1289 patches the same way, so neither file's text is the
-- installed body: the pin is taken from the composed body, and the composition is proved here
-- rather than assumed.
--
-- ONE DEFECT PER FILE. This is the code door. The merchant's own confirmation is 1322, the admin
-- queue's settlement is 1324 and the dispute resolution is 1325.
--
-- RUN ONCE, AND IT FAILED. The gap chain applied this file at 464/464 on head a94271497 and the
-- postcheck raised: 'the carried-shortfall refusal is not in the installed body at all'. The cause
-- was in the postcheck, not the migration: the guard constant was written as the IF and the RETURN
-- with nothing between them, while the body this file writes puts the guard's comment and its audit
-- call between them, so the constant appeared nowhere in the body it was asserted against. The raw
-- assertion now names the RETURN line, which is contiguous in both, and the comment-stripped count
-- names the guard as the body actually writes it. Neither has been executed since that change.

-- ── the drift guard ─────────────────────────────────────────────────────────
DO $pre$
DECLARE v_src text; v_md5 text; v_len integer;
BEGIN
  SELECT p.prosrc, length(p.prosrc) INTO v_src, v_len FROM pg_proc p
   WHERE p.oid = 'public.driver_confirm_settlement(uuid,text)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1321: public.driver_confirm_settlement(uuid,text) does not exist';
  END IF;
  v_md5 := md5(v_src);
  IF v_md5 <> '31f892fd148935a873f21d41a2e9c7e6' THEN
    RAISE EXCEPTION '1321: driver_confirm_settlement is not the body this file was written against (prosrc md5 %, length %, expected 31f892fd148935a873f21d41a2e9c7e6 and 1621). Nothing has been changed by this attempt.',
      v_md5, v_len;
  END IF;
END
$pre$;

CREATE OR REPLACE FUNCTION public.driver_confirm_settlement(p_obligation_id uuid, p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_ob public.driver_obligations%ROWTYPE;
BEGIN
  SELECT * INTO v_ob FROM public.driver_obligations WHERE id = p_obligation_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.drivers d WHERE d.id = v_ob.driver_id AND d.user_id = auth.uid()
  ) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF v_ob.status <> 'open' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  -- 1321: a carried shortfall is a debt created AFTER the delivery was already confirmed, and it
  -- holds cash that never arrived. The admin code means "the goods arrived"; it says nothing about
  -- cash, so it has nothing to say about a carry. Refused here, before the lockout clock, before
  -- the attempt counter and before the code comparison, so a refusal moves nothing at all: no
  -- attempt, no lock, no consumed code.
  IF v_ob.carried_at IS NOT NULL THEN
    -- Logged before the return, and only the log: no attempt, no lock, no consumed code. A captain
    -- or an admin who tries this is visible, and the row he tried it on is untouched.
    PERFORM public.log_admin_action(
      'OBLIGATION_CARRY_NOT_PAYABLE_BY_CODE', 'driver_obligation',
      v_ob.id::text, NULL,
      jsonb_build_object('amount', v_ob.amount, 'carried_at', v_ob.carried_at,
                         'caller', auth.uid()),
      'the admin settlement code was presented on a carried shortfall and refused',
      'GLOBAL');
    RETURN jsonb_build_object('ok', false, 'code', 'CARRIED_SHORTFALL_NOT_PAYABLE_BY_CODE', 'settled', false);
  END IF;
  IF v_ob.settlement_locked_until IS NOT NULL AND v_ob.settlement_locked_until > now() THEN -- 570
    RETURN jsonb_build_object('ok', false, 'code', 'LOCKED', 'locked_until', v_ob.settlement_locked_until);
  END IF;
  IF v_ob.settlement_code IS NULL OR v_ob.settlement_code IS DISTINCT FROM btrim(COALESCE(p_code, '')) THEN
    UPDATE public.driver_obligations
       SET settlement_attempts = settlement_attempts + 1,
           settlement_locked_until = CASE WHEN settlement_attempts + 1 >= 5
                                          THEN now() + interval '10 minutes' ELSE NULL END,
           updated_at = now()
     WHERE id = p_obligation_id;
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_CODE');
  END IF;
  UPDATE public.driver_obligations
     SET status = 'settled', settled_at = now(), settled_via = 'admin_code',
         settled_amount = v_ob.amount, actual_amount = v_ob.amount, shortfall = 0,
         settlement_code = NULL, updated_at = now()
   WHERE id = p_obligation_id;
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- ── the postcheck ───────────────────────────────────────────────────────────
-- It asserts on statements, not on substrings that a comment could carry: the refusal must appear
-- exactly once, the lockout and the settled_amount stamp must still be there, and the body must not
-- have grown a second copy of the state check.
DO $pc$
DECLARE v_def text; v_n integer; v_bare text; v_guard integer; v_write integer;
  v_return constant text := $q$    RETURN jsonb_build_object('ok', false, 'code', 'CARRIED_SHORTFALL_NOT_PAYABLE_BY_CODE', 'settled', false);$q$;
  v_ref constant text := $q$  IF v_ob.carried_at IS NOT NULL THEN
    PERFORM public.log_admin_action(
      'OBLIGATION_CARRY_NOT_PAYABLE_BY_CODE', 'driver_obligation',
      v_ob.id::text, NULL,
      jsonb_build_object('amount', v_ob.amount, 'carried_at', v_ob.carried_at,
                         'caller', auth.uid()),
      'the admin settlement code was presented on a carried shortfall and refused',
      'GLOBAL');
    RETURN jsonb_build_object('ok', false, 'code', 'CARRIED_SHORTFALL_NOT_PAYABLE_BY_CODE', 'settled', false);
  END IF;$q$;
  v_state constant text := $q$  IF v_ob.status <> 'open' THEN$q$;
BEGIN
  v_def := pg_get_functiondef('public.driver_confirm_settlement(uuid,text)'::regprocedure);

  -- One assertion against the raw definition, so the postcheck checker can resolve it: the guard is
  -- not in the pre-image, so finding it here can only be this file's doing. It asserts the RETURN
  -- line, not the whole guard, because the guard's own comment and its audit call sit between the IF
  -- and the RETURN: the guard as a block is not contiguous in the raw text, and the first version of
  -- this postcheck asserted the block against the raw text and could therefore never pass. The chain
  -- found it at 464/464 on the gap database, at head a94271497.
  IF position(v_return in v_def) = 0 THEN
    RAISE EXCEPTION '1321 postcheck: the carried-shortfall refusal is not in the installed body at all';
  END IF;

  -- Everything below is on the definition with its full-line comments stripped: a count over the raw
  -- text proves presence, not position, and a comment carrying the guard line would satisfy it after
  -- the real guard was deleted.
  SELECT string_agg(l, E'\n') INTO v_bare
    FROM unnest(string_to_array(v_def, E'\n')) AS l
   WHERE btrim(l) NOT LIKE '--%';

  v_n := (length(v_bare) - length(replace(v_bare, v_ref, ''))) / length(v_ref);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1321 postcheck: the carried-shortfall refusal appears % times with comments stripped, expected 1', v_n;
  END IF;

  v_guard := position(v_ref in v_bare);
  v_write := position('UPDATE public.driver_obligations' in v_bare);
  IF v_write = 0 THEN
    RAISE EXCEPTION '1321 postcheck: the body has no UPDATE at all, so the guard cannot be before one';
  END IF;
  IF v_guard = 0 OR v_guard > v_write THEN
    RAISE EXCEPTION '1321 postcheck: the guard sits at % and the first write at %, so the guard does not run before the attempt counter or the closure', v_guard, v_write;
  END IF;

  IF position('OBLIGATION_CARRY_NOT_PAYABLE_BY_CODE' in v_bare) = 0 THEN
    RAISE EXCEPTION '1321 postcheck: the refusal leaves no audit trace';
  END IF;
  IF position('settlement_locked_until IS NOT NULL AND v_ob.settlement_locked_until > now()' in v_bare) = 0 THEN
    RAISE EXCEPTION '1321 postcheck: 570''s lockout block is gone from the body this file wrote';
  END IF;
  IF position('settled_amount = v_ob.amount, actual_amount = v_ob.amount' in v_bare) = 0 THEN
    RAISE EXCEPTION '1321 postcheck: 1289''s settled_amount stamp is gone from the body this file wrote';
  END IF;
  IF (length(v_bare) - length(replace(v_bare, v_state, ''))) / length(v_state) <> 1 THEN
    RAISE EXCEPTION '1321 postcheck: the state check is not present exactly once';
  END IF;

  -- The post-image, not just "a refusal is in there somewhere".
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.driver_confirm_settlement(uuid,text)'::regprocedure))
     <> '10237b211a681081ccfb1bfa994932b2' THEN
    RAISE EXCEPTION '1321 postcheck: the installed body is not the post-image this file wrote (prosrc md5 %, expected 10237b211a681081ccfb1bfa994932b2)', md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.driver_confirm_settlement(uuid,text)'::regprocedure));
  END IF;
END
$pc$;
