-- 812: drop the stale 11-argument overload of update_my_storefront.
--
-- 110 created update_my_storefront with 11 arguments; 119 added a 13-argument
-- overload (the same body plus p_is_open and p_type) and dropped nothing, so
-- both live in the baseline and every argument of both is DEFAULT NULL. A call
-- that names only the shared arguments is therefore a candidate for BOTH
-- functions, and the server refuses it: "function public.update_my_storefront
-- (...) is not unique" (PostgREST surfaces that as PGRST203, "Could not choose
-- the best candidate function between ..."). The merchant storefront save
-- sends exactly that shape - name, description, logo, cover, phone, address,
-- latitude, longitude - so the save fails before it ever reaches the 479
-- guard, and an explicit cast cannot help: the shared arguments have identical
-- types in both candidates, so nothing in the call distinguishes them.
--
-- Nothing needs the 11-argument form. A call naming the shared arguments
-- resolves to the 13-argument one, whose two extra arguments default to NULL
-- ("keep"), and the 479 guard ignores NULLs. Dropping it leaves exactly one
-- candidate for every call shape.
--
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.
DROP FUNCTION IF EXISTS public.update_my_storefront(
  text, text, text, text, text, text,
  double precision, double precision, numeric, numeric, integer
);
