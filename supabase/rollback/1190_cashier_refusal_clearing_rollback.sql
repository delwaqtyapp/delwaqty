-- Rollback for 1140: drop the refusal clearing table.
--
-- What it does NOT do: it does not touch pos_create_sale. 1140 adds no code path to
-- the sale; it records, for each refusal the sale already raises, what clears it. So
-- rolling back removes the list and leaves the refusals exactly as they were, which
-- is why this rollback has nothing to restore in place of a function body.
--
-- It also does not restore anything the table's absence changes for the app: a
-- client that reads cashier_refusal_clearing has to be able to survive its absence,
-- and that is the client's problem to state, not a migration's to paper over.

drop policy if exists cashier_refusal_clearing_read on public.cashier_refusal_clearing;
drop table if exists public.cashier_refusal_clearing;
