-- Rollback for 591: restore the previous grants.
GRANT EXECUTE ON FUNCTION public.complete_delivery(uuid) TO authenticated;
GRANT INSERT, UPDATE, DELETE, TRIGGER ON public.driver_earnings TO authenticated;
