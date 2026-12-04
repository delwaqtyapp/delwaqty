-- 731: the merchant can remove the store logo / cover (R4-M05).
--
-- The gap (verified live 2026-12-04): clearing the logo field and saving
-- answers "saved successfully" but the old logo stays. update_my_storefront
-- (479) does logo_url = COALESCE(p_logo_url, logo_url), so NULL means
-- "keep" and there is no way to say "clear" — the app sends NULL for an
-- emptied field. The only working removal was a direct table edit.
--
-- This migration adds one narrow RPC, clear_my_storefront_image(p_kind),
-- for the caller's own merchant: 'logo' or 'cover' sets that column to
-- NULL. It does NOT touch update_my_storefront (its pinned overloads and
-- the app's resend-unchanged-values contract stay exactly as they are).
-- The app adds explicit remove buttons that call it; clearing the text
-- field and saving still keeps the old image, because that is what NULL
-- means in the save RPC.
-- No top-level BEGIN/COMMIT: the applier owns the transaction.
-- Rollback: supabase/rollback/731_clear_storefront_image_rollback.sql.

CREATE OR REPLACE FUNCTION public.clear_my_storefront_image(p_kind text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  v_merchant := public.resolve_my_merchant();
  IF v_merchant IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_MERCHANT');
  END IF;
  IF p_kind NOT IN ('logo', 'cover') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_KIND');
  END IF;
  IF p_kind = 'logo' THEN
    UPDATE public.merchants
       SET logo_url = NULL, updated_at = now()
     WHERE id = v_merchant;
  ELSE
    UPDATE public.merchants
       SET cover_url = NULL, updated_at = now()
     WHERE id = v_merchant;
  END IF;
  RETURN jsonb_build_object('ok', true, 'code', 'OK');
END;
$function$;
REVOKE ALL ON FUNCTION public.clear_my_storefront_image(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.clear_my_storefront_image(text) TO authenticated, service_role;

NOTIFY pgrst, 'reload schema';
