-- Rollback for 1389: nothing to put back, and that is the point.
--
-- 1389 installs no body: it certifies the composed 1380 body (1266's NaN/Infinity
-- predicate behind 1380's TOPUP_DISABLED customer refusal, stripped 5433 /
-- 264320b83d43883e076994aa66985be1) and writes nothing. Its rollback is therefore a pin
-- and a notice: it proves the body is still the one 1389 certified, and changes nothing.
--
-- 1346's rollback is deliberately NOT carried. It restored the pre-1266 body (4069 /
-- 1f92b330), which today would strip both the predicate and the customer refusal in one
-- replace - reopening customer top-up for an amount that is not a number. Removing the
-- predicate is 1266's rollback decision and removing the refusal is 1380's; neither is
-- this carrier's to make by standing behind a number that certified their composition.
--
-- Idempotent. No top-level BEGIN/COMMIT.

SET LOCAL lock_timeout = '10s';

DO $pin$
DECLARE v_len int; v_md5 text;
BEGIN
  SELECT length(rtrim(p.prosrc, E'\n')), md5(rtrim(p.prosrc, E'\n')) INTO v_len, v_md5
    FROM pg_proc p
   WHERE p.oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;
  IF v_len IS DISTINCT FROM 5433 OR v_md5 IS DISTINCT FROM '264320b83d43883e076994aa66985be1' THEN
    RAISE EXCEPTION '1389 rollback pins the certified body at stripped length 5433, md5 264320b83d43883e076994aa66985be1 (the composed 1380 body); the installed body is stripped length %, md5 %. Read the difference before rolling anything back.', v_len, v_md5;
  END IF;
  RAISE NOTICE '1389 rollback: the certified body is untouched; this carrier installed nothing, so nothing is restored';
END $pin$;
