-- 1426: the delivery-debt block takes the users row, so an order cannot slip through the window.
--
-- RE-CUT AND RENUMBERED. This was 1417 on #2105 (draft, 461 commits behind master). Production's
-- applied high-water is now 1422, so a file numbered 1417 could never run there - the applier
-- refuses at or below the mark. The number 1417 is burned, not reused; this file is 1426, the
-- first free number above the reserved 1423/1424 and the taken 1425, claimed in the ledger in
-- the same PR. The body, pins and test are #2105's unchanged apart from the number.
--
-- THE DEFECT, measured on production rather than read from a file. _orders_refuse_while_indebted
-- (deployed md5 1f478e168ed189af3d39fd0e71bb388f, 841 chars) runs BEFORE INSERT ON public.orders,
-- reads public.customer_delivery_debts by user_id, and RETURNs NEW when no open debt exists. The
-- writer that creates a debt - _refusal_reason_effects, deployed md5 0247caa529d5c735a3220ad0b2ee6c72,
-- 9098 chars - inserts into customer_delivery_debts and takes no lock on anything the order insert
-- touches: its first statement is `SELECT * INTO v_order FROM public.orders WHERE id = p_order_id;`,
-- with no FOR UPDATE, so even the old order row is not held. The two writers meet only on the users
-- row, and both take FOR KEY SHARE there through their foreign keys - a lock that does not conflict
-- with itself. So an order inserted between the debt path's read and its commit sees no open debt,
-- and the block the policy promises does not fire.
--
-- WHY FOR UPDATE AND NOT SOMETHING GENTLER. The conflict matrix is the whole argument: FOR KEY SHARE
-- conflicts only with FOR UPDATE. FOR NO KEY UPDATE does not conflict with it, which is the trap the
-- merchants trigger hit earlier today, and FOR SHARE does not either. So the lock that makes these
-- two writers meet is FOR UPDATE on the users row, on both sides.
--
-- IT ALSO MOVES A ROLLBACK THAT IS NOT ITS OWN. 1398's rollback refuses to drop _refusal_reason_effects
-- unless the standing body is the one 1398 wrote (9098/0247caa529d5c735a3220ad0b2ee6c72). The moment
-- this file lands, the standing body is this file's (9169/a6512876e38035ae2ae0d4c6138b51e8) and that
-- rollback stops running at all - a guard that cannot recognise a legitimate successor is a guard that
-- has become a landmine. So the same change widens that pin to accept both bodies, with a comment
-- saying which is which. A migration cannot edit a rollback file, so the edit travels with this PR
-- rather than inside this SQL: supabase/rollback/1398_refusal_debt_and_reversal_rollback.sql.
--
-- ITS TEST. supabase/tests/1426_orders_debt_block_two_session_test.sql, plan 8. It does not stage the
-- pre-fix world, because it cannot: once this file is applied, the guard's FOR UPDATE is what closes the
-- window, and the outcome that belonged to the old world - the order going through while the debt is
-- uncommitted - is unreachable on any database carrying 1426. That reproduction belongs to a chain that
-- predates this file. What the test stages instead is a writer that takes no lock of its own, and the
-- order is stopped anyway: the guard does not depend on the writer's cooperation, so an old body still
-- running during a rolling deploy is covered too. The phases, the lock-mode argument and the reason each
-- expectation is what it is live in the test's own header, not here. It has been run, and what the run
-- on this file proves is the assertion that matters: the debt insert's own foreign-key FOR KEY SHARE is
-- what stops the order.
--

-- WHICH OF THE TWO LOCKS DOES THE WORK, measured rather than assumed: the guard's. The debt insert holds
-- FOR KEY SHARE on the users row through customer_delivery_debts.user_id's foreign key whether or not
-- the writer takes anything of its own, and FOR UPDATE conflicts with FOR KEY SHARE - so the order
-- insert is stopped by the guard's lock alone, without the writer's cooperation. The writer-side
-- statement stays as belt and braces: it states the ordering where the debt is created, and it does
-- not depend on that foreign key continuing to exist.
--
-- WHAT THIS FILE CHANGES. Two functions, each pinned by md5 and length before it is touched, so a body
-- that has moved refuses here instead of being patched blind:
--   1. _orders_refuse_while_indebted takes the users row FOR UPDATE before it reads the debts.
--   2. _refusal_reason_effects takes the same lock before it inserts the debt.
-- The lock is on the customer's users row, which both paths already read; nothing else is serialised
-- by it, and no row is locked for a customer who has no debt path running.
--
--
-- THE TRAP THIS FILE ALMOST FELL INTO, kept because the next person will: the first version of this
-- patch re-emitted prosrc inside a CREATE OR REPLACE. prosrc is the body only - SECURITY DEFINER, SET
-- search_path and the volatility marker are attributes of the function, not text in its body - so that
-- version would have silently stripped them, and a lock fix that quietly changed a function's security
-- attributes would be a worse defect than the race it fixed. The patch below reads pg_get_functiondef
-- and rewrites the whole definition for that reason.

-- ROLLBACK: supabase/rollback/1426_orders_debt_block_takes_the_users_row_rollback.sql restores both
-- bodies to the deployed text this file pinned.

DO $pin1$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._orders_refuse_while_indebted()'::regprocedure;
  IF v_md5 IS DISTINCT FROM '1f478e168ed189af3d39fd0e71bb388f' OR v_len IS DISTINCT FROM 841 THEN
    RAISE EXCEPTION '1426 pins _orders_refuse_while_indebted at md5 1f478e168ed189af3d39fd0e71bb388f length 841; the installed body is md5 % length %. Read the difference and re-pin before applying.', v_md5, v_len;
  END IF;
END
$pin1$;

DO $pin2$
DECLARE v_md5 text; v_len integer;
BEGIN
  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len
    FROM pg_proc WHERE oid = 'public._refusal_reason_effects(uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '0247caa529d5c735a3220ad0b2ee6c72' OR v_len IS DISTINCT FROM 9098 THEN
    RAISE EXCEPTION '1426 pins _refusal_reason_effects at md5 0247caa529d5c735a3220ad0b2ee6c72 length 9098; the installed body is md5 % length %. Read the difference and re-pin before applying.', v_md5, v_len;
  END IF;
END
$pin2$;

-- ─── 1. the guard takes the row ────────────────────────────────────────────────────────────────
DO $patch1$
DECLARE
  v_def text;
  v_new text;
  v_anchor constant text := 'SELECT coalesce(sum(d.amount), 0), count(*)';
  v_lock constant text := E'  PERFORM 1 FROM public.users WHERE id = NEW.user_id FOR UPDATE;\n  ';
BEGIN
  -- pg_get_functiondef, not prosrc: the body is only half a function, and re-emitting it alone would
  -- drop SECURITY DEFINER, SET search_path and the volatility marker, which are attributes and not
  -- text. The full definition is patched, so every attribute survives by construction.
  SELECT pg_get_functiondef('public._orders_refuse_while_indebted()'::regprocedure) INTO v_def;
  IF position(v_anchor in v_def) = 0 THEN
    RAISE EXCEPTION '1426: the debt read anchor is not in the deployed definition - read it and re-pin';
  END IF;
  IF position('FOR UPDATE' in v_def) > 0 THEN
    RAISE EXCEPTION '1426: the deployed definition already contains FOR UPDATE - this file has been applied or the body moved; refusing to patch it twice';
  END IF;
  v_new := replace(v_def, v_anchor, v_lock || v_anchor);
  EXECUTE v_new;
END
$patch1$;

-- ─── 2. the writer takes the same row ──────────────────────────────────────────────────────────
DO $patch2$
DECLARE
  v_def text;
  v_new text;
  v_anchor constant text := 'INSERT INTO public.customer_delivery_debts';
  v_lock constant text := E'  PERFORM 1 FROM public.users WHERE id = v_order.user_id FOR UPDATE;\n  ';
BEGIN
  SELECT pg_get_functiondef('public._refusal_reason_effects(uuid)'::regprocedure) INTO v_def;
  IF position(v_anchor in v_def) = 0 THEN
    RAISE EXCEPTION '1426: the debt insert anchor is not in the deployed definition - read it and re-pin';
  END IF;
  IF position('FOR UPDATE' in v_def) > 0 THEN
    RAISE EXCEPTION '1426: the deployed definition already contains FOR UPDATE - refusing to patch it twice';
  END IF;
  v_new := replace(v_def, v_anchor, v_lock || v_anchor);
  EXECUTE v_new;
END
$patch2$;

-- ─── postchecks: both bodies carry the lock, and nothing else moved ────────────────────────────
DO $check$
DECLARE v_a text; v_b text;
BEGIN
  SELECT prosrc INTO v_a FROM pg_proc WHERE oid = 'public._orders_refuse_while_indebted()'::regprocedure;
  SELECT prosrc INTO v_b FROM pg_proc WHERE oid = 'public._refusal_reason_effects(uuid)'::regprocedure;
  IF position('FROM public.users WHERE id = NEW.user_id FOR UPDATE' in v_a) = 0 THEN
    RAISE EXCEPTION '1426: the guard did not take the users row';
  END IF;
  IF position('FROM public.users WHERE id = v_order.user_id FOR UPDATE' in v_b) = 0 THEN
    RAISE EXCEPTION '1426: the writer did not take the users row';
  END IF;
  -- the logic the two bodies had must survive the patch: the raise, the debt insert, the conflict arm
  IF position('ORDER_BLOCKED_DELIVERY_DEBT' in v_a) = 0 THEN
    RAISE EXCEPTION '1426: the guard lost its refusal sentence';
  END IF;
  IF position('ON CONFLICT (order_id) DO NOTHING' in v_b) = 0 THEN
    RAISE EXCEPTION '1426: the writer lost its ON CONFLICT arm';
  END IF;
END
$check$;
