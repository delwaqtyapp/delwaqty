DO $a$ BEGIN
 IF (SELECT md5(prosrc) FROM pg_proc WHERE oid='public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure) IS DISTINCT FROM '10b0362e3b21f2fbb7da423532599b4f'
 THEN RAISE EXCEPTION 'rollback did not restore the pinned pre-image of _mwallet_post'; END IF;
 RAISE NOTICE 'pre-image restored (md5 pinned)';
END $a$;
