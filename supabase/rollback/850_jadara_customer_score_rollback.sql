-- Rollback for 850 (جدارة customer score).
--
-- Drops everything 850 created and nothing else. It does not touch
-- delivery_incidents, refusal_events, orders, driver_earnings, notifications or
-- any 393/849 object: 850 only read those. Dropping the ledger and the settings
-- row loses the scores themselves, which is the point of a rollback: the facts
-- they were computed from (refusal_events, delivery_incidents, orders) stay.
--
-- Safe to run twice: every drop is IF EXISTS.

DROP TRIGGER IF EXISTS trg_jadara_fee_paid ON public.orders;
DROP TRIGGER IF EXISTS trg_jadara_door_refusal ON public.delivery_incidents;
DROP TRIGGER IF EXISTS trg_jadara_refusal_event ON public.refusal_events;
DROP TRIGGER IF EXISTS trg_jadara_settings_guard ON public.jadara_settings;

DROP FUNCTION IF EXISTS public.customer_buy_jadara_points(integer);
DROP FUNCTION IF EXISTS public.admin_update_jadara_settings(jsonb);
DROP FUNCTION IF EXISTS public.admin_jadara_decide(uuid, boolean, text);
DROP FUNCTION IF EXISTS public.admin_jadara_list(integer, integer);
DROP FUNCTION IF EXISTS public.admin_jadara_get(uuid);
DROP FUNCTION IF EXISTS public.my_jadara();
DROP FUNCTION IF EXISTS public.jadara_order_cap(uuid);
DROP FUNCTION IF EXISTS public._jadara_breakdown(uuid);
DROP FUNCTION IF EXISTS public._jadara_fee_paid_later();
DROP FUNCTION IF EXISTS public._jadara_capture_door_refusal();
DROP FUNCTION IF EXISTS public._jadara_capture_refusal_event();
DROP FUNCTION IF EXISTS public._jadara_insert_event(uuid,text,integer,uuid,uuid,uuid,text,text,text);
DROP FUNCTION IF EXISTS public._jadara_next_penalty(uuid);
DROP FUNCTION IF EXISTS public._jadara_score(uuid);
DROP FUNCTION IF EXISTS public.jadara_settings_guard();

DROP TABLE IF EXISTS public.customer_jadara_events;
DROP TABLE IF EXISTS public.jadara_settings;
