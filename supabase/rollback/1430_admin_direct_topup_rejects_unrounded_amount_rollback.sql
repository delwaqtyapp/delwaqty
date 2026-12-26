-- Rollback for 1430. No BEGIN/COMMIT: the applier wraps this.
--
-- WHAT THIS UNDOES. 1430 replaced the amount guard in admin_direct_topup with
-- the reject-unrounded predicate. The reverse is the same anchor surgery
-- backwards: the inserted guard text is replaced by the original 410 guard,
-- exactly once, or this rollback raises rather than leaving a body that is
-- neither the fixed one nor the original. Done on pg_get_functiondef, the
-- same way the forward patch was, so attributes and grants are carried
-- rather than rebuilt.
--
-- Rolling this back re-opens the silent rounding: unrounded amounts are
-- stored rounded in the numeric(10,2) columns while audit/notification/reply
-- keep the raw figure (issue #2242). It exists so the change is reversible,
-- not because the old behaviour is wanted.

DO $undo1430$
DECLARE
  v_def text;
  v_ins constant text := $i$  -- 1430: refuse an amount that is not exact to the piastre (and NaN /
  -- infinities, which pass every comparison) instead of letting the
  -- numeric(10,2) columns round it silently while audit/notification/reply
  -- keep the raw figure. Reject, never round (544, 1425, 1429).
  IF p_amount IS NULL OR p_amount::text IN ('NaN', 'Infinity', '-Infinity')
     OR p_amount <= 0 OR round(p_amount, 2) <> p_amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;$i$;
  v_anchor constant text := $a$  IF p_amount IS NULL OR p_amount <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;$a$;
BEGIN
  v_def := pg_get_functiondef('public.admin_direct_topup(text,uuid,numeric,text)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, v_ins, ''))) / length(v_ins) <> 1 THEN
    RAISE EXCEPTION '1430 rollback: the 1430 guard is not present exactly once in public.admin_direct_topup(text,uuid,numeric,text), so this is not the body 1430 produced - read it before rolling anything back';
  END IF;
  EXECUTE replace(v_def, v_ins, v_anchor);
END $undo1430$;

DO $record$
BEGIN
  IF to_regclass('supabase_migrations.rollback_records') IS NOT NULL THEN
    INSERT INTO supabase_migrations.rollback_records (version, reason)
    VALUES ('1430', 'undoes the admin_direct_topup reject-unrounded guard, silent rounding returns (issue #2242)')
    ON CONFLICT (version) DO UPDATE
      SET rolled_back_at = now(), reason = excluded.reason, operator = current_user;
  END IF;
END
$record$;
