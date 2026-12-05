-- 787: the order acceptance timer. Warn the merchant at the warning window,
-- auto-cancel at the deadline, tell the customer plainly, record the reason,
-- and keep both windows editable by the owner only.
-- Run after migration 787. Synthetic fixtures; everything rolls back.
BEGIN;
SELECT plan(32);

CREATE TEMP TABLE _t787 (owner_id uuid, mowner_id uuid, customer_id uuid, m1 uuid, p1 uuid, o1 uuid, o2 uuid, o3 uuid);
GRANT SELECT ON _t787 TO anon, authenticated;

SELECT lives_ok($t$
DO $f$
DECLARE ow uuid := gen_random_uuid(); mo uuid := gen_random_uuid(); cu uuid := gen_random_uuid();
        m1 uuid := gen_random_uuid(); p1 uuid := gen_random_uuid();
        o1 uuid := gen_random_uuid(); o2 uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id, email) VALUES (ow, ow::text||'@example.invalid'),
    (mo, mo::text||'@example.invalid'), (cu, cu::text||'@example.invalid');
  INSERT INTO public.users(id, email, full_name, role) VALUES
    (ow, ow::text||'@example.invalid', 'Platform Owner', 'owner'),
    (mo, mo::text||'@example.invalid', 'Shop Owner', 'customer'),
    (cu, cu::text||'@example.invalid', 'Customer', 'customer')
    -- on_auth_user_created already made these rows as 'customer' (475), so the
    -- insert above conflicts. Promote them explicitly, otherwise the owner
    -- fixture is a customer and every SETTINGS_EDIT assertion below would pass
    -- for the wrong reason.
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (m1, mo, 'Timer Fixture Shop', 15, 20, 'active', true);
  INSERT INTO public.products(id, merchant_id, name, price, category, stock_quantity)
    VALUES (p1, m1, 'Timer fixture product', 10, 'Fixture category', 10);
  INSERT INTO public.orders(id, user_id, merchant_id, status, subtotal, total_amount, payment_status)
    VALUES (o1, cu, m1, 'pending', 20, 20, 'pending'),
           (o2, cu, m1, 'confirmed', 20, 20, 'pending');
  INSERT INTO public.order_items(order_id, product_id, quantity, unit_price, total_price)
    VALUES (o1, p1, 2, 10, 20);
  -- the order took stock at checkout, so the finalizer has something to give back
  UPDATE public.orders SET stock_decremented = true WHERE id = o1;
  INSERT INTO _t787 VALUES (ow, mo, cu, m1, p1, o1, o2);
END
$f$;
$t$, 'fixture: owner, shop owner, customer, two orders');

-- §1 the window is stamped from the settings in force at insert
SELECT is((SELECT accept_warn_at - created_at FROM public.orders WHERE id = (SELECT o1 FROM _t787)),
  interval '5 minutes', 'a pending order is stamped with the 5-minute warning');
SELECT is((SELECT accept_deadline_at - created_at FROM public.orders WHERE id = (SELECT o1 FROM _t787)),
  interval '15 minutes', 'a pending order is stamped with the 15-minute deadline');
SELECT is((SELECT accept_deadline_at FROM public.orders WHERE id = (SELECT o2 FROM _t787)),
  NULL::timestamptz, 'a confirmed order (auto-accepted shop) carries no deadline');

-- §2 the warning fires once
SELECT is((public.order_accept_timeout_sweep() ->> 'warned')::int, 0,
  'nothing is warned before the window elapses');
SELECT lives_ok($t$
DO $f$
BEGIN
  UPDATE public.orders SET created_at = now() - interval '6 minutes',
         accept_warn_at = now() - interval '1 minute'
   WHERE id = (SELECT o1 FROM _t787);
END
$f$;
$t$, 'the fixture order is aged past the warning window');
SELECT is((public.order_accept_timeout_sweep() ->> 'warned')::int, 1, 'the first sweep warns once');
SELECT is((SELECT count(*)::int FROM public.notifications
            WHERE user_id = (SELECT mowner_id FROM _t787)
              AND data->>'event' = 'accept_warning'),
  1, 'the shop owner got exactly one accept-warning notification');
SELECT is((public.order_accept_timeout_sweep() ->> 'warned')::int, 0, 'a second sweep warns nothing twice');
SELECT is((SELECT count(*)::int FROM public.notifications
            WHERE user_id = (SELECT mowner_id FROM _t787)
              AND data->>'event' = 'accept_warning'),
  1, 'the shop owner still has exactly one warning');
SELECT is((SELECT deep_link FROM public.notifications
            WHERE user_id = (SELECT mowner_id FROM _t787)
              AND data->>'event' = 'accept_warning' LIMIT 1),
  '/merchant-dashboard/orders', 'the warning opens the merchant order list');

-- §3 the deadline cancels through the shared finalizer
SELECT lives_ok($t$
DO $f$
BEGIN
  UPDATE public.orders SET accept_deadline_at = now() - interval '1 minute'
   WHERE id = (SELECT o1 FROM _t787);
END
$f$;
$t$, 'the fixture order is aged past the deadline');
SELECT is((public.order_accept_timeout_sweep() ->> 'cancelled')::int, 1, 'the sweep cancels it');
SELECT is((SELECT status FROM public.orders WHERE id = (SELECT o1 FROM _t787)), 'cancelled',
  'the order is cancelled');
SELECT is((SELECT cancelled_by FROM public.orders WHERE id = (SELECT o1 FROM _t787)), 'system',
  'the cancellation is recorded as the system''s, not the merchant''s');
SELECT is((SELECT cancel_code FROM public.orders WHERE id = (SELECT o1 FROM _t787)),
  'MERCHANT_ACCEPT_TIMEOUT', 'the machine-readable reason is recorded');
-- this order was stamped 5 minutes before its deadline (the fixture aged
-- created_at), while the platform setting is still 15: the reason must follow
-- the order, not today's setting.
SELECT ok((SELECT cancelled_reason FROM public.orders WHERE id = (SELECT o1 FROM _t787)) LIKE '%5%'
          AND (SELECT cancelled_reason FROM public.orders WHERE id = (SELECT o1 FROM _t787)) NOT LIKE '%15%',
  'the human reason names the window this order was given (5), not today''s 15-minute setting');
SELECT is((SELECT count(*)::int FROM public.notifications
            WHERE user_id = (SELECT customer_id FROM _t787)
              AND data->>'reason' = 'MERCHANT_ACCEPT_TIMEOUT'),
  0, 'the sweep sends no cancel notice of its own (notify_order_events owns both)');
SELECT (to_regprocedure('public.notify_order_events()') IS NOT NULL) AS has_notify_trg \gset
\if :has_notify_trg
SELECT is((SELECT count(*)::int FROM public.notifications
            WHERE user_id = (SELECT customer_id FROM _t787)
              AND data::text LIKE '%' || (SELECT o1 FROM _t787)::text || '%'),
  1, 'the customer was told the order was cancelled, exactly once, by notify_order_events');
\else
SELECT skip('notify_order_events is not in this schema', 1);
\endif
SELECT is((SELECT stock_quantity FROM public.products WHERE id = (SELECT p1 FROM _t787)), 12,
  'the finalizer restocked the two units the order had taken');
SELECT is((SELECT status FROM public.orders WHERE id = (SELECT o2 FROM _t787)), 'confirmed',
  'the confirmed order was never touched');

-- §3b a paid order also tells the customer the money is back in the wallet
SELECT lives_ok($t$
DO $f$
DECLARE v uuid := gen_random_uuid();
BEGIN
  INSERT INTO public.orders(id, user_id, merchant_id, status, subtotal, total_amount,
                            payment_status, created_at, accept_deadline_at, stock_decremented)
  VALUES (v, (SELECT customer_id FROM _t787), (SELECT m1 FROM _t787), 'pending', 30, 30,
          'paid', now() - interval '20 minutes', now() - interval '1 minute', true);
  INSERT INTO public.order_items(order_id, product_id, quantity, unit_price, total_price)
  VALUES (v, (SELECT p1 FROM _t787), 1, 30, 30);
  UPDATE _t787 SET o3 = v;
END
$f$;
$t$, 'fixture: an overdue paid order');
SELECT is((public.order_accept_timeout_sweep() ->> 'cancelled')::int, 1,
  'the paid order is cancelled by the sweep');
SELECT is((SELECT count(*)::int FROM public.notifications
            WHERE user_id = (SELECT customer_id FROM _t787)
              AND data->>'reason' = 'order_cancelled'),
  1, 'the refunded customer got exactly one refund notice');
SELECT ok((SELECT body FROM public.notifications
            WHERE user_id = (SELECT customer_id FROM _t787)
              AND data->>'reason' = 'order_cancelled') LIKE '%لمحفظتك%',
  'the refund notice says the money is back in the wallet');

-- §4 who may change the windows
SELECT throws_ok($t$
DO $f$ BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT mowner_id::text FROM _t787), true);
  PERFORM public.admin_set_order_accept_windows(4, 12);
END $f$;
$t$, 'P0001', NULL, 'a merchant cannot change the platform windows');
SELECT throws_ok($t$
DO $f$ BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT owner_id::text FROM _t787), true);
  PERFORM public.admin_set_order_accept_windows(5, 5);
END $f$;
$t$, 'P0001', NULL, 'a cancellation window equal to the warning window is refused');
SELECT throws_ok($t$
DO $f$ BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT owner_id::text FROM _t787), true);
  PERFORM public.admin_set_order_accept_windows(0, 15);
END $f$;
$t$, 'P0001', NULL, 'a zero warning window is refused');
SELECT lives_ok($t$
DO $f$
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT owner_id::text FROM _t787), true);
  PERFORM public.admin_set_order_accept_windows(3, 10);
  IF (SELECT order_accept_warn_minutes FROM public.platform_settings WHERE id = 'default') <> 3
     OR (SELECT order_accept_cancel_minutes FROM public.platform_settings WHERE id = 'default') <> 10 THEN
    RAISE EXCEPTION 'the owner''s new windows were not stored';
  END IF;
END
$f$;
$t$, 'the owner can change both windows');

-- a later order uses the new window; older orders keep the one they were placed under
SELECT lives_ok($t$
DO $f$
DECLARE v_id uuid := gen_random_uuid();
BEGIN
  INSERT INTO public.orders(id, user_id, merchant_id, status, subtotal, total_amount)
  VALUES (v_id, (SELECT customer_id FROM _t787), (SELECT m1 FROM _t787), 'pending', 10, 10);
  IF (SELECT accept_deadline_at - created_at FROM public.orders WHERE id = v_id) <> interval '10 minutes' THEN
    RAISE EXCEPTION 'a new order did not pick up the changed window';
  END IF;
END
$f$;
$t$, 'a new order is stamped with the changed window');

-- §5 the timer is real, and closed to clients
SELECT ok(EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'order-accept-timeout' AND active
                   AND schedule = '* * * * *'
                   AND command = 'SELECT public.order_accept_timeout_sweep()'),
  'the sweep runs every minute on pg_cron');
SELECT ok(NOT has_function_privilege('authenticated', 'public.order_accept_timeout_sweep()', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.order_accept_timeout_sweep()', 'EXECUTE'),
  'no client role can run the sweep by hand');

SELECT * FROM finish();
ROLLBACK;
