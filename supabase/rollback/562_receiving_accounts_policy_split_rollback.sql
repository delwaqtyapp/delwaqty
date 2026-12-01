-- Rollback for 562: restore the two baseline policies.
DROP POLICY IF EXISTS receiving_accounts_select_active ON public.financial_receiving_accounts;
DROP POLICY IF EXISTS receiving_accounts_select_admin ON public.financial_receiving_accounts;
DROP POLICY IF EXISTS receiving_accounts_insert_admin ON public.financial_receiving_accounts;
DROP POLICY IF EXISTS receiving_accounts_update_admin ON public.financial_receiving_accounts;
DROP POLICY IF EXISTS receiving_accounts_delete_admin ON public.financial_receiving_accounts;
DROP POLICY IF EXISTS "Anyone can view active receiving accounts" ON public.financial_receiving_accounts;
DROP POLICY IF EXISTS "Financial admins can manage receiving accounts" ON public.financial_receiving_accounts;
CREATE POLICY "Anyone can view active receiving accounts" ON public.financial_receiving_accounts
  AS PERMISSIVE FOR SELECT TO public USING ((is_active = true));
CREATE POLICY "Financial admins can manage receiving accounts" ON public.financial_receiving_accounts
  AS PERMISSIVE FOR ALL TO public
  USING (has_financial_permission(auth.uid(), 'manage_receiving_accounts'::text))
  WITH CHECK (has_financial_permission(auth.uid(), 'manage_receiving_accounts'::text));
