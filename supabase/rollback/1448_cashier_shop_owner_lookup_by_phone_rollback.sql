-- Rollback for 1448. The migration creates one function and changes nothing else, so removing it puts
-- the tree back where it was. Grants and the REVOKE go with the function.
--
-- What this does NOT undo: nothing needs undoing. 1448 writes no row, alters no table, and the POS change
-- that calls it fails closed without it - the lookup answers "function not found" and the create window
-- shows its refusal sentence rather than creating a shop with a guessed owner.

DROP FUNCTION IF EXISTS public.cashier_lookup_merchant_by_phone(text);
