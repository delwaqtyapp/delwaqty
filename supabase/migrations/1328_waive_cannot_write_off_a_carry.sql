-- 1328: an obligation cannot be waived off a carried shortfall.
--
-- THE DOOR. admin_waive_obligation (361:4766) sets status = 'waived' for any obligation whose status
-- is 'open' or 'disputed', with a reason and an audit line and nothing else. A carry is 'open' by
-- construction (1286:138, 1289:754), so any country admin can close one in a single call. It is the
-- same write-off as the dispute ruling and the admin queue, under a third verb, and neither 1316's
-- header nor 1325's list named it.
--
-- WHY THE GUARD BELONGS HERE AND NOT IN THE PRIMITIVE. _749_settle_obligation deliberately has no
-- carried_at check, because the cash routes have to be able to settle a carry - the merchant's own
-- confirmation and the captain's remittance QR both go through it. So the guard is per-caller, and
-- the list of callers is the control. A door missing from that list is a hole, not a documentation
-- gap; this file adds the third one.
--
-- THE ONE LEGITIMATE WAIVE OF A CARRY IS NOT THIS DOOR. 1289's reopen branch waives a carry when the
-- settlement that created it is overturned, and it does that with a direct UPDATE and its own
-- reason. That path is untouched here: this file guards the admin verb, not the reopen.
--
-- WHAT THIS FILE CHANGES. One refusal, before the UPDATE, so a refused call writes nothing about the
-- money: the obligation keeps its state and the audit row is the only thing written. The refusal
-- names the routes that can close a carry, because a door that only says no gets worked around.
--
-- THE REFUSAL IS A PROPERTY OF THE WRITE, NOT OF THE READ. A guard that reads carried_at and then
-- writes refuses the row it saw, not the row it writes: a carry set between the two is waived, which
-- is the one outcome this file exists to prevent. So the write carries the same condition itself -
-- `AND status IN ('open','disputed') AND carried_at IS NULL` - and a row that becomes carried in
-- between matches no row and nothing is written. No lock is added: the read takes none, so a lock
-- here would not have been held across it either, and one statement with its own predicate is
-- strictly stronger than a second read, which has the same race with a shorter window. The
-- not-found branch tells the two reasons apart, so a carry caught by the write is refused with the
-- same code instead of being reported as a state problem. This is the pattern to check on every
-- guard that reads then writes: the predicate belongs on the write.
--
-- THE PRE-IMAGE, RE-DERIVED. admin_waive_obligation is 361's own body and nothing patches it
-- afterwards: 621 characters, prosrc md5 754beb541eca626eb7ac3be87281d6fa. That was re-derived
-- from the chain rather than remembered - 361's prosrc hashed directly, and grepping every migration
-- for a later writer of this function returns none. It is the exception rather than the rule: three
-- of the four functions this lane pinned today were rewritten after creation.
--
-- BOTH BODIES ARE PINNED. This file refuses to run against a body that is not the pre-image, its
-- postcheck proves the body it installed is the post-image, and the rollback refuses when the
-- installed body is neither.
--
-- ONE DEFECT PER FILE. The dispute ruling is 1325, the admin queue is 1324, the captain's code is
-- 1321, the merchant's confirmation is 1322.
--
-- WHY THAT SENTENCE CHANGED. Its first version told the reader the carry "can only be closed on a
-- route that takes cash: the merchant's own confirmation of the obligation, or the captain's
-- remittance QR". Both of those require the row to be open (000's merchant_confirm_obligation_paid
-- and 749's captain_confirm_remittance_qr), so on a disputed carry the sentence named two routes
-- that refuse it. A reader who trusts a refusal that points at a dead end concludes the system is
-- broken rather than that the row is stuck. It now says what is true of a disputed row, including
-- the part that is uncomfortable: a dispute the captain raised has no resolving door today, so it
-- goes to the owner.
--
-- UNEXECUTED. Nothing in this file has been run.

DO $pre$
DECLARE v_src text; v_md5 text; v_len integer;
BEGIN
  SELECT p.prosrc, length(p.prosrc) INTO v_src, v_len FROM pg_proc p
   WHERE p.oid = 'public.admin_waive_obligation(uuid,text)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1328: public.admin_waive_obligation(uuid,text) does not exist';
  END IF;
  v_md5 := md5(v_src);
  IF v_md5 <> '754beb541eca626eb7ac3be87281d6fa' THEN
    RAISE EXCEPTION '1328: admin_waive_obligation is not the body this file was written against (prosrc md5 %, length %, expected 754beb541eca626eb7ac3be87281d6fa and 621). Nothing has been changed by this attempt.',
      v_md5, v_len;
  END IF;
END
$pre$;

CREATE OR REPLACE FUNCTION public.admin_waive_obligation(p_obligation_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_carried timestamptz;
  v_carried_now timestamptz;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- 1328: a carried shortfall is the part of a settlement that never arrived, created after the
  -- delivery was already confirmed. Waiving it writes off cash that nobody has accounted for, and
  -- it does so with a verb that says "this debt should not exist" when the fact is that the debt
  -- exists and the cash did not arrive. Refused before the UPDATE, so a refusal moves nothing.
  SELECT o.carried_at INTO v_carried FROM public.driver_obligations o WHERE o.id = p_obligation_id;
  IF v_carried IS NOT NULL THEN
    -- Logged before the return, and only the log: the obligation keeps its state. An admin who
    -- tries to waive a carry is visible to the owner, and the row he tried it on is untouched.
    PERFORM public.log_admin_action(
      'OBLIGATION_CARRY_NOT_WAIVED', 'driver_obligation',
      p_obligation_id::text, NULL,
      jsonb_build_object('carried_at', v_carried, 'caller', auth.uid()),
      COALESCE(NULLIF(btrim(p_reason), ''), 'waiving a carried shortfall was refused'),
      'GLOBAL');
    RETURN jsonb_build_object(
      'ok', false,
      'code', 'CARRIED_SHORTFALL_NOT_WAIVED',
      'settled', false,
      'next_step', 'This obligation carries a shortfall: it is cash that never arrived, so it can only be closed on a route that takes cash - the merchant''s own confirmation of the obligation, or the captain''s remittance QR. Both of those need the row to be open, so a disputed carry refuses them until the dispute is resolved, and a dispute the captain raised has no resolving door today: raise that to the owner rather than closing the row here. Waiving a carry writes off cash nobody has accounted for.');
  END IF;
  -- 1328: THE REFUSAL IS A PROPERTY OF THE WRITE, NOT OF THE READ. The guard above read the row
  -- before this statement, and a carry set between the two is exactly the case this file exists to
  -- refuse; a WHERE clause that only asked about status would waive it. So the condition is
  -- repeated on the write itself: a row that becomes carried in between matches no row here and
  -- nothing is written. No lock is taken for this, because the read above takes none, so a lock
  -- here would not have been held across it either; the conditional write is what closes the
  -- window, and it closes it without making the two statements depend on each other's timing.
  UPDATE public.driver_obligations
     SET status = 'waived', updated_at = now()
   WHERE id = p_obligation_id AND status IN ('open','disputed') AND carried_at IS NULL;
  IF NOT FOUND THEN
    -- Two reasons the write can match nothing, and they are not the same answer. A row that is no
    -- longer open or disputed is INVALID_STATE. A row that became carried between the read and this
    -- write is the refusal this file is about, with the same code, so a caller never sees a carry
    -- reported as a state problem. This is the second line of defence, not the first.
    SELECT o.carried_at INTO v_carried_now FROM public.driver_obligations o WHERE o.id = p_obligation_id;
    IF v_carried_now IS NOT NULL THEN
      PERFORM public.log_admin_action(
        'OBLIGATION_CARRY_NOT_WAIVED', 'driver_obligation',
        p_obligation_id::text, NULL,
        jsonb_build_object('carried_at', v_carried_now, 'caller', auth.uid(),
                           'caught_by', 'the conditional write'),
        COALESCE(NULLIF(btrim(p_reason), ''), 'waiving a carried shortfall was refused'),
        'GLOBAL');
      RETURN jsonb_build_object(
        'ok', false,
        'code', 'CARRIED_SHORTFALL_NOT_WAIVED',
        'settled', false,
        'next_step', 'This obligation carries a shortfall: it is cash that never arrived, so it can only be closed on a route that takes cash - the merchant''s own confirmation of the obligation, or the captain''s remittance QR. The carry was not there when this call checked and was there when it wrote, and the write refused it.');
    END IF;
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  PERFORM public.log_admin_action('OBLIGATION_WAIVED', 'driver_obligation',
    p_obligation_id::text, NULL, jsonb_build_object('reason', p_reason), p_reason, 'GLOBAL');
  RETURN jsonb_build_object('ok', true);
END;
$function$;

DO $pc$
DECLARE v_def text; v_n integer; v_bare text; v_guard integer; v_write integer;
  v_set integer; v_cond integer;
  v_ref constant text := $q$  IF v_carried IS NOT NULL THEN$q$;
BEGIN
  v_def := pg_get_functiondef('public.admin_waive_obligation(uuid,text)'::regprocedure);

  -- One assertion against the raw definition, so the postcheck checker can resolve it: the guard is
  -- not in the pre-image, so finding it here can only be this file's doing.
  IF position(v_ref in v_def) = 0 THEN
    RAISE EXCEPTION '1328 postcheck: the carried-shortfall guard is not in the installed body at all';
  END IF;

  -- Everything below is on the definition with its full-line comments stripped: a count over the raw
  -- text proves presence, not position, and a comment carrying the guard line would satisfy it after
  -- the real guard was deleted.
  SELECT string_agg(l, E'\n') INTO v_bare
    FROM unnest(string_to_array(v_def, E'\n')) AS l
   WHERE btrim(l) NOT LIKE '--%';

  v_n := (length(v_bare) - length(replace(v_bare, v_ref, ''))) / length(v_ref);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1328 postcheck: the carried-shortfall guard appears % times with comments stripped, expected 1', v_n;
  END IF;

  v_guard := position(v_ref in v_bare);
  v_write := position('UPDATE public.driver_obligations' in v_bare);
  IF v_write = 0 THEN
    RAISE EXCEPTION '1328 postcheck: the body has no UPDATE at all, so the guard cannot be before one';
  END IF;
  IF v_guard = 0 OR v_guard > v_write THEN
    RAISE EXCEPTION '1328 postcheck: the guard sits at % and the first write at %, so the guard does not run before the waive', v_guard, v_write;
  END IF;

  IF position('CARRIED_SHORTFALL_NOT_WAIVED' in v_bare) = 0 THEN
    RAISE EXCEPTION '1328 postcheck: the refusal does not name itself';
  END IF;
  IF position('OBLIGATION_CARRY_NOT_WAIVED' in v_bare) = 0 THEN
    RAISE EXCEPTION '1328 postcheck: the refusal leaves no audit trace';
  END IF;
  IF position('OBLIGATION_WAIVED' in v_bare) = 0 THEN
    RAISE EXCEPTION '1328 postcheck: the ordinary waive no longer records its audit line';
  END IF;
  IF position('_is_country_admin_uid' in v_bare) = 0 THEN
    RAISE EXCEPTION '1328 postcheck: the country-admin authority check is gone from the body this file wrote';
  END IF;

  -- THE WRITE ITSELF IS CONDITIONAL. A guard that only reads is a refusal about the moment it read,
  -- and a carry set between that read and the write would be waived. The condition has to be on the
  -- statement that writes, so this asserts it inside the waive's own UPDATE and after its SET.
  v_set := position($q$SET status = 'waived', updated_at = now()$q$ in v_bare);
  v_cond := position($q$AND status IN ('open','disputed') AND carried_at IS NULL$q$ in v_bare);
  IF v_set = 0 THEN
    RAISE EXCEPTION '1328 postcheck: the waive UPDATE is gone from the body this file wrote';
  END IF;
  IF v_cond = 0 OR v_cond < v_set THEN
    RAISE EXCEPTION '1328 postcheck: the write does not carry the carried_at IS NULL condition (condition at %, the waive at %), so a carry that arrives between the guard and the write is waived', v_cond, v_set;
  END IF;
  IF position('v_carried_now' in v_bare) = 0 THEN
    RAISE EXCEPTION '1328 postcheck: the post-write carry branch is gone, so a carry caught by the conditional write would be reported as INVALID_STATE';
  END IF;
  v_n := (length(v_bare) - length(replace(v_bare, 'CARRIED_SHORTFALL_NOT_WAIVED', ''))) / length('CARRIED_SHORTFALL_NOT_WAIVED');
  IF v_n <> 2 THEN
    RAISE EXCEPTION '1328 postcheck: the refusal code appears % times, expected 2 - once from the guard and once from the conditional write', v_n;
  END IF;

  -- The post-image, not just "a refusal is in there somewhere".
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.admin_waive_obligation(uuid,text)'::regprocedure))
     <> '258028b2b1ae52056237580afc28fb7a' THEN
    RAISE EXCEPTION '1328 postcheck: the installed body is not the post-image this file wrote (prosrc md5 %, expected 258028b2b1ae52056237580afc28fb7a)', md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.admin_waive_obligation(uuid,text)'::regprocedure));
  END IF;
END
$pc$;
