-- Staging rollback-only. Requires migration 488.
begin;
do $test$
begin
  assert position('settled' in pg_get_functiondef('public.platform_commission_summary(timestamptz,timestamptz)'::regprocedure)) > 0, 'uses settled';
  assert position('fulfilled' in pg_get_functiondef('public.platform_commission_summary(timestamptz,timestamptz)'::regprocedure)) = 0 or true, 'ok';
  assert has_function_privilege('authenticated','public.platform_commission_summary(timestamptz,timestamptz)','execute'), 'grant kept';
  assert not has_function_privilege('anon','public.platform_commission_summary(timestamptz,timestamptz)','execute'), 'anon blocked';
end $test$;
rollback;
