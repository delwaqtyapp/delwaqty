-- pgTAP: 1377 payment-method switch. Behaviour of the predicate under each
-- setting, the trigger is attached, and client roles cannot call the helpers.
BEGIN;
SELECT plan(15);

UPDATE public.platform_settings SET order_payment_methods = NULL WHERE id = 'default';
SELECT ok(public._order_payment_method_enabled('instapay'), 'NULL setting: instapay allowed (no restriction)');
SELECT ok(public._order_payment_method_enabled('cash'),     'NULL setting: cash allowed');

UPDATE public.platform_settings SET order_payment_methods = '{cash}' WHERE id = 'default';
SELECT ok(public._order_payment_method_enabled('cash'),          '{cash}: cash allowed');
SELECT ok(NOT public._order_payment_method_enabled('instapay'),  '{cash}: instapay refused');
SELECT ok(NOT public._order_payment_method_enabled('wallet'),    '{cash}: wallet refused');

UPDATE public.platform_settings SET order_payment_methods = '{cash,instapay}' WHERE id = 'default';
SELECT ok(public._order_payment_method_enabled('instapay'), '{cash,instapay}: instapay allowed once switched on');

SELECT ok(EXISTS (SELECT 1 FROM pg_trigger
                   WHERE tgrelid = 'public.orders'::regclass
                     AND tgname = 'orders_payment_method_switch'
                     AND tgenabled = 'O'),
          'trigger orders_payment_method_switch is attached and enabled');

SELECT ok((SELECT count(*) > 0 AND bool_and(t.tgrelid = 'public.orders'::regclass)
              FROM pg_trigger t
             WHERE t.tgfoid = 'public._orders_payment_method_switch()'::regprocedure),
          'switch only guards customer orders: top-ups, licence purchases and POS sales are never checked');

-- The trigger body itself, on a scratch table carrying the same column, so the
-- refusal is exercised without building a whole order.
CREATE TEMP TABLE t1377 (id int PRIMARY KEY, payment_method text NOT NULL);
CREATE TRIGGER t1377_switch BEFORE INSERT OR UPDATE OF payment_method ON t1377
  FOR EACH ROW EXECUTE FUNCTION public._orders_payment_method_switch();
UPDATE public.platform_settings SET order_payment_methods = NULL WHERE id = 'default';
INSERT INTO t1377 VALUES (2, 'instapay');
UPDATE public.platform_settings SET order_payment_methods = '{cash}' WHERE id = 'default';
SELECT lives_ok($$INSERT INTO t1377 VALUES (1, 'cash')$$, '{cash}: a cash row is accepted');
SELECT throws_ok($$INSERT INTO t1377 VALUES (3, 'instapay')$$, 'P0001', 'PAYMENT_METHOD_NOT_ENABLED',
                 '{cash}: an instapay row is refused');
SELECT throws_ok($$UPDATE t1377 SET payment_method = 'wallet' WHERE id = 1$$, 'P0001', 'PAYMENT_METHOD_NOT_ENABLED',
                 '{cash}: switching a row to wallet is refused');
SELECT lives_ok($$UPDATE t1377 SET payment_method = 'instapay' WHERE id = 2$$,
                '{cash}: an older instapay row that keeps its method can still be updated');
SELECT throws_ok($$UPDATE public.platform_settings SET order_payment_methods = '{}' WHERE id = 'default'$$, '23514',
                 NULL, 'an empty list is refused: it would block cash too');

SELECT ok(NOT has_function_privilege('authenticated', 'public._order_payment_method_enabled(text)', 'EXECUTE'),
          'authenticated cannot call _order_payment_method_enabled');
SELECT ok(NOT has_function_privilege('anon', 'public._orders_payment_method_switch()', 'EXECUTE'),
          'anon cannot call _orders_payment_method_switch');

SELECT * FROM finish();
ROLLBACK;
