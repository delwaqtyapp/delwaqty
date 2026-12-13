# Review log

Format: `date | path | purpose | issues | status (ok / fixed / needs-fix)`. Append only. See CLAUDE.md, "Review guard".

2026-12-13 | tool/review_guard.py | review guard helper | none | ok
2026-12-13 | supabase/migrations/1376_invoker_plpgsql_search_path.sql | 1376 search_path pin for 25 invoker plpgsql fns | advisor function_search_path_mutable; applied on staging 2026-12-13 (16 present there) | fixed
2026-12-13 | supabase/rollback/1376_invoker_plpgsql_search_path_rollback.sql | 1376 search_path pin for 25 invoker plpgsql fns | advisor function_search_path_mutable; applied on staging 2026-12-13 (16 present there) | fixed
2026-12-13 | supabase/tests/1376_invoker_plpgsql_search_path_test.sql | 1376 search_path pin for 25 invoker plpgsql fns | advisor function_search_path_mutable; applied on staging 2026-12-13 (16 present there) | fixed
2026-12-13 | supabase/migrations/1377_order_payment_methods_switch.sql | 1377 cash-only launch switch for order payment methods | server accepted instapay/vodafone_cash/wallet despite cash-only launch; applied on staging, staging set to {cash} | fixed
2026-12-13 | supabase/rollback/1377_order_payment_methods_switch_rollback.sql | 1377 cash-only launch switch for order payment methods | server accepted instapay/vodafone_cash/wallet despite cash-only launch; applied on staging, staging set to {cash} | fixed
2026-12-13 | supabase/tests/1377_order_payment_methods_switch_test.sql | 1377 cash-only launch switch for order payment methods | server accepted instapay/vodafone_cash/wallet despite cash-only launch; applied on staging, staging set to {cash} | fixed
2026-12-13 | supabase/migrations/1377_order_payment_methods_switch.sql | customer order payment switch | scope stated: top-ups, licences, POS not covered | fixed
2026-12-13 | supabase/tests/1377_order_payment_methods_switch_test.sql | pgTAP for 1377 | added scope assertion (trigger only on orders) | fixed
