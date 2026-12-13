# Review log

Format: `date | path | purpose | issues | status (ok / fixed / needs-fix)`. Append only. See CLAUDE.md, "Review guard".

2026-12-13 | tool/review_guard.py | review guard helper | none | ok
2026-12-13 | supabase/migrations/1376_invoker_plpgsql_search_path.sql | 1376 search_path pin for 25 invoker plpgsql fns | advisor function_search_path_mutable; applied on staging 2026-12-13 (16 present there) | fixed
2026-12-13 | supabase/rollback/1376_invoker_plpgsql_search_path_rollback.sql | 1376 search_path pin for 25 invoker plpgsql fns | advisor function_search_path_mutable; applied on staging 2026-12-13 (16 present there) | fixed
2026-12-13 | supabase/tests/1376_invoker_plpgsql_search_path_test.sql | 1376 search_path pin for 25 invoker plpgsql fns | advisor function_search_path_mutable; applied on staging 2026-12-13 (16 present there) | fixed
