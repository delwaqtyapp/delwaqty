-- 670: the transfer reference and the customer's transfer picture, kept with the
-- invoice.
--
-- Owner decision (2026-12-03 17:53, voice): the InstaPay QR never prints. The QR
-- stays inside the cashier app for the customer screen; when a sale is paid by
-- InstaPay or Vodafone Cash the cashier records the transfer number, and may attach
-- the customer's transfer receipt picture, so the shop owner can see the proof. This
-- supersedes the print placement described in the 669 header.
--
-- Shape: two nullable columns on pos_sale_payments (the reference and the object path
-- of the picture), a private bucket cashier-payment-proofs with one folder per shop,
-- and one RPC the till calls once the sale has synced - the sale itself is never held
-- back by a picture upload, which keeps the fail-open rule (only the clock stops a
-- sale). The RPC only ever fills empty columns, so a retried call cannot overwrite
-- what the cashier already recorded.
--
-- Rollback note: the rollback drops the RPC, the constraints and the columns but
-- deliberately leaves the private bucket in place. Prod refuses DELETE on
-- storage.buckets (42501, storage.protect_delete), and re-applying this migration is
-- idempotent, so an empty bucket costs nothing.
--
-- Depends on 669 for _is_cashier_staff_of (the bucket read policy).
-- Idempotent. No top-level BEGIN/COMMIT.

DO $a0$
BEGIN
  IF to_regprocedure('public._cashier_actor(uuid,text,uuid,text,boolean)') IS NULL
     OR to_regprocedure('public._cashier_audit(public.cashier_actor_t,text,text,text,jsonb)') IS NULL
     OR to_regprocedure('public._is_cashier_staff_of(uuid)') IS NULL
     OR to_regclass('public.pos_sale_payments') IS NULL THEN
    RAISE EXCEPTION '670 precondition failed: 471/522/669/340 objects missing';
  END IF;
END
$a0$;

-- ─── 1. the two columns ──────────────────────────────────────────────────────
DO $a1$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'pos_sale_payments'
                    AND column_name = 'transfer_ref') THEN
    ALTER TABLE public.pos_sale_payments ADD COLUMN transfer_ref text;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'pos_sale_payments'
                    AND column_name = 'proof_path') THEN
    ALTER TABLE public.pos_sale_payments ADD COLUMN proof_path text;
  END IF;
END
$a1$;

DO $a2$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'pos_sale_payments_transfer_ref_len') THEN
    ALTER TABLE public.pos_sale_payments
      ADD CONSTRAINT pos_sale_payments_transfer_ref_len
      CHECK (transfer_ref IS NULL OR length(btrim(transfer_ref)) BETWEEN 6 AND 64);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'pos_sale_payments_transfer_ref_method') THEN
    -- Cash and card have no transfer number: only the two transfer methods carry one.
    ALTER TABLE public.pos_sale_payments
      ADD CONSTRAINT pos_sale_payments_transfer_ref_method
      CHECK (transfer_ref IS NULL OR method IN ('instapay','vodafone_cash'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'pos_sale_payments_proof_method') THEN
    ALTER TABLE public.pos_sale_payments
      ADD CONSTRAINT pos_sale_payments_proof_method
      CHECK (proof_path IS NULL OR method IN ('instapay','vodafone_cash'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'pos_sale_payments_proof_path') THEN
    ALTER TABLE public.pos_sale_payments
      ADD CONSTRAINT pos_sale_payments_proof_path
      CHECK (proof_path IS NULL OR (position('..' in proof_path) = 0 AND length(proof_path) BETWEEN 10 AND 200));
  END IF;
END
$a2$;

-- ─── 2. the pictures, in their own private bucket ────────────────────────────
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('cashier-payment-proofs', 'cashier-payment-proofs', false, 3145728,
        ARRAY['image/png','image/jpeg']::text[])
ON CONFLICT (id) DO UPDATE
  SET public = false, file_size_limit = 3145728,
      allowed_mime_types = ARRAY['image/png','image/jpeg']::text[];

DROP POLICY IF EXISTS cashier_payment_proofs_write_owner ON storage.objects;
CREATE POLICY cashier_payment_proofs_write_owner ON storage.objects
  AS PERMISSIVE FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'cashier-payment-proofs'
    AND public._is_merchant_owner_only(public._storage_uuid_segment(name, 1))
  );

DROP POLICY IF EXISTS cashier_payment_proofs_update_owner ON storage.objects;
CREATE POLICY cashier_payment_proofs_update_owner ON storage.objects
  AS PERMISSIVE FOR UPDATE TO authenticated
  USING (
    bucket_id = 'cashier-payment-proofs'
    AND public._is_merchant_owner_only(public._storage_uuid_segment(name, 1))
  )
  WITH CHECK (
    bucket_id = 'cashier-payment-proofs'
    AND public._is_merchant_owner_only(public._storage_uuid_segment(name, 1))
  );

DROP POLICY IF EXISTS cashier_payment_proofs_delete_owner ON storage.objects;
CREATE POLICY cashier_payment_proofs_delete_owner ON storage.objects
  AS PERMISSIVE FOR DELETE TO authenticated
  USING (
    bucket_id = 'cashier-payment-proofs'
    AND public._is_merchant_owner_only(public._storage_uuid_segment(name, 1))
  );

-- A cashier rings most sales, so a live staff member may attach the picture - INSERT
-- only, and only inside the shop's own folder. Staff can never replace or delete a
-- proof; the owner keeps every right on the bucket.
DROP POLICY IF EXISTS cashier_payment_proofs_write_staff ON storage.objects;
CREATE POLICY cashier_payment_proofs_write_staff ON storage.objects
  AS PERMISSIVE FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'cashier-payment-proofs'
    AND public._is_cashier_staff_of(public._storage_uuid_segment(name, 1))
    -- exactly <shop>/<op>/<name>.jpg|jpeg|png: no deeper folders, no other types
    AND name ~ '^[0-9a-f-]{36}/[A-Za-z0-9_-]{1,80}/[A-Za-z0-9_-]{1,40}\.(jpg|jpeg|png)$'
  );

-- The shop's own cashier actors read its proofs; nobody else does.
DROP POLICY IF EXISTS cashier_payment_proofs_read_shop ON storage.objects;
CREATE POLICY cashier_payment_proofs_read_shop ON storage.objects
  AS PERMISSIVE FOR SELECT TO authenticated
  USING (
    bucket_id = 'cashier-payment-proofs'
    AND (public._is_merchant_owner_only(public._storage_uuid_segment(name, 1))
         OR public._is_cashier_staff_of(public._storage_uuid_segment(name, 1)))
  );

-- ─── 3. the till records the reference and the picture ───────────────────────
CREATE OR REPLACE FUNCTION public.cashier_payment_proof_set(
  p_merchant_id uuid,
  p_op_id text,
  p_method text,
  p_amount numeric,
  p_transfer_ref text DEFAULT NULL,
  p_proof_path text DEFAULT NULL,
  p_device_id uuid DEFAULT NULL,
  p_device_secret text DEFAULT NULL,
  p_payment_index integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  a public.cashier_actor_t;
  v_op text := NULLIF(btrim(COALESCE(p_op_id, '')), '');
  v_ref text := NULLIF(btrim(COALESCE(p_transfer_ref, '')), '');
  v_path text := NULLIF(btrim(COALESCE(p_proof_path, '')), '');
  v_sale uuid;
  v_pay bigint;
BEGIN
  -- Selling a sale is the flag (471 catalog): an actor who may ring a sale may record
  -- how it was paid. The till's device is required too - this writes a money record.
  a := public._cashier_actor(p_merchant_id, 'can_sell', p_device_id, p_device_secret, true);
  IF a.actor_kind IS NULL THEN
    RAISE EXCEPTION 'NOT_ALLOWED' USING ERRCODE = '42501';
  END IF;

  IF v_op IS NULL OR p_amount IS NULL OR p_amount < 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'bad_request');
  END IF;
  IF p_method IS NULL OR p_method NOT IN ('instapay', 'vodafone_cash') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'method_not_transfer');
  END IF;
  IF v_ref IS NULL AND v_path IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'nothing_to_set');
  END IF;
  IF v_ref IS NOT NULL AND (length(v_ref) < 6 OR length(v_ref) > 64) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'bad_reference');
  END IF;
  -- The picture belongs to exactly this payment of exactly this sale:
  -- <merchant>/<op_id>/proof-<index>.<jpg|jpeg|png>. That ties it to the sale's own op id
  -- and kills squatting a path for some other sale.
  IF p_payment_index IS NULL OR p_payment_index < 0 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'bad_request');
  END IF;
  IF v_path IS NOT NULL AND (
       length(v_path) > 200
       OR left(v_path, length(p_merchant_id::text || '/' || v_op || '/proof-' || p_payment_index::text)) <>
          p_merchant_id::text || '/' || v_op || '/proof-' || p_payment_index::text
       OR substr(v_path, length(p_merchant_id::text || '/' || v_op || '/proof-' || p_payment_index::text) + 1)
          !~ '^\.(jpg|jpeg|png)$') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'bad_proof_path');
  END IF;

  SELECT s.id INTO v_sale
    FROM public.pos_sales s
   WHERE s.merchant_id = p_merchant_id
     AND s.idempotency_key = v_op
     AND s.status <> 'voided'
   ORDER BY s.created_at DESC
   LIMIT 1;
  IF v_sale IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'sale_not_found');
  END IF;

  -- Exactly one row: the payment at that place in the sale (payments are stored in the
  -- order the till sent them), and only when its method and amount agree. Two alike
  -- transfers on one sale are two rows, each with its own reference.
  UPDATE public.pos_sale_payments p
     SET transfer_ref = COALESCE(p.transfer_ref, v_ref),
         proof_path = COALESCE(p.proof_path, v_path)
   WHERE p.id = (SELECT x.id
                   FROM (SELECT q.id, q.method, q.amount,
                                row_number() OVER (ORDER BY q.id) AS rn
                           FROM public.pos_sale_payments q
                          WHERE q.sale_id = v_sale) x
                  WHERE x.rn = p_payment_index + 1
                    AND x.method = p_method
                    AND x.amount = p_amount)
  RETURNING p.id INTO v_pay;
  IF v_pay IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'payment_not_found');
  END IF;

  BEGIN
    PERFORM public._cashier_audit(a, 'payment.meta_set', 'pos_sale', v_sale::text,
      jsonb_build_object('op_id', v_op,
                         'method', p_method,
                         'has_reference', v_ref IS NOT NULL,
                         'has_proof', v_path IS NOT NULL));
  EXCEPTION WHEN OTHERS THEN
    NULL;   -- the record is the truth; a failed audit line must not undo it
  END;

  RETURN jsonb_build_object('ok', true, 'payment_id', v_pay,
                            'transfer_ref', v_ref, 'proof_path', v_path);
END
$f$;

REVOKE ALL ON FUNCTION public.cashier_payment_proof_set(uuid,text,text,numeric,text,text,uuid,text,integer)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_payment_proof_set(uuid,text,text,numeric,text,text,uuid,text,integer)
  TO authenticated;

-- New columns on pos_sale_payments change the 471 column-privilege surface of a pinned
-- table, so re-pin it deliberately (the 631 precedent) and prove nothing else drifts.
INSERT INTO public.cashier_policy_pins(table_name, pin)
SELECT t, public._cashier_policy_set_md5(t)
FROM unnest(ARRAY['pos_sale_payments']) AS t
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();

DO $post$
BEGIN
  IF EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift() AS d(x)) THEN
    RAISE EXCEPTION '670: a pinned table still drifts after the re-pin';
  END IF;
  IF to_regprocedure('public.cashier_payment_proof_set(uuid,text,text,numeric,text,text,uuid,text,integer)') IS NULL THEN
    RAISE EXCEPTION '670: the proof RPC is missing';
  END IF;
  IF has_function_privilege('anon', 'public.cashier_payment_proof_set(uuid,text,text,numeric,text,text,uuid,text,integer)', 'EXECUTE') THEN
    RAISE EXCEPTION '670: anon can execute the proof RPC';
  END IF;
END
$post$;
