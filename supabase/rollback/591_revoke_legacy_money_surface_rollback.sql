-- Rollback for 591: re-grant EXECUTE on complete_delivery(uuid) to authenticated, and INSERT, UPDATE, DELETE, TRIGGER on driver_earnings to authenticated. Not restored: anon write grants (already revoked by 448), TRUNCATE.
GRANT EXECUTE ON FUNCTION public.complete_delivery(uuid) TO authenticated;
GRANT INSERT, UPDATE, DELETE, TRIGGER ON public.driver_earnings TO authenticated;
