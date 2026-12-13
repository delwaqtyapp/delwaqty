-- Rollback for 957: drop the own-profile RPC. After this runs providers have
-- no supported way to edit their own profile (556 removed the direct path).
DROP FUNCTION IF EXISTS public.update_my_provider_profile(text,text,text,text,double precision,double precision,text[]);

DO $rb_957$
BEGIN
  IF to_regprocedure('public.update_my_provider_profile(text,text,text,text,double precision,double precision,text[])') IS NOT NULL THEN
    RAISE EXCEPTION 'rollback verify: function still present';
  END IF;
END
$rb_957$;
