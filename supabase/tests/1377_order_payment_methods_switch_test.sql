-- pgTAP: 1377 payment-method switch. Behaviour of the predicate under each
-- setting, the trigger is attached, and client roles cannot call the helpers.
BEGIN;
SELECT plan(10);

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

SELECT ok(NOT has_function_privilege('authenticated', 'public._order_payment_method_enabled(text)', 'EXECUTE'),
          'authenticated cannot call _order_payment_method_enabled');
SELECT ok(NOT has_function_privilege('anon', 'public._orders_payment_method_switch()', 'EXECUTE'),
          'anon cannot call _orders_payment_method_switch');

SELECT * FROM finish();
ROLLBACK;
