-- Rollback for 809. Validation leaves no data behind: the only state it sets is
-- the constraint's convalidated flag, and un-validating it again would make the
-- chain claim less than it checked. The honest rollback is to drop the
-- constraint and re-add it exactly as 771 left it, NOT VALID.
ALTER TABLE public.orders DROP CONSTRAINT IF EXISTS orders_branch_id_fkey;
ALTER TABLE public.orders
  ADD CONSTRAINT orders_branch_id_fkey FOREIGN KEY (branch_id)
  REFERENCES public.branches(id) ON DELETE SET NULL NOT VALID;
