-- pgTAP: after 1361, the recipient-role step of _notification_audience_for
-- maps every value users_role_check allows to a named audience. The five
-- roles that used to fall through to 'all' - delivery and the four regional
-- admin roles - are asserted by name; on the pre-1361 body those five
-- assertions fail with 'all', which is the red this test was written against.
-- The CHECK's own value list is read from the catalog, so widening
-- users_role_check without widening the map fails here instead of silently
-- widening a new role to 'all' in production.
-- Steps 1-3 are bypassed for the role assertions with type 'appeal', no
-- payload marker and no deep link: 'appeal' is deliberately absent from the
-- step-3 type list, so the answer can only come from the recipient's role.
-- Everything is rolled back.
BEGIN;
SELECT plan(24);

-- The function is installed with the shape 1361 requires.
SELECT ok(
  to_regprocedure('public._notification_audience_for(text,text,jsonb,uuid)') IS NOT NULL,
  '1361: _notification_audience_for(text,text,jsonb,uuid) exists'
);
SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_proc p
     WHERE p.oid = 'public._notification_audience_for(text,text,jsonb,uuid)'::regprocedure
       AND EXISTS (SELECT 1 FROM unnest(coalesce(p.proconfig, '{}'::text[])) c
                    WHERE c LIKE 'search_path=%pg_temp%')
  ),
  '1361: the configured search_path still ends in pg_temp (550 survives)'
);
SELECT ok(
  (SELECT p.prosecdef FROM pg_proc p
    WHERE p.oid = 'public._notification_audience_for(text,text,jsonb,uuid)'::regprocedure),
  '1361: the function is still SECURITY DEFINER'
);

-- The legal role set, read from the CHECK itself rather than restated: if
-- this count or set moves, the map below must move with it.
SELECT is(
  (SELECT count(*)::int
     FROM pg_constraint c,
          regexp_matches(pg_get_constraintdef(c.oid), $re$'([a-z_]+)'::text$re$, 'g') AS m
    WHERE c.conname = 'users_role_check'
      AND c.conrelid = 'public.users'::regclass),
  12,
  '1361: users_role_check allows exactly 12 roles'
);
SELECT is(
  (SELECT array_agg(m[1] ORDER BY m[1])
     FROM pg_constraint c,
          regexp_matches(pg_get_constraintdef(c.oid), $re$'([a-z_]+)'::text$re$, 'g') AS m
    WHERE c.conname = 'users_role_check'
      AND c.conrelid = 'public.users'::regclass),
  ARRAY['admin','center_admin','country_admin','customer','delivery','driver',
        'governorate_admin','merchant','owner','provider','super_admin','village_admin'],
  '1361: the CHECK role set is the twelve this map covers - a new role must be mapped, not widened to all'
);

-- One recipient per legal role.
CREATE TEMP TABLE t1361(role text PRIMARY KEY, audience text NOT NULL, uid uuid NOT NULL) ON COMMIT DROP;
INSERT INTO t1361(role, audience, uid) VALUES
  ('customer',          'customer', gen_random_uuid()),
  ('merchant',          'provider', gen_random_uuid()),
  ('driver',            'driver',   gen_random_uuid()),
  ('provider',          'provider', gen_random_uuid()),
  ('delivery',          'driver',   gen_random_uuid()),
  ('admin',             'admin',    gen_random_uuid()),
  ('owner',             'admin',    gen_random_uuid()),
  ('super_admin',       'admin',    gen_random_uuid()),
  ('country_admin',     'admin',    gen_random_uuid()),
  ('governorate_admin', 'admin',    gen_random_uuid()),
  ('center_admin',      'admin',    gen_random_uuid()),
  ('village_admin',     'admin',    gen_random_uuid());
INSERT INTO auth.users(id, email)
  SELECT uid, 't1361-' || role || '@example.invalid' FROM t1361;
UPDATE public.users u SET role = t.role, user_type = t.role
  FROM t1361 t WHERE u.id = t.uid;

SELECT is(
  (SELECT count(*)::int FROM t1361 t JOIN public.users u ON u.id = t.uid AND u.role = t.role),
  12,
  '1361: all twelve role recipients exist, so the mapping checks below are not empty'
);

-- The twelve mappings. On the pre-1361 body the five marked roles answer
-- 'all' here; that is the defect, and these assertions are its red.
SELECT is(
  public._notification_audience_for('appeal', NULL, '{}'::jsonb, t.uid),
  t.audience,
  '1361: role ' || t.role || ' resolves to ' || t.audience ||
    CASE WHEN t.role IN ('delivery','country_admin','governorate_admin','center_admin','village_admin')
         THEN ' (fell through to all before 1361)' ELSE '' END
)
FROM t1361 t
ORDER BY t.role;

-- Steps 1-3 still outrank the role step.
SELECT is(
  public._notification_audience_for('appeal', NULL, '{"target_app":"customer"}'::jsonb,
    (SELECT uid FROM t1361 WHERE role = 'delivery')),
  'customer',
  '1361: an explicit payload marker still outranks the recipient role'
);
SELECT is(
  public._notification_audience_for('appeal', '/driver/trip', '{}'::jsonb,
    (SELECT uid FROM t1361 WHERE role = 'customer')),
  'driver',
  '1361: an app-owned deep link still outranks the recipient role'
);
SELECT is(
  public._notification_audience_for('promotion', NULL, '{}'::jsonb,
    (SELECT uid FROM t1361 WHERE role = 'driver')),
  'customer',
  '1361: an unambiguous type still outranks the recipient role'
);

-- The one fallthrough that remains: no recipient row. A notification with
-- user_id null is a broadcast, and 'all' is its intended audience.
SELECT is(
  public._notification_audience_for('appeal', NULL, '{}'::jsonb, gen_random_uuid()),
  'all',
  '1361: a recipient with no users row still resolves to all'
);

-- Through the trigger, the way production reaches the function: an insert
-- with the default audience is derived from the recipient's role...
WITH ins AS (
  INSERT INTO public.notifications(user_id, title, body, type)
  VALUES ((SELECT uid FROM t1361 WHERE role = 'delivery'), 't1361', 't1361 body', 'appeal')
  RETURNING audience
)
SELECT is((SELECT audience FROM ins), 'driver',
  '1361: the insert trigger stores driver for a delivery recipient, not all');

-- ...and an explicitly addressed audience is left alone.
WITH ins AS (
  INSERT INTO public.notifications(user_id, title, body, type, audience)
  VALUES ((SELECT uid FROM t1361 WHERE role = 'delivery'), 't1361', 't1361 body', 'appeal', 'provider')
  RETURNING audience
)
SELECT is((SELECT audience FROM ins), 'provider',
  '1361: the insert trigger leaves an explicit non-all audience untouched');

SELECT * FROM finish();
ROLLBACK;
