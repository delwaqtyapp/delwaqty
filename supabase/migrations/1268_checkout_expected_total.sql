-- 1268_checkout_expected_total.sql
--
-- 1268 was assigned by the migration keeper, above the tip (the branch first carried this as
-- 1012, which sorted below 1014 to 1260 and would have read as out of order). Do not renumber
-- it by hand: a guessed number can collide with another open branch. If it has to move, the
-- keeper moves it, and the file names, the "1268:" tags in this file, the rollback and the
-- test, and the DEPENDENCIES line all move together.
-- The contract migration that drops the default is NOT written and NOT numbered: the keeper
-- issues numbers, and 1269 went to another file. When it is written it must be the higher of
-- the two, because this file only adds the parameter and that one stops letting callers leave
-- it out.
--
-- WHAT WAS WRONG
--   The checkout screen shows a total and the customer presses a button that says that number.
--   The order that gets created is priced by the server from scratch, and nothing compared the
--   two. When the price of an item moved, a coupon expired, a delivery fee changed or the
--   platform credit came out different, the customer was charged a number they never saw. The
--   app sends only product ids and quantities (supabase_order_data_source.dart), so the client's
--   total never reaches the database at all.
--
-- WHAT THIS FILE DOES
--   Adds p_expected_total to create_order and refuses the order when the server's final total
--   disagrees with it, before anything is charged. The raise rolls the whole function back, so a
--   mismatched checkout leaves no order row, no stock movement, no coupon redemption and no
--   wallet debit.
--
--   The check sits as early as the body allows - right after the platform credit has been spent
--   and v_total is final, which is the same point 623 debited the wallet from - so the refusal
--   comes before the order insert. If that anchor is not in the body, the file falls back to the
--   line before the wallet debit and aborts if neither is there; both are ahead of the charge,
--   and the difference is only whether the order row is written before the rollback.
--
--   NULL keeps today's behaviour, so a client that has not shipped the new parameter keeps
--   working. The contract migration drops that default once the app sends it, which is what makes
--   the check mandatory.
--
--   Nothing else about pricing changes: the server still computes the total, and the client is
--   still not trusted to set it. This only makes the two numbers have to agree.
--
-- WHEN THE DEFAULT GOES
--   The contract migration drops it when the build carrying the expected total is the only
--   build installed. Until then the default is what keeps a phone running an older build
--   able to check out at all, and dropping it early would break every one of them at the
--   moment it reached the server.
--   When that migration is written, do not hand-compute the expected total for the tests
--   that call create_order positionally. Call it with the values each test already uses,
--   read the total the server computes, and pin that: sixteen measurements, not sixteen
--   sums. A wrong sum and a broken check fail the same way, which is the trap.
DO $migration$
DECLARE
  v_oid oid := 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)'::regprocedure;
  v_def text;
  v_new text;
  v_hits integer;
  v_hits_early integer;
  v_guard constant text :=
$g$  -- 1268: the total the customer was shown. The server still prices the order; this only
  -- makes the two numbers agree before anything is charged. A disagreement means the button's
  -- price was stale, and the order must not be created at a number the customer never saw.
  if p_expected_total is not null
     and round(coalesce(v_total, 0), 2) is distinct from round(p_expected_total, 2) then
    raise exception 'TOTAL_MISMATCH: this order totals % but the customer was shown %',
      round(coalesce(v_total, 0), 2), round(p_expected_total, 2);
  end if;
$g$;
  v_anchor_early constant text := E'    v_total := v_total - v_credit;\n  end if;\n';
  v_anchor_late constant text := E'  -- 623: wallet orders are debited here, after the platform credit has been\n';
  v_sig_old constant text := 'p_recipient_phone text DEFAULT NULL::text)';
  v_sig_new constant text := 'p_recipient_phone text DEFAULT NULL::text, p_expected_total numeric DEFAULT NULL::numeric)';
BEGIN
  IF to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)') IS NULL THEN
    RAISE EXCEPTION '1268 aborted: the 11-argument create_order is not installed, so this file is being applied to a database it was not written against';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  IF position('1268:' in v_def) > 0 THEN
    RAISE EXCEPTION '1268 aborted: create_order already carries the expected-total check';
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_sig_old, ''))) / length(v_sig_old);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1268 aborted: the signature tail matched % times in the live definition, expected exactly 1', v_hits;
  END IF;
  -- The body this file was written against is production's, and it carries the wallet debit and
  -- the comment 623 wrote above it. It does NOT carry WALLET_PAYMENT_NOT_AVAILABLE: that was
  -- 415's refusal, and 623 replaced it with the debit. Requiring both markers made this file
  -- refuse on the very body it was proven against, which is a guard that fails the database it
  -- is meant to protect.
  IF position('INSUFFICIENT_WALLET_BALANCE' in v_def) = 0
     OR position('623: wallet orders are debited here' in v_def) = 0 THEN
    RAISE EXCEPTION '1268 aborted: create_order is not the body carrying the wallet debit this check was written against';
  END IF;

  v_new := replace(v_def, v_sig_old, v_sig_new);
  v_hits_early := (length(v_new) - length(replace(v_new, v_anchor_early, ''))) / length(v_anchor_early);
  IF v_hits_early = 1 THEN
    v_new := replace(v_new, v_anchor_early, v_anchor_early || v_guard);
  ELSE
    v_hits := (length(v_new) - length(replace(v_new, v_anchor_late, ''))) / length(v_anchor_late);
    IF v_hits <> 1 THEN
      RAISE EXCEPTION '1268 aborted: neither anchor is unique in the live body (post-credit % times, wallet line % times), so this file cannot place the check ahead of the charge', v_hits_early, v_hits;
    END IF;
    v_new := replace(v_new, v_anchor_late, v_guard || v_anchor_late);
  END IF;
  IF position('TOTAL_MISMATCH' in v_new) = 0 OR position('p_expected_total numeric' in v_new) = 0 THEN
    RAISE EXCEPTION '1268 aborted: the rebuilt definition did not take the check and the parameter';
  END IF;

  -- One function, one signature: the 11-argument form goes, so PostgREST never sees two
  -- overloads and nothing can call the version without the parameter.
  EXECUTE 'DROP FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)';
  EXECUTE v_new;
  REVOKE ALL ON FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text,numeric) FROM PUBLIC, anon;
  GRANT EXECUTE ON FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text,numeric) TO authenticated;

  -- Postcheck.
  IF to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)') IS NOT NULL THEN
    RAISE EXCEPTION '1268: the 11-argument create_order survived the drop';
  END IF;
  IF to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text,numeric)') IS NULL THEN
    RAISE EXCEPTION '1268: the 12-argument create_order was not created';
  END IF;
  v_def := pg_get_functiondef('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text,numeric)'::regprocedure);
  IF position('TOTAL_MISMATCH' in v_def) = 0 THEN
    RAISE EXCEPTION '1268: the installed body does not carry the expected-total check';
  END IF;
  IF position('p_expected_total numeric DEFAULT NULL::numeric' in v_def) = 0 THEN
    RAISE EXCEPTION '1268: the installed body does not default p_expected_total, so every existing caller would break at once';
  END IF;
  IF position('INSUFFICIENT_WALLET_BALANCE' in v_def) = 0 OR position('623: wallet orders are debited here' in v_def) = 0 THEN
    RAISE EXCEPTION '1268: the rebuilt body lost the wallet block';
  END IF;
  IF has_function_privilege('anon', 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text,numeric)'::regprocedure, 'EXECUTE') THEN
    RAISE EXCEPTION '1268: anon can execute create_order';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text,numeric)'::regprocedure, 'EXECUTE') THEN
    RAISE EXCEPTION '1268: authenticated lost EXECUTE on create_order';
  END IF;
END
$migration$;
