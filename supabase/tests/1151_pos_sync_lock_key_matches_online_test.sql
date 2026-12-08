-- Run after 1000 and 1151. DISPOSABLE-DATABASE-ONLY.
--
-- The push and the online sale write the same (merchant_id, idempotency_key) row, so
-- they have to wait on the same advisory lock key. They did not: 1151 took
-- hashtextextended(merchant||':'||op_id, 0) and 1000:175 takes
-- hashtext(merchant||':'||idempotency_key). Two hash functions, two different numbers
-- for the same string, so the lock excluded nothing across the two paths.
--
-- The consequence is not a double booking - the unique index prevents that - it is a
-- permanent refusal for a sale that is on the books: the push's line guards run before
-- its insert, so a push that arrives while an online call is committing the same key
-- can refuse a bad line for a sale that is about to exist, and the till reads that
-- refusal as "correct the line and re-enter the invoice".
--
-- A comment saying "keep these identical" is what was missing before, and a comment can
-- be ignored. This reads both installed bodies, strips their comments, extracts the
-- expression each passes to pg_advisory_xact_lock, and compares them.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
  v_push text;
  v_online text;
  v_push_expr text;
  v_online_expr text;
  v_push_fn text;
  v_online_fn text;
  v_locks integer;
BEGIN
  -- Both bodies, comments stripped: a commented-out expression must never satisfy this,
  -- and the prose above the line in 1151 names the other function by path.
  SELECT pg_get_functiondef('public.cashier_sync_push(uuid,jsonb,uuid,text)'::regprocedure) INTO v_push;
  SELECT pg_get_functiondef('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text,uuid)'::regprocedure) INTO v_online;

  ASSERT v_push IS NOT NULL, '1151 lock test: cashier_sync_push is missing';
  ASSERT v_online IS NOT NULL, '1151 lock test: pos_create_sale is missing';

  v_push := regexp_replace(v_push, '/\*.*?\*/', ' ', 'gs');
  v_push := regexp_replace(v_push, '--[^\n]*', ' ', 'g');
  v_push := regexp_replace(v_push, '\s+', ' ', 'g');
  v_online := regexp_replace(v_online, '/\*.*?\*/', ' ', 'gs');
  v_online := regexp_replace(v_online, '--[^\n]*', ' ', 'g');
  v_online := regexp_replace(v_online, '\s+', ' ', 'g');

  -- Exactly one advisory lock in the push body: a second one, taken for the same key
  -- with a different expression, would put the two paths back where they were.
  v_locks := (length(v_push) - length(replace(v_push, 'pg_advisory_xact_lock', '')))
             / length('pg_advisory_xact_lock');
  ASSERT v_locks = 1, 'the push takes ' || v_locks || ' advisory locks, expected exactly 1';

  v_push_expr := substring(v_push from 'pg_advisory_xact_lock\(\s*(hashtext[a-z]*\([^()]*\))');
  v_online_expr := substring(v_online from 'pg_advisory_xact_lock\(\s*(hashtext[a-z]*\([^()]*\))');

  ASSERT v_push_expr IS NOT NULL, 'no advisory lock expression found in the push body';
  ASSERT v_online_expr IS NOT NULL, 'no advisory lock expression found in pos_create_sale';

  -- The two expressions as written. The variable names differ by design (the push has
  -- the op id, the online call has the idempotency key); everything else must match.
  ASSERT v_push_expr = 'hashtext(p_merchant_id::text || '':'' || v_op_id::text)',
    'the push lock expression is not the online one: ' || v_push_expr;
  ASSERT v_online_expr = 'hashtext(p_merchant_id::text || '':'' || p_idempotency_key)',
    'pos_create_sale:175 changed its lock expression, so 1151:337 has to change with it: ' || v_online_expr;

  -- And the property that makes them the same key space, derived rather than repeated:
  -- the hash function each one calls.
  v_push_fn := split_part(v_push_expr, '(', 1);
  v_online_fn := split_part(v_online_expr, '(', 1);
  ASSERT v_push_fn = v_online_fn,
    'the push hashes with ' || v_push_fn || ' and the online sale with ' || v_online_fn ||
    ', which are different numbers for the same string, so the lock excludes nothing across the two paths';
END
$$;
ROLLBACK;
