-- Notes: no deep link (the settings route exists only in the customer app, so the notice opens the list in every app).
-- The hourly idempotency key drops a second change within the same UTC hour; the notice is not an audit record.
-- 493: notify the user when a password is added or changed on their own account. Reuses _notify_user (489).
CREATE OR REPLACE FUNCTION public.notify_password_added() RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN RETURN; END IF;
  PERFORM public._notify_user(v_uid,
    U&'\062A\0645 \0625\0636\0627\0641\0629 \0643\0644\0645\0629 \0645\0631\0648\0631 \0644\062D\0633\0627\0628\0643',
    U&'\062A\0645 \062A\0639\064A\064A\0646 \0623\0648 \062A\063A\064A\064A\0631 \0643\0644\0645\0629 \0645\0631\0648\0631 \062D\0633\0627\0628\0643. \0625\0630\0627 \0644\0645 \062A\0643\0646 \0623\0646\062A \0641\063A\064A\0651\0631\0647\0627 \0641\0648\0631\064B\0627.',
    'A password was added to your account',
    'A password was set or changed on your account. If this was not you, change it now.',
    'security', 'user', v_uid, 'password_added', NULL,
    'pwadded:' || v_uid || ':' || to_char(now() AT TIME ZONE 'UTC', 'YYYYMMDDHH24'), 'all');
END $$;
REVOKE ALL ON FUNCTION public.notify_password_added() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.notify_password_added() TO authenticated;
