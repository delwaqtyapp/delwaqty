-- Rollback for 670. The private bucket cashier-payment-proofs is deliberately left in
-- place: prod refuses DELETE on storage.buckets (42501, storage.protect_delete), and
-- re-applying 670 is idempotent. Empty the bucket by hand if the pictures must go.
DROP FUNCTION IF EXISTS public.cashier_payment_proof_set(uuid, text, text, numeric, text, text, uuid, text);
DROP FUNCTION IF EXISTS public.cashier_payment_proof_set(uuid, text, text, numeric, text, text, uuid, text, integer);

ALTER TABLE public.pos_sale_payments
  DROP CONSTRAINT IF EXISTS pos_sale_payments_proof_path,
  DROP CONSTRAINT IF EXISTS pos_sale_payments_proof_method,
  DROP CONSTRAINT IF EXISTS pos_sale_payments_transfer_ref_method,
  DROP CONSTRAINT IF EXISTS pos_sale_payments_transfer_ref_len;

DROP POLICY IF EXISTS cashier_payment_proofs_write_staff ON storage.objects;
DROP POLICY IF EXISTS cashier_payment_proofs_read_shop ON storage.objects;
DROP POLICY IF EXISTS cashier_payment_proofs_delete_owner ON storage.objects;
DROP POLICY IF EXISTS cashier_payment_proofs_update_owner ON storage.objects;
DROP POLICY IF EXISTS cashier_payment_proofs_write_owner ON storage.objects;

ALTER TABLE public.pos_sale_payments
  DROP COLUMN IF EXISTS proof_path,
  DROP COLUMN IF EXISTS transfer_ref;

-- The columns are gone, so the pinned table's surface changed back: re-pin it and prove
-- the function is gone and nothing drifts.
INSERT INTO public.cashier_policy_pins(table_name, pin)
SELECT t, public._cashier_policy_set_md5(t)
FROM unnest(ARRAY['pos_sale_payments']) AS t
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();

DO $post$
BEGIN
  IF to_regprocedure('public.cashier_payment_proof_set(uuid,text,text,numeric,text,text,uuid,text,integer)') IS NOT NULL
     OR to_regprocedure('public.cashier_payment_proof_set(uuid,text,text,numeric,text,text,uuid,text)') IS NOT NULL THEN
    RAISE EXCEPTION '670 rollback: the proof RPC is still there';
  END IF;
  IF EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift() AS d(x)) THEN
    RAISE EXCEPTION '670 rollback: a pinned table drifts after the re-pin';
  END IF;
END
$post$;
