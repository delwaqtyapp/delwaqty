-- 1352: one commission source. The rate the admin edits is the rate that is
-- deducted, shown and reported. Number claimed by the recorded procedure
-- (CONTRIBUTING "Migration numbers": highest on master + 1, skipping numbers
-- claimed by open PRs; assigned for real at merge time). Depends on 533, 590,
-- 749, 958 (declared in supabase/migrations/DEPENDENCIES.txt).
-- No top-level BEGIN/COMMIT (applier wraps). Re-runnable.
--
-- The split this closes, measured on master 06c2e17a (2026-12-11):
--   * Admin page writes commission_rules via set_commission_rate
--     (admin_commission_management_page.dart:143), the merchant sees that
--     rate (my_commission_rate, 590) and the revenue report lists those
--     rules (958) -- but the remittance deduction resolved its rate from a
--     second table, commission_rates (749 _resolve_commission_rate), seeded
--     once at a fixed 7/3 and never fed from commission_rules. Editing the
--     rate in the admin panel changed the display and not the deduction.
--   * A third writable copy lived in merchant_wallet_settings
--     (merchant_commission_pct / delivery_commission_pct, 533): no reader
--     has used it since 604/616, but owner_update_wallet_settings still
--     accepted writes to it.
--   * A missing rate failed loud in the deduction (749) but read as 0 in
--     my_commission_rate (590 COALESCE(v_rate, 0)) and was guessed as 3/7
--     in _commission_bucket_amount (958), whose driver bucket also keyed on
--     the 'provider' rule instead of 'driver', ignored is_active, and
--     counted only rows priced at the CURRENT rate -- so every commission
--     charged before a rate edit vanished from the buckets.
--   * Rates were rounded silently: commission_rules.rate and
--     commission_rates.rate_pct are numeric(5,2), set_commission_rate
--     inserted the unrounded value (the column rounded it) and audited the
--     pre-round value; owner_set_commission_rate rounded explicitly and
--     audited the pre-round value. The audit log therefore recorded a rate
--     nobody was ever charged.
--   * The empty-rules guard skipped a database with no commission_rules at
--     all, so on such a production database this migration would have
--     applied and then every settlement would have stopped with
--     COMMISSION_RATE_MISSING.
--
-- Owner rule: one rate, one source, edited in the admin panel; the server
-- computes; a missing rate stops with a clear error, never zero.
-- CEO decision 2026-12-11: the per-governorate rate feature stays, the
-- default is one rate, and this migration does not flatten governorate
-- rates. They move into commission_rules as entity_type='governorate',
-- entity_key='<account_type>:<governorate region id>'.
--
-- What this does
--   1. get_commission_rate gains the governorate level (account override >
--      governorate > service_category for non-merchants > account_type
--      default). The governorate comes from the new optional argument, or
--      from the account's own region (users.region_id, the same source
--      _merchant_region/_driver_region read), normalised to its governorate
--      ancestor. Every existing caller therefore resolves the same rate the
--      remittance deduction resolves. The 3-argument overload is dropped so
--      no caller can reach a governorate-blind copy.
--   2. _resolve_commission_rate reads commission_rules only, passing the
--      merchant's category exactly as my_commission_rate does (590 already
--      ignores merchant categories in get_commission_rate; passing the same
--      inputs makes display and deduction the same call, not two calls that
--      happen to agree today). No rule -> COMMISSION_RATE_MISSING <type>.
--   3. Existing commission_rates rows are reconciled, not dropped:
--      individual rows become per-account override rules keyed by account
--      type ('merchant:<uid>' / 'driver:<uid>': one person can be both, at
--      two rates, and a uid-only key silently dropped one of them -- the
--      security HOLD on this PR) and governorate
--      rows become governorate rules (same money, new home). A disagreement
--      with an existing rule, two shops of one owner at two rates, two
--      regions normalising to one governorate at two rates, a governorate
--      row whose region does not normalise, or a shop/service row (no
--      account mapping), an orphan individual row (no merchants/drivers
--      row behind it), or a pre-1352 uid-only account override whose owner
--      is both merchant and driver (or neither) aborts for a human; an
--      unambiguous uid-only override is re-keyed to its one account type.
--      Typed keys are canonical: readers build them from uuid::text
--      (lowercase), so a pre-existing active account/governorate key with
--      an uppercase uuid is lower-cased before the guards read it (two
--      case variants of one key abort as two instructions), the re-key
--      lower-cases a bare uppercase uid, and the setter canonicalises
--      before scope, lookup, insert and audit. An uppercase set therefore
--      stores the key the deduction and the display actually read.
--      Platform rows that differ from
--      the admin rule are reported by NOTICE -- the admin rule wins from
--      apply on, which is the fix itself.
--   4. An empty commission_rules table is seeded, not skipped: merchant and
--      driver defaults come from the commission_rates platform rows (the
--      rates actually being deducted, so no money changes), falling back to
--      the owner defaults 3/7 where a platform row is absent; provider 7
--      (the production/CI seed value). A PARTIAL table (rules exist but a
--      merchant or driver default is missing) still aborts: that is a
--      configured system with a hole, and a person decides.
--   5. set_commission_rate and owner_set_commission_rate refuse a rate with
--      more than two decimal places instead of rounding it silently
--      (RATE_PRECISION), so the stored rate, the deducted rate and the
--      audited rate are one number. set_commission_rate also accepts the
--      governorate entity type, validated to a real governorate region and
--      to the caller's write scope. Account and governorate keys are
--      canonicalised through uuid::text (lowercase) before the scope
--      check, the current-rule lookup, the insert and the audit, so
--      'merchant:<UPPERCASE-uid>' edits the rule the readers resolve
--      instead of storing an unread twin. owner_set_* keep their surface
--      and owner gate and write commission_rules; shop/service return INVALID
--      (no caller ever used them).
--   6. my_commission_rate raises COMMISSION_RATE_MISSING when the caller is
--      a merchant/driver and no rule resolves, instead of returning 0, and
--      is_custom now also reports a governorate rate. The client provider
--      already turns an RPC error into "no number shown", so no screen
--      invents a rate. Not-that-account-type still returns rate NULL.
--   7. _commission_bucket_amount classifies by what the row IS
--      (reference_type: order/pos_sale = merchant leg, order_driver/ride =
--      driver leg), not by the rate it was priced at, so commissions
--      charged before a rate edit stay in the report. It no longer reads
--      the current rule at all: historical money does not disappear or
--      refuse because today's rule changed or was removed. Rows of any
--      other reference_type stay in total_commission and in neither bucket,
--      as before.
--   8. owner_update_wallet_settings no longer accepts the two commission
--      percentages (UNKNOWN_KEY), and owner_get_wallet_settings no longer
--      presents them. The columns stay for rollback/history; nothing reads
--      them.
--   9. commission_rates stays in place, commented retired; no writer
--      remains. Rollback restores the pre-unification bodies verbatim
--      (590/749/958/533) and deactivates the converted and seeded rules.
--
-- Settlement safety: deduction paths, bases, ledger idempotency and lock
-- order are untouched; only the rate lookup changes table. Past deductions
-- keep their stored rate/amount. A rate edited in the admin panel applies
-- to deductions after its effective date, exactly as the other settlement
-- paths (595/616) already behave.

-- ── 0a. canonicalise pre-existing typed keys ─────────────────────────────
-- Readers build account/governorate keys from uuid::text, which is
-- lowercase, and entity_key is text, so '=' is case-sensitive: an active
-- rule stored as 'merchant:<UPPERCASE-uid>' (or a bare uppercase uid, or
-- an uppercase governorate id) is never read -- the edited rate silently
-- is not the deducted rate. Lower-case every active account/governorate
-- key that is a bare uuid or a typed uuid BEFORE the guards below compare
-- keys, so no guard, conversion or postcheck can be evaded by case. Two
-- active case variants of one key are two instructions for one leg:
-- refuse rather than pick. Inactive rows are history and stay untouched.
DO $canon$
BEGIN
  IF EXISTS (
    SELECT 1
      FROM public.commission_rules a
      JOIN public.commission_rules b
        ON b.entity_type = a.entity_type AND b.is_active
       AND lower(b.entity_key) = lower(a.entity_key)
       AND b.entity_key <> a.entity_key
     WHERE a.entity_type IN ('account', 'governorate') AND a.is_active
  ) THEN
    RAISE EXCEPTION '1352: two active commission rules differ only by key case; reconcile by hand before unifying';
  END IF;
  -- An active governorate rule whose key is not a typed uuid can never be
  -- read (the governorate entity type is new in 1352, so such a row was
  -- written outside the RPCs); refuse instead of leaving it dormant
  -- beside the canonical rule the conversion inserts.
  IF EXISTS (SELECT 1 FROM public.commission_rules r
              WHERE r.entity_type = 'governorate' AND r.is_active
                AND r.entity_key !~ '^(merchant|driver):[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$') THEN
    RAISE EXCEPTION '1352: an active governorate commission rule has a non-typed key; reconcile by hand before unifying';
  END IF;
  UPDATE public.commission_rules r
     SET entity_key = lower(r.entity_key), updated_at = now()
   WHERE r.entity_type IN ('account', 'governorate') AND r.is_active
     AND r.entity_key <> lower(r.entity_key)
     AND (r.entity_key ~ '^(merchant|driver):[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
          OR r.entity_key ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');
END $canon$;

-- ── 0. guards: refuse to guess where the two sources disagree in a way
--       this migration cannot represent ────────────────────────────────────
DO $guard$
DECLARE
  v_n integer;
BEGIN
  -- Individual/governorate rows for entity types with no account mapping
  -- cannot convert.
  IF EXISTS (SELECT 1 FROM public.commission_rates
              WHERE scope IN ('individual', 'governorate')
                AND entity_type NOT IN ('merchant', 'driver')) THEN
    RAISE EXCEPTION '1352: commission_rates rows exist for a non merchant/driver entity type; decide before unifying';
  END IF;

  -- A governorate row whose region does not normalise to a governorate
  -- (deleted region, country root, cycle) has no key to convert to.
  IF EXISTS (SELECT 1 FROM public.commission_rates cr
              WHERE cr.scope = 'governorate'
                AND public._region_governorate_id(cr.entity_id) IS NULL) THEN
    RAISE EXCEPTION '1352: a governorate commission_rates row does not resolve to a governorate region; reconcile by hand before unifying';
  END IF;

  -- Two rows normalising to one governorate at two rates (e.g. a city row
  -- and its governorate row) cannot become one governorate rule.
  IF EXISTS (
    SELECT 1 FROM public.commission_rates cr
     WHERE cr.scope = 'governorate'
     GROUP BY cr.entity_type, public._region_governorate_id(cr.entity_id)
    HAVING count(DISTINCT cr.rate_pct) > 1
  ) THEN
    RAISE EXCEPTION '1352: commission_rates rows normalising to one governorate disagree on the rate; reconcile by hand before unifying';
  END IF;

  -- A governorate rate that disagrees with an existing governorate rule is
  -- two instructions for one governorate: refuse, do not pick.
  IF EXISTS (
    SELECT 1
      FROM public.commission_rates cr
      JOIN public.commission_rules r
        ON r.entity_type = 'governorate'
       AND r.entity_key = cr.entity_type || ':' || public._region_governorate_id(cr.entity_id)::text
       AND r.is_active AND r.effective_from <= CURRENT_DATE
       AND (r.effective_to IS NULL OR r.effective_to >= CURRENT_DATE)
     WHERE cr.scope = 'governorate' AND r.rate IS DISTINCT FROM cr.rate_pct
  ) THEN
    RAISE EXCEPTION '1352: a governorate commission_rates rate disagrees with an existing governorate rule; reconcile by hand before unifying';
  END IF;

  -- An individual rate whose owner already has an account override at a
  -- different rate is two instructions for one account: refuse, do not pick.
  IF EXISTS (
    SELECT 1
      FROM public.commission_rates cr
      JOIN public.merchants m ON cr.entity_type = 'merchant' AND m.id = cr.entity_id
      JOIN public.commission_rules r
        ON r.entity_type = 'account' AND r.entity_key IN ('merchant:' || m.owner_user_id::text, m.owner_user_id::text)
       AND r.is_active AND r.effective_from <= CURRENT_DATE
       AND (r.effective_to IS NULL OR r.effective_to >= CURRENT_DATE)
     WHERE cr.scope = 'individual' AND r.rate IS DISTINCT FROM cr.rate_pct
  ) OR EXISTS (
    SELECT 1
      FROM public.commission_rates cr
      JOIN public.drivers d ON cr.entity_type = 'driver' AND d.id = cr.entity_id
      JOIN public.commission_rules r
        ON r.entity_type = 'account' AND r.entity_key IN ('driver:' || d.user_id::text, d.user_id::text)
       AND r.is_active AND r.effective_from <= CURRENT_DATE
       AND (r.effective_to IS NULL OR r.effective_to >= CURRENT_DATE)
     WHERE cr.scope = 'individual' AND r.rate IS DISTINCT FROM cr.rate_pct
  ) THEN
    RAISE EXCEPTION '1352: an individual commission_rates rate disagrees with an existing account override rule; reconcile by hand before unifying';
  END IF;

  -- Two shops of one owner at two individual rates cannot become one
  -- per-account override. Refuse rather than average or pick.
  IF EXISTS (
    SELECT 1
      FROM public.commission_rates cr
      JOIN public.merchants m ON cr.entity_type = 'merchant' AND m.id = cr.entity_id
     WHERE cr.scope = 'individual'
     GROUP BY m.owner_user_id
    HAVING count(DISTINCT cr.rate_pct) > 1
  ) THEN
    RAISE EXCEPTION '1352: one merchant owner has shops at different individual commission rates; reconcile by hand before unifying';
  END IF;

  -- An orphan individual row (entity_id with no merchants/drivers row
  -- behind it, or no entity_id at all) would fall out of the conversion
  -- JOINs and its rate would silently stop being deducted. Refuse.
  IF EXISTS (
    SELECT 1 FROM public.commission_rates cr
     WHERE cr.scope = 'individual'
       AND ((cr.entity_type = 'merchant'
             AND NOT EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = cr.entity_id))
         OR (cr.entity_type = 'driver'
             AND NOT EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = cr.entity_id)))
  ) THEN
    RAISE EXCEPTION '1352: an individual commission_rates row has no merchant/driver behind it; reconcile by hand before unifying';
  END IF;

  -- Two driver rows of one user at two individual rates cannot become one
  -- driver override (the merchant twin of this guard is above).
  IF EXISTS (
    SELECT 1
      FROM public.commission_rates cr
      JOIN public.drivers d ON cr.entity_type = 'driver' AND d.id = cr.entity_id
     WHERE cr.scope = 'individual'
     GROUP BY d.user_id
    HAVING count(DISTINCT cr.rate_pct) > 1
  ) THEN
    RAISE EXCEPTION '1352: one driver user has driver rows at different individual commission rates; reconcile by hand before unifying';
  END IF;

  -- A pre-1352 account override keyed by uid alone carries no account
  -- type. Section 1c re-keys it when its owner is exactly one of merchant
  -- owner / driver; both or neither is ambiguous (which leg was it for?)
  -- and a key that is neither a uid nor a typed key cannot be read at
  -- all. Refuse rather than guess which leg keeps the rate.
  IF EXISTS (
    SELECT 1 FROM public.commission_rules r
     WHERE r.entity_type = 'account' AND r.is_active
       AND r.entity_key !~ '^(merchant|driver):[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
       AND (r.entity_key !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
            OR (EXISTS (SELECT 1 FROM public.merchants m WHERE m.owner_user_id = r.entity_key::uuid)
                = EXISTS (SELECT 1 FROM public.drivers d WHERE d.user_id = r.entity_key::uuid)))
  ) THEN
    RAISE EXCEPTION '1352: a uid-only account override belongs to a user who is both merchant and driver, or neither; re-key it by hand before unifying';
  END IF;

  -- A uid-only override next to a typed override for the same leg is two
  -- instructions for one leg; the re-key in section 1c must not merge them.
  IF EXISTS (
    SELECT 1 FROM public.commission_rules bare
      JOIN public.commission_rules typed
        ON typed.entity_type = 'account' AND typed.is_active
       AND typed.entity_key IN ('merchant:' || bare.entity_key,
                                'driver:' || bare.entity_key)
     WHERE bare.entity_type = 'account' AND bare.is_active
       AND bare.entity_key ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
  ) THEN
    RAISE EXCEPTION '1352: a uid-only account override sits next to a typed override for the same user; reconcile by hand before unifying';
  END IF;

  -- Fail-loud deduction needs both account_type defaults wherever rules
  -- exist at all. A partial table aborts for a person; a completely empty
  -- table is seeded in section 1 instead of being skipped into a
  -- settlement stop.
  IF EXISTS (SELECT 1 FROM public.commission_rules) AND (
       NOT EXISTS (SELECT 1 FROM public.commission_rules
                    WHERE entity_type = 'account_type' AND entity_key = 'merchant'
                      AND is_active AND effective_from <= CURRENT_DATE
                      AND (effective_to IS NULL OR effective_to >= CURRENT_DATE))
    OR NOT EXISTS (SELECT 1 FROM public.commission_rules
                    WHERE entity_type = 'account_type' AND entity_key = 'driver'
                      AND is_active AND effective_from <= CURRENT_DATE
                      AND (effective_to IS NULL OR effective_to >= CURRENT_DATE))) THEN
    RAISE EXCEPTION '1352: no active merchant or driver account_type commission rule; set both in the admin panel before unifying';
  END IF;
END $guard$;

-- Report, do not hide, where the retired platform seed disagreed with the
-- admin-edited rule: from here on the rule is what gets deducted.
DO $report$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT cr.entity_type, cr.rate_pct AS deducted_rate, rule.rate AS admin_rate
      FROM public.commission_rates cr
      LEFT JOIN LATERAL (
        SELECT c.rate FROM public.commission_rules c
         WHERE c.entity_type = 'account_type' AND c.entity_key = cr.entity_type
           AND c.is_active AND c.effective_from <= CURRENT_DATE
           AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE)
         ORDER BY c.effective_from DESC, c.created_at DESC LIMIT 1
      ) rule ON true
     WHERE cr.scope = 'platform' AND cr.entity_type IN ('merchant', 'driver')
       AND rule.rate IS NOT NULL AND rule.rate IS DISTINCT FROM cr.rate_pct
  LOOP
    RAISE NOTICE '1352: % commission was deducted at % (commission_rates) while the admin rule says %; the admin rule applies from now on',
      r.entity_type, r.deducted_rate, r.admin_rate;
  END LOOP;
END $report$;

-- ── 1. an empty rules table is seeded from the rates actually deducted ───
DO $seed$
DECLARE
  v_merchant numeric;
  v_driver numeric;
BEGIN
  IF EXISTS (SELECT 1 FROM public.commission_rules) THEN
    RETURN;
  END IF;
  SELECT rate_pct INTO v_merchant FROM public.commission_rates
   WHERE scope = 'platform' AND entity_type = 'merchant' AND entity_id IS NULL;
  SELECT rate_pct INTO v_driver FROM public.commission_rates
   WHERE scope = 'platform' AND entity_type = 'driver' AND entity_id IS NULL;
  INSERT INTO public.commission_rules
    (entity_type, entity_key, rate, currency, effective_from, effective_to,
     is_active, description)
  VALUES
    ('account_type', 'merchant', COALESCE(v_merchant, 3), 'EGP', CURRENT_DATE, NULL,
     true, '[1352] seeded default: commission_rules was empty'),
    ('account_type', 'driver', COALESCE(v_driver, 7), 'EGP', CURRENT_DATE, NULL,
     true, '[1352] seeded default: commission_rules was empty'),
    ('account_type', 'provider', 7, 'EGP', CURRENT_DATE, NULL,
     true, '[1352] seeded default: commission_rules was empty');
  RAISE NOTICE '1352: commission_rules was empty; seeded merchant %, driver %, provider 7 so settlement does not stop',
    COALESCE(v_merchant, 3), COALESCE(v_driver, 7);
END $seed$;

-- ── 1b. the governorate entity type joins the check ──────────────────────
-- commission_rules_entity_type_check admits account / account_type /
-- service_type / service_category. Governorate rules are a fifth type;
-- without this the conversion below and every governorate edit refuse.
ALTER TABLE public.commission_rules
  DROP CONSTRAINT IF EXISTS commission_rules_entity_type_check;
ALTER TABLE public.commission_rules
  ADD CONSTRAINT commission_rules_entity_type_check
  CHECK (entity_type = ANY (ARRAY['account'::text, 'account_type'::text,
                                  'service_type'::text, 'service_category'::text,
                                  'governorate'::text]));

-- ── 1c. uid-only account overrides are re-keyed by account type ──────────
-- The guard above proved every active uid-only override belongs to exactly
-- one leg. Re-key it to that leg, marked so rollback can restore the old
-- key (canonicalised through uuid::text, so a bare uppercase uid re-keys
-- to the lowercase key the readers build, and rollback restores that
-- readable lowercase uid); the other leg of the same person is then free
-- to carry its own rate instead of inheriting this one.
UPDATE public.commission_rules r
   SET entity_key = (CASE WHEN EXISTS (SELECT 1 FROM public.merchants m
                                        WHERE m.owner_user_id = r.entity_key::uuid)
                          THEN 'merchant:' ELSE 'driver:' END) || r.entity_key::uuid::text,
       description = '[1352] typed legacy account override; ' || COALESCE(r.description, ''),
       updated_at = now()
 WHERE r.entity_type = 'account' AND r.is_active
   AND r.entity_key ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$';

-- ── 2. individual and governorate rates become rules (same money) ────────
-- The override key carries the account type: a person who is both a
-- merchant owner and a driver keeps both individual rates, one per leg.
INSERT INTO public.commission_rules
  (entity_type, entity_key, rate, currency, effective_from, effective_to,
   is_active, description, created_by, approved_by)
SELECT DISTINCT ON (m.owner_user_id) 'account', 'merchant:' || m.owner_user_id::text, cr.rate_pct, 'EGP', CURRENT_DATE, NULL,
       true, '[1352] converted from commission_rates individual rate', cr.set_by, cr.set_by
  FROM public.commission_rates cr
  JOIN public.merchants m ON cr.entity_type = 'merchant' AND m.id = cr.entity_id
 WHERE cr.scope = 'individual'
   AND NOT EXISTS (SELECT 1 FROM public.commission_rules r
                    WHERE r.entity_type = 'account'
                      AND r.entity_key = 'merchant:' || m.owner_user_id::text
                      AND r.is_active AND r.effective_from <= CURRENT_DATE
                      AND (r.effective_to IS NULL OR r.effective_to >= CURRENT_DATE));

INSERT INTO public.commission_rules
  (entity_type, entity_key, rate, currency, effective_from, effective_to,
   is_active, description, created_by, approved_by)
SELECT DISTINCT ON (d.user_id) 'account', 'driver:' || d.user_id::text, cr.rate_pct, 'EGP', CURRENT_DATE, NULL,
       true, '[1352] converted from commission_rates individual rate', cr.set_by, cr.set_by
  FROM public.commission_rates cr
  JOIN public.drivers d ON cr.entity_type = 'driver' AND d.id = cr.entity_id
 WHERE cr.scope = 'individual'
   AND NOT EXISTS (SELECT 1 FROM public.commission_rules r
                    WHERE r.entity_type = 'account'
                      AND r.entity_key = 'driver:' || d.user_id::text
                      AND r.is_active AND r.effective_from <= CURRENT_DATE
                      AND (r.effective_to IS NULL OR r.effective_to >= CURRENT_DATE));

INSERT INTO public.commission_rules
  (entity_type, entity_key, rate, currency, effective_from, effective_to,
   is_active, description, created_by, approved_by)
SELECT DISTINCT ON (cr.entity_type, public._region_governorate_id(cr.entity_id))
       'governorate',
       cr.entity_type || ':' || public._region_governorate_id(cr.entity_id)::text,
       cr.rate_pct, 'EGP', CURRENT_DATE, NULL,
       true, '[1352] converted from commission_rates governorate rate', cr.set_by, cr.set_by
  FROM public.commission_rates cr
 WHERE cr.scope = 'governorate'
   AND NOT EXISTS (SELECT 1 FROM public.commission_rules r
                    WHERE r.entity_type = 'governorate'
                      AND r.entity_key = cr.entity_type || ':' || public._region_governorate_id(cr.entity_id)::text
                      AND r.is_active AND r.effective_from <= CURRENT_DATE
                      AND (r.effective_to IS NULL OR r.effective_to >= CURRENT_DATE));

-- ── 3. the one lookup learns the governorate level ───────────────────────
-- Body is 590's, with the governorate level between the account override
-- and the service category, and an optional explicit region argument. The
-- 3-argument overload is dropped first: leaving it would leave a
-- governorate-blind copy of the one lookup for a caller to reach.
DROP FUNCTION IF EXISTS public.get_commission_rate(text, text, uuid);
CREATE OR REPLACE FUNCTION public.get_commission_rate(p_account_type text, p_service_category text DEFAULT NULL::text, p_user_id uuid DEFAULT NULL::uuid, p_region_id uuid DEFAULT NULL::uuid)
 RETURNS numeric
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_rate numeric;
  v_governorate uuid;
BEGIN
  -- 4. specific account override (highest specificity), keyed by account
  -- type so one person's merchant rate is never read for their driver leg
  -- or the reverse. The uid-only key is read only as a legacy fallback:
  -- 1352 re-keys or refuses every active one at apply and the setter
  -- refuses to write a new one, so it can only be a row inserted outside
  -- the RPCs.
  IF p_user_id IS NOT NULL THEN
    SELECT c.rate INTO v_rate
      FROM public.commission_rules c
     WHERE c.entity_type = 'account'
       AND c.entity_key IN (p_account_type || ':' || p_user_id::text,
                            p_user_id::text)
       AND c.is_active
       AND c.effective_from <= CURRENT_DATE
       AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE)
     ORDER BY (c.entity_key = p_user_id::text),
              c.effective_from DESC, c.created_at DESC
     LIMIT 1;
    IF v_rate IS NOT NULL THEN
      RETURN v_rate;
    END IF;
  END IF;

  -- 3. governorate rate (1352): the explicit region when the caller passes
  -- one (the remittance deduction passes _merchant_region/_driver_region),
  -- else the account's own region -- the same users.region_id those
  -- resolvers read, so display and the other settlement paths resolve the
  -- governorate the deduction resolves. Normalised to the governorate
  -- ancestor, exactly as the retired commission_rates lookup did.
  v_governorate := public._region_governorate_id(COALESCE(p_region_id,
    (SELECT u.region_id FROM public.users u WHERE u.id = p_user_id)));
  IF v_governorate IS NOT NULL AND p_account_type IN ('merchant', 'driver') THEN
    SELECT c.rate INTO v_rate
      FROM public.commission_rules c
     WHERE c.entity_type = 'governorate'
       AND c.entity_key = p_account_type || ':' || v_governorate::text
       AND c.is_active
       AND c.effective_from <= CURRENT_DATE
       AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE)
     ORDER BY c.effective_from DESC, c.created_at DESC
     LIMIT 1;
    IF v_rate IS NOT NULL THEN
      RETURN v_rate;
    END IF;
  END IF;

  -- 2. service_category (590: not for merchants; one merchant rate wins, account override still first)
  IF p_service_category IS NOT NULL AND COALESCE(p_account_type, '') <> 'merchant' THEN
    SELECT c.rate INTO v_rate
      FROM public.commission_rules c
     WHERE c.entity_type = 'service_category'
       AND c.entity_key = p_service_category
       AND c.is_active
       AND c.effective_from <= CURRENT_DATE
       AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE)
     ORDER BY c.effective_from DESC, c.created_at DESC
     LIMIT 1;
    IF v_rate IS NOT NULL THEN
      RETURN v_rate;
    END IF;
  END IF;

  -- 1. account_type default
  SELECT c.rate INTO v_rate
    FROM public.commission_rules c
   WHERE c.entity_type = 'account_type'
     AND c.entity_key = COALESCE(p_account_type, 'customer')
     AND c.is_active
     AND c.effective_from <= CURRENT_DATE
     AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE)
   ORDER BY c.effective_from DESC, c.created_at DESC
   LIMIT 1;
  RETURN v_rate;
END;
$function$;
-- 561 revoked EXECUTE from anon/authenticated (the lookup can read another
-- account's override); the drop above must not reopen it.
REVOKE ALL ON FUNCTION public.get_commission_rate(text, text, uuid, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_commission_rate(text, text, uuid, uuid) TO service_role;

-- ── 4. the admin edit RPC refuses silent rounding, accepts governorate ───
-- Body is 590's, with two changes: a rate with more than two decimal
-- places is refused (RATE_PRECISION) instead of being rounded by the
-- numeric(5,2) column while the audit logged the pre-round value, and the
-- governorate entity type is accepted, validated to a real governorate
-- region inside the caller's write scope.
CREATE OR REPLACE FUNCTION public.set_commission_rate(p_entity_type text, p_entity_key text, p_rate numeric, p_effective_from date DEFAULT CURRENT_DATE, p_description text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_entity_key text := p_entity_key;
  v_new_id uuid;
  v_cur_id uuid;
  v_cur_from date;
  v_cur_rate numeric;
  v_region uuid;
  v_from date;
  v_account_uid uuid;
BEGIN
  IF NOT public.has_permission('PLATFORM_REVENUE', NULL) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_entity_type NOT IN ('account', 'account_type', 'service_category', 'governorate') THEN
    RAISE EXCEPTION 'Invalid entity type';
  END IF;
  IF p_entity_key IS NULL OR btrim(p_entity_key) = '' THEN
    RAISE EXCEPTION 'Entity key is required';
  END IF;
  IF p_rate IS NULL OR p_rate < 0 OR p_rate > 50 THEN
    RAISE EXCEPTION 'Rate must be between 0 and 50';
  END IF;
  IF p_rate <> round(p_rate, 2) THEN
    RAISE EXCEPTION 'RATE_PRECISION: rate must have at most two decimal places';
  END IF;
  IF p_entity_type = 'account_type' AND p_entity_key NOT IN ('merchant', 'driver', 'provider', 'customer', 'admin') THEN
    RAISE EXCEPTION 'Invalid account type';
  END IF;
  IF p_entity_type = 'service_category' AND p_entity_key = ANY(ARRAY['accessories','advertising','bakery','butcher','cafe','carwash','clothing','dairy','electronics','fashion','fitness','flowers','food','fruits','furniture','gas','general','grocery','home','juice_shop','marketplace','meat','mobile','other','perfumes','petShop','restaurant','seafood','shoes','spices','supermarket','sweets','vegetables']::text[]) THEN
    RAISE EXCEPTION 'Merchant rates are set on the merchant account type';
  END IF;
  IF p_entity_type = 'governorate' THEN
    IF p_entity_key !~ '^(merchant|driver):[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' THEN
      RAISE EXCEPTION 'Invalid governorate key';
    END IF;
    v_region := split_part(p_entity_key, ':', 2)::uuid;
    -- Canonical key before scope/lookup/insert/audit: uuid::text is
    -- lowercase and every reader builds the key that way, so an uppercase
    -- governorate id must not store an unread twin of the rule.
    v_entity_key := split_part(p_entity_key, ':', 1) || ':' || v_region::text;
    IF public._region_governorate_id(v_region) IS DISTINCT FROM v_region THEN
      RAISE EXCEPTION 'Governorate region required';
    END IF;
    IF NOT public._admin_write_scope(v_region) THEN
      RAISE EXCEPTION 'Outside authorized region';
    END IF;
  END IF;

  -- A per-account override is keyed by account type ('merchant:<uid>' /
  -- 'driver:<uid>'): a uid-only key cannot say which leg it prices, and
  -- writing one over the other leg's rate is the silent loss this
  -- migration closes. Refuse it by name.
  IF p_entity_type = 'account' THEN
    IF p_entity_key !~ '^(merchant|driver):[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' THEN
      RAISE EXCEPTION 'Invalid account key: use merchant:<uid> or driver:<uid>';
    END IF;
    v_account_uid := split_part(p_entity_key, ':', 2)::uuid;
    -- Canonical key before scope/lookup/insert/audit, as for governorate:
    -- 'merchant:<UPPERCASE-uid>' edits the rule uuid::text readers resolve.
    v_entity_key := split_part(p_entity_key, ':', 1) || ':' || v_account_uid::text;
  END IF;

  -- Regional scope: a per-account override must target a member whose region resolves (merchant store
  -- location, else member region preference, else users.region_id) and lies in the caller's write
  -- scope. A region-scoped admin is refused when the region cannot be resolved; owner and country
  -- admins pass (_admin_write_scope). Global rules are platform-wide.
  IF p_entity_type = 'account' THEN
    v_region := COALESCE(
      (SELECT public._merchant_region_id(m.id) FROM public.merchants m
        WHERE m.owner_user_id = v_account_uid ORDER BY m.created_at LIMIT 1),
      public._member_region_id(v_account_uid),
      (SELECT u.region_id FROM public.users u WHERE u.id = v_account_uid));
    IF NOT public._admin_write_scope(v_region) THEN
      RAISE EXCEPTION 'Outside authorized region';
    END IF;
  END IF;

  v_from := COALESCE(p_effective_from, CURRENT_DATE);
  IF v_from < CURRENT_DATE THEN
    RAISE EXCEPTION 'Effective date cannot be in the past';
  END IF;

  -- the rule in force today for this entity
  SELECT c.id, c.effective_from, c.rate INTO v_cur_id, v_cur_from, v_cur_rate
    FROM public.commission_rules c
   WHERE c.entity_type = p_entity_type AND c.entity_key = v_entity_key
     AND c.is_active AND c.effective_from <= CURRENT_DATE
     AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE)
   ORDER BY c.effective_from DESC, c.created_at DESC
   LIMIT 1;

  -- a pending future change for this entity is replaced by this one
  UPDATE public.commission_rules
     SET is_active = false, updated_at = now()
   WHERE entity_type = p_entity_type AND entity_key = v_entity_key
     AND is_active AND effective_from > CURRENT_DATE;

  IF v_cur_id IS NOT NULL THEN
    IF v_cur_from >= v_from THEN
      -- same-day edit of a rule that started today: replace it
      UPDATE public.commission_rules
         SET is_active = false, updated_at = now()
       WHERE id = v_cur_id;
    ELSE
      -- the current rule stays active up to the day before the new one starts
      UPDATE public.commission_rules
         SET effective_to = v_from - 1, updated_at = now()
       WHERE id = v_cur_id;
    END IF;
  END IF;

  INSERT INTO public.commission_rules
    (entity_type, entity_key, rate, currency, effective_from, effective_to,
     is_active, description, created_by, approved_by)
  VALUES (p_entity_type, v_entity_key, p_rate, 'EGP', v_from, NULL,
          true, p_description, auth.uid(), auth.uid())
  RETURNING id INTO v_new_id;

  PERFORM public.write_audit(
    'COMMISSION_RATE_CHANGED', 'commission_rules', v_new_id::text,
    jsonb_build_object('entity_type', p_entity_type,
                       'entity_key', v_entity_key,
                       'old_rate', v_cur_rate,
                       'rate', p_rate,
                       'effective_from', v_from,
                       'description', p_description));
  RETURN v_new_id;
END;
$function$;
REVOKE ALL ON FUNCTION public.set_commission_rate(text, text, numeric, date, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_commission_rate(text, text, numeric, date, text) TO authenticated, service_role;

-- ── 5. the deduction lookup reads the one source ──────────────────────────
-- Same signature and callers (749 poster and friends pass merchants.id /
-- drivers.id and a region). The merchant's category is passed exactly as
-- my_commission_rate passes it, and the region is passed through, so the
-- deduction, the display and the other settlement paths are one call.
CREATE OR REPLACE FUNCTION public._resolve_commission_rate(p_entity_type text, p_entity_id uuid, p_governorate_id uuid)
 RETURNS numeric LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid;
  v_cat text;
  v_rate numeric;
BEGIN
  IF p_entity_type NOT IN ('merchant', 'driver') THEN
    RAISE EXCEPTION 'COMMISSION_RATE_MISSING % (unsupported entity type)', p_entity_type;
  END IF;
  IF p_entity_id IS NOT NULL THEN
    IF p_entity_type = 'merchant' THEN
      SELECT m.owner_user_id, m.type INTO v_uid, v_cat
        FROM public.merchants m WHERE m.id = p_entity_id;
    ELSE
      SELECT d.user_id INTO v_uid FROM public.drivers d WHERE d.id = p_entity_id;
    END IF;
  END IF;
  v_rate := public.get_commission_rate(p_entity_type, v_cat, v_uid, p_governorate_id);
  IF v_rate IS NULL THEN
    RAISE EXCEPTION 'COMMISSION_RATE_MISSING %', p_entity_type;
  END IF;
  RETURN v_rate;
END;
$function$;
REVOKE ALL ON FUNCTION public._resolve_commission_rate(text, uuid, uuid) FROM PUBLIC, anon, authenticated;

-- ── 6. the owner setters write the one source ─────────────────────────────
CREATE OR REPLACE FUNCTION public.owner_set_commission_rate(p_scope text, p_entity_type text, p_entity_id uuid, p_rate_pct numeric, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid;
  v_governorate uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_scope NOT IN ('platform', 'governorate', 'individual')
     OR p_entity_type NOT IN ('driver', 'merchant')
     OR p_rate_pct IS NULL OR p_rate_pct NOT BETWEEN 0 AND 50 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID');
  END IF;
  IF p_rate_pct <> round(p_rate_pct, 2) THEN
    -- Refused, never rounded: the stored rate and the audited rate must be
    -- the rate that was asked for.
    RETURN jsonb_build_object('ok', false, 'code', 'RATE_PRECISION');
  END IF;
  IF p_scope = 'platform' AND p_entity_id IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PLATFORM_ENTITY_MUST_BE_NULL');
  END IF;
  IF p_scope IN ('governorate', 'individual') AND p_entity_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ENTITY_REQUIRED');
  END IF;
  IF p_scope = 'platform' THEN
    PERFORM public.set_commission_rate('account_type', p_entity_type,
                                       p_rate_pct, CURRENT_DATE, p_reason);
  ELSIF p_scope = 'governorate' THEN
    IF NOT EXISTS (SELECT 1 FROM public.regions WHERE id = p_entity_id) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NO_REGION');
    END IF;
    -- Canonical key: the governorate ancestor, as the retired lookup
    -- normalised on read. A city/district id therefore sets its governorate.
    v_governorate := public._region_governorate_id(p_entity_id);
    IF v_governorate IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NO_REGION');
    END IF;
    PERFORM public.set_commission_rate('governorate',
                                       p_entity_type || ':' || v_governorate::text,
                                       p_rate_pct, CURRENT_DATE, p_reason);
  ELSE
    IF p_entity_type = 'merchant' THEN
      SELECT m.owner_user_id INTO v_uid FROM public.merchants m WHERE m.id = p_entity_id;
    ELSE
      SELECT d.user_id INTO v_uid FROM public.drivers d WHERE d.id = p_entity_id;
    END IF;
    IF v_uid IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
    END IF;
    PERFORM public.set_commission_rate('account', p_entity_type || ':' || v_uid::text,
                                       p_rate_pct, CURRENT_DATE, p_reason);
  END IF;
  PERFORM public.write_audit('COMMISSION_RATE_SET', 'commission_rules', COALESCE(p_entity_id::text, p_entity_type),
    jsonb_build_object('scope', p_scope, 'entity_type', p_entity_type, 'rate_pct', p_rate_pct));
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- ── 7. the displayed rate fails loud instead of reading as zero ───────────
-- Body is 590's, with COALESCE(v_rate, 0) replaced by the same refusal the
-- deduction raises, and is_custom covering a governorate rate as well as a
-- per-account override. Not-a-merchant/driver still returns rate NULL:
-- that is identity, not a missing rate.
CREATE OR REPLACE FUNCTION public.my_commission_rate(p_account_type text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_cat text;
  v_ok boolean := false;
  v_rate numeric;
  v_custom boolean;
  v_governorate uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated' USING ERRCODE = '28000';
  END IF;
  IF p_account_type = 'merchant' THEN
    SELECT m.type INTO v_cat FROM public.merchants m
     WHERE m.owner_user_id = v_uid ORDER BY m.created_at LIMIT 1;
    v_ok := FOUND;
  ELSIF p_account_type = 'driver' THEN
    v_ok := EXISTS (SELECT 1 FROM public.drivers d WHERE d.user_id = v_uid);
  ELSE
    RAISE EXCEPTION 'Invalid account type';
  END IF;
  IF NOT v_ok THEN
    RETURN jsonb_build_object('account_type', p_account_type, 'rate', NULL, 'is_custom', false);
  END IF;
  v_rate := public.get_commission_rate(p_account_type, v_cat, v_uid);
  IF v_rate IS NULL THEN
    RAISE EXCEPTION 'COMMISSION_RATE_MISSING %', p_account_type;
  END IF;
  v_governorate := public._region_governorate_id(
    (SELECT u.region_id FROM public.users u WHERE u.id = v_uid));
  v_custom := EXISTS (
    SELECT 1 FROM public.commission_rules c
     WHERE ((c.entity_type = 'account'
             AND c.entity_key IN (p_account_type || ':' || v_uid::text, v_uid::text))
         OR (c.entity_type = 'governorate'
             AND c.entity_key = p_account_type || ':' || v_governorate::text))
       AND c.is_active
       AND c.effective_from <= CURRENT_DATE AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE));
  RETURN jsonb_build_object('account_type', p_account_type, 'rate', v_rate, 'is_custom', v_custom);
END;
$function$;
REVOKE ALL ON FUNCTION public.my_commission_rate(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.my_commission_rate(text) TO authenticated, service_role;

-- ── 8. the report bucket classifies by leg, not by current rate ──────────
-- Body is 958's in shape, with the classification replaced: a row belongs
-- to the merchant bucket because it is a merchant leg (order, pos_sale)
-- and to the driver bucket because it is a driver leg (order_driver,
-- ride), whatever rate it was priced at. Matching on the current rule's
-- rate made every pre-edit commission disappear from the buckets, and
-- keying the driver bucket on the 'provider' rule made it fall through to
-- a guessed 7. Historical money is summed as stored; no current rule is
-- read, so a changed or removed rule cannot rewrite or refuse the report.
CREATE OR REPLACE FUNCTION public._commission_bucket_amount(p_from timestamp with time zone, p_to timestamp with time zone, p_bucket text)
 RETURNS numeric
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_types text[];
BEGIN
  IF p_bucket = 'merchant' THEN
    v_types := ARRAY['order', 'pos_sale'];
  ELSE
    v_types := ARRAY['order_driver', 'ride'];
  END IF;
  RETURN (SELECT COALESCE(SUM(pc.commission_amount), 0)
            FROM public.platform_commissions pc
           WHERE pc.reference_type = ANY (v_types)
             AND pc.status <> 'reversed'
             AND pc.created_at >= p_from
             AND pc.created_at <= p_to);
END;
$function$;

-- ── 9. the third copy stops being writable or presentable ─────────────────
-- Bodies are 533's, with the two commission percentages removed from the
-- writable key list and from the settings payload. Columns stay (rollback,
-- history); no reader has used them since 604/616.
CREATE OR REPLACE FUNCTION public.owner_get_wallet_settings()
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  RETURN jsonb_build_object('ok', true,
    'settings', (SELECT to_jsonb(s) - 'id' - 'merchant_commission_pct' - 'delivery_commission_pct'
                   FROM public.merchant_wallet_settings s WHERE id = 1),
    'limits', COALESCE((SELECT jsonb_agg(jsonb_build_object('region_id', region_id, 'grace_hours', grace_hours, 'debt_cap', debt_cap) ORDER BY region_id NULLS FIRST)
                          FROM public.merchant_wallet_limits), '[]'::jsonb));
END;
$function$;

CREATE OR REPLACE FUNCTION public.owner_update_wallet_settings(p_settings jsonb)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE k text; allowed text[] := ARRAY['unlock_buffer','warn_lead_hours','lock_enabled','override_hours'];
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_settings IS NULL OR jsonb_typeof(p_settings) <> 'object' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID'); END IF;
  FOR k IN SELECT jsonb_object_keys(p_settings) LOOP
    IF NOT (k = ANY (allowed)) THEN RETURN jsonb_build_object('ok', false, 'code', 'UNKNOWN_KEY'); END IF;
  END LOOP;
  UPDATE public.merchant_wallet_settings SET
    unlock_buffer = COALESCE((p_settings->>'unlock_buffer')::numeric, unlock_buffer),
    warn_lead_hours = COALESCE((p_settings->>'warn_lead_hours')::integer, warn_lead_hours),
    lock_enabled = COALESCE((p_settings->>'lock_enabled')::boolean, lock_enabled),
    override_hours = COALESCE((p_settings->>'override_hours')::integer, override_hours),
    updated_by = auth.uid(), updated_at = now()
   WHERE id = 1;
  INSERT INTO public.merchant_wallet_changes (actor_id, area, detail) VALUES (auth.uid(), 'settings', p_settings);
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- ── 10. retire the second table in place ──────────────────────────────────
COMMENT ON TABLE public.commission_rates IS
  'Retired by 1352: commission has one source, commission_rules (edited in the admin panel via set_commission_rate). '
  'This table is kept for history and rollback only; no function reads or writes it. '
  'Individual rows were converted to per-account override rules and governorate rows to governorate rules; '
  'the per-governorate feature lives on in commission_rules, with the account_type rule as the one default.';

-- ── postcheck: the bodies above are the bodies installed ──────────────────
DO $postcheck$
BEGIN
  IF position('commission_rates' IN pg_get_functiondef('public._resolve_commission_rate(text,uuid,uuid)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1352 postcheck: _resolve_commission_rate still reads commission_rates';
  END IF;
  IF position('COMMISSION_RATE_MISSING' IN pg_get_functiondef('public._resolve_commission_rate(text,uuid,uuid)'::regprocedure)) = 0
     OR position('COMMISSION_RATE_MISSING' IN pg_get_functiondef('public.my_commission_rate(text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1352 postcheck: a rate reader does not fail loud on a missing rate';
  END IF;
  IF to_regprocedure('public.get_commission_rate(text,text,uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '1352 postcheck: the governorate-blind 3-argument get_commission_rate still exists';
  END IF;
  IF position('governorate' IN pg_get_functiondef('public.get_commission_rate(text,text,uuid,uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1352 postcheck: get_commission_rate has no governorate level';
  END IF;
  IF position('RATE_PRECISION' IN pg_get_functiondef('public.set_commission_rate(text,text,numeric,date,text)'::regprocedure)) = 0
     OR position('RATE_PRECISION' IN pg_get_functiondef('public.owner_set_commission_rate(text,text,uuid,numeric,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1352 postcheck: a rate setter still rounds silently';
  END IF;
  IF position('reference_type' IN pg_get_functiondef('public._commission_bucket_amount(timestamp with time zone,timestamp with time zone,text)'::regprocedure)) = 0
     OR position('commission_rate =' IN pg_get_functiondef('public._commission_bucket_amount(timestamp with time zone,timestamp with time zone,text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1352 postcheck: the report bucket still classifies by rate';
  END IF;
  IF position('merchant_commission_pct' IN pg_get_functiondef('public.owner_update_wallet_settings(jsonb)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1352 postcheck: owner_update_wallet_settings still writes a commission percentage';
  END IF;
  -- Every converted governorate rate is present as a rule at the same rate.
  IF EXISTS (
    SELECT 1 FROM public.commission_rates cr
     WHERE cr.scope = 'governorate'
       AND NOT EXISTS (SELECT 1 FROM public.commission_rules r
                        WHERE r.entity_type = 'governorate'
                          AND r.entity_key = cr.entity_type || ':' || public._region_governorate_id(cr.entity_id)::text
                          AND r.rate = cr.rate_pct AND r.is_active
                          AND r.effective_from <= CURRENT_DATE
                          AND (r.effective_to IS NULL OR r.effective_to >= CURRENT_DATE))
  ) THEN
    RAISE EXCEPTION '1352 postcheck: a governorate rate was not converted to a rule';
  END IF;
  -- Every individual rate converted to a typed override at the same rate,
  -- one per leg: a person who is both merchant and driver keeps both.
  IF EXISTS (
    SELECT 1 FROM public.commission_rates cr
      JOIN public.merchants m ON cr.entity_type = 'merchant' AND m.id = cr.entity_id
     WHERE cr.scope = 'individual'
       AND NOT EXISTS (SELECT 1 FROM public.commission_rules r
                        WHERE r.entity_type = 'account'
                          AND r.entity_key = 'merchant:' || m.owner_user_id::text
                          AND r.rate = cr.rate_pct AND r.is_active
                          AND r.effective_from <= CURRENT_DATE
                          AND (r.effective_to IS NULL OR r.effective_to >= CURRENT_DATE))
  ) OR EXISTS (
    SELECT 1 FROM public.commission_rates cr
      JOIN public.drivers d ON cr.entity_type = 'driver' AND d.id = cr.entity_id
     WHERE cr.scope = 'individual'
       AND NOT EXISTS (SELECT 1 FROM public.commission_rules r
                        WHERE r.entity_type = 'account'
                          AND r.entity_key = 'driver:' || d.user_id::text
                          AND r.rate = cr.rate_pct AND r.is_active
                          AND r.effective_from <= CURRENT_DATE
                          AND (r.effective_to IS NULL OR r.effective_to >= CURRENT_DATE))
  ) THEN
    RAISE EXCEPTION '1352 postcheck: an individual rate was not converted to a typed account override';
  END IF;
  -- No active account/governorate key survives in a case the readers
  -- (uuid::text, lowercase) cannot match, and the setter canonicalises.
  IF EXISTS (SELECT 1 FROM public.commission_rules
              WHERE entity_type IN ('account', 'governorate') AND is_active
                AND entity_key <> lower(entity_key)) THEN
    RAISE EXCEPTION '1352 postcheck: an active account/governorate commission key is not canonical lowercase';
  END IF;
  IF position('v_entity_key' IN pg_get_functiondef('public.set_commission_rate(text,text,numeric,date,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1352 postcheck: set_commission_rate does not canonicalise the entity key';
  END IF;
  -- No active uid-only override survives the re-key.
  IF EXISTS (SELECT 1 FROM public.commission_rules
              WHERE entity_type = 'account' AND is_active
                AND entity_key ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$') THEN
    RAISE EXCEPTION '1352 postcheck: a uid-only account override is still active';
  END IF;
  IF position('governorate' IN pg_get_constraintdef(
       (SELECT oid FROM pg_constraint
         WHERE conname = 'commission_rules_entity_type_check'
           AND conrelid = 'public.commission_rules'::regclass))) = 0 THEN
    RAISE EXCEPTION '1352 postcheck: commission_rules_entity_type_check does not admit governorate';
  END IF;
  -- The deduction lookup resolves both account types now (seeded if the
  -- table was empty, guarded if it was partial).
  PERFORM public._resolve_commission_rate('merchant', NULL, NULL);
  PERFORM public._resolve_commission_rate('driver', NULL, NULL);
END $postcheck$;
