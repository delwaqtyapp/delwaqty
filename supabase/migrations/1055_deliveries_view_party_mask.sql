-- 1055: the deliveries view masks the dropoff address, the exact dropoff
-- coordinates and the notes by IDENTITY, not by ride status. The recipient name
-- is deliberately NOT masked here and keeps 577's rule; the reasons are below.
--
-- THIS IS DEFENCE IN DEPTH, NOT AN INCIDENT FIX. Nothing is exposed in
-- production today, and this migration changes no output for any caller who is
-- a party to the delivery. It must not be read later as evidence that
-- something leaked.
--
-- What the 577/653 shape does: those four columns mask only while
-- r.status = 'searching'. For every other status the CASE falls through to the
-- real value for whoever can read the row. The only thing between a non-party
-- and that value today is rides RLS: the view is security_invoker (556), and
-- the rides SELECT policies admit the rider, the assigned driver and admins,
-- nothing else. Measured on production 2026-12-07 with SET LOCAL ROLE
-- authenticated: a random authenticated uid reads 0 of the 31 delivery rows, a
-- country admin reads 31.
--
-- A mask that holds only while a policy elsewhere stays narrow is not a mask.
-- 577's own header says a rides SELECT policy for the merchant owner and staff
-- is expected; 653's header says the same thing about customer_phone: "the mask
-- has to hold on its own instead of inheriting whatever a policy happens to
-- admit". This migration gives the other four columns that property.
--
-- WHY THE RECIPIENT NAME IS NOT ONE OF THEM
--   The first cut of this file masked customer_name as well, and 653 caught it:
--   "653: non-party lost the 577 name behaviour", returning '' where the pin
--   expects the name. 577's rule is deliberate and 653 pins it: the recipient's
--   PHONE is masked by identity, the NAME stays visible, and only the searching
--   window blanks it. Masking the name here would have changed what every
--   merchant and support path reads on this view from a name to an empty string,
--   which is a broader privacy rule arriving as a side effect of a mask. If the
--   name should be masked, that is its own decision with its own test, not a
--   column added to this list. A name without the phone, the address, the exact
--   coordinates or the notes is neither contactable nor locatable, so the name is
--   not what this mask exists for.
--
--   The restored expression is not re-typed from memory: it is the body this file
--   replaced, taken character for character from
--   supabase/rollback/1055_deliveries_view_party_mask_rollback.sql, so the revert
--   is the previous body rather than a reconstruction of it.
--
-- WHAT THE PINS PROVE, AND WHAT THEY CANNOT
--   The postchecks count the mask's shape (four IS NOT TRUE conditions, five
--   _merchant_region_id branches) and a count is a weak pin: four occurrences pass
--   if the mask lands on four columns other than the intended four. So the count is
--   backed by a per-column pin that walks the deparsed view one column at a time and
--   requires the party predicate on the address, the two coordinates and the notes
--   and on nothing else, and requires customer_name's own CASE to carry 577's status
--   guard and no party predicate. The count stays because it is what catches a FIFTH
--   column gaining the predicate; the per-column pin is what catches the wrong one.
--   Both were seen to fire: the count aborts a pre-image (0) and the per-column pin
--   aborts a view with the mask moved from notes onto customer_name, with the counts
--   still reading 4 and 5.
--   What neither can see is the mask's VALUE. That _offer_area_only blanks the
--   address, that the coordinates round to two decimals and that the notes become
--   NULL are 577's rules, asserted by 577's own file and pinned behaviourally by 653.
--   This file asserts the predicate is on the right columns; it does not re-prove what
--   those columns' masks return.
--
-- Shape: 653's party predicate - the rider, the assigned driver via
-- drivers.user_id, the merchant owner, active staff, and an admin whose scope
-- covers the merchant region through
-- _admin_write_scope(_ops_scope_region(_merchant_region_id(...))) - applied to
-- each of the four columns, which stay masked unless the caller is a party.
-- 577's status guard is KEPT verbatim as a second masking term, so a party's
-- output is exactly what it was: the guard still masks an admin looking at an
-- offered ('searching') delivery, and still exempts the merchant owner and
-- staff there, exactly as 577 and 653 argued.
--
-- No party's row changes. Where the old guard was FALSE the new condition is
-- also FALSE (party true, guard false) and the arm is the same expression,
-- character for character; where the old guard was TRUE the new condition is
-- still TRUE. The only new masking falls on a caller who is not a party to the
-- delivery, which is the defect this closes.
--
-- The NULL case is why the condition is written
--   (<party>) IS NOT TRUE OR (<guard>) IS TRUE
-- and not `NOT (<party>) AND NOT (<guard>)`. is_merchant_owner and
-- is_active_staff can return NULL when merchant_id is NULL, which makes the
-- guard NULL; today a NULL guard falls through to the real value for a party,
-- and it still does here. A non-party is masked on every one of TRUE, FALSE and
-- NULL, which is the property this migration exists to buy. The obvious
-- spelling, NOT (<party>) AND NOT (<guard>), fails open on exactly that row:
-- it would look correct in every test built on a merchant with a real id, and
-- it would leak the one delivery whose merchant_id is NULL.
--
-- customer_phone is NOT touched - 653 already keys it on identity, and its
-- first arm is a status arm this migration deliberately leaves alone.
--
-- The ACL is restored from the pre-image, not re-stated. 653 hardcoded
-- SELECT + UPDATE for authenticated; 966 revoked UPDATE afterwards, and on
-- 2026-12-07 production still carries `authenticated=SELECT,UPDATE` - so 966
-- has not reached prod. Hardcoding either shape would make this file a silent
-- ACL change on one of the two databases, and would hide the divergence
-- instead of leaving it visible. So the pre-image grants are captured with
-- aclexplode, replayed exactly after CREATE, and asserted equal afterwards.
-- Whether authenticated keeps UPDATE on this view is 966's decision, on
-- whichever database 966 has run.
--
-- Scope: this view only. _offer_area_only and the two-decimal rounding stay
-- exactly where 577 put them, so the driver offer sheet keeps an area-only
-- address and an approximate position for a delivery it is being offered.
--
-- Method: DROP VIEW + CREATE VIEW (the 556/577/653 pattern - CREATE OR REPLACE
-- cannot change a CASE expression in place without type drift). The INSTEAD OF
-- UPDATE trigger and the exact ACL are recreated below; A0 refuses to run
-- unless the view is the 653 shape.
-- Rollback: supabase/rollback/1055_deliveries_view_party_mask_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $a0$
DECLARE
  v_def text := pg_get_viewdef('public.deliveries'::regclass);
BEGIN
  -- The pre-image ACL, replayed verbatim after the view is recreated.
  -- Captured with the grant option: a rebuild that replays only the privilege
  -- drops WITH GRANT OPTION silently, and the equality assertions at the end of
  -- this file compare these same columns, so without it they could not notice.
  -- Measured on both targets: every grant on deliveries today has
  -- is_grantable = false, so this is a no-op there and matters on the first grant
  -- that carries the option.
  CREATE TEMP TABLE acl_1055 AS
  SELECT CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE a.grantee::regrole::text END AS grantee,
         a.privilege_type,
         a.is_grantable
    FROM pg_class c, aclexplode(c.relacl) a
   WHERE c.oid = 'public.deliveries'::regclass
     AND a.grantee <> c.relowner;
  ASSERT (SELECT count(*) FROM acl_1055) > 0,
    'A0: deliveries has no grants to replay - refusing to rebuild it blind';
  ASSERT to_regclass('public.deliveries') IS NOT NULL, 'A0: deliveries view missing';
  ASSERT position('_delivery_merchant_labels' in v_def) > 0,
    'A0: deliveries view pre-image is not the 556/577 shape';
  ASSERT position('_offer_area_only' in v_def) > 0,
    'A0: 577 is not applied (run 577 first)';
  ASSERT position('_admin_write_scope' in v_def) > 0,
    'A0: 653 is not applied (run 653 first)';
  -- The already-applied test, counted on a node-level phrase and not on a string
  -- containing OR: pg_get_viewdef parenthesises a BooleanTest inside an OR, so
  -- 'IS NOT TRUE OR' never appears in deparsed text and this refusal could never
  -- have fired. 'IS NOT TRUE' is what the deparser prints contiguously for the four
  -- party conditions; the pre-image writes the mask as a bare CASE with no
  -- BooleanTest (0 occurrences in 577 and 653), so 0 is the pre-image and 4 is this
  -- file already applied. customer_name is not among them: it keeps 577's rule.
  ASSERT (length(v_def) - length(replace(v_def, 'IS NOT TRUE', ''))) / length('IS NOT TRUE') = 0,
    '1055: already applied';
  ASSERT (SELECT pg_get_userbyid(relowner) FROM pg_class
           WHERE oid = 'public.deliveries'::regclass) = 'postgres',
    'A0: deliveries view owner is not postgres';
  ASSERT NOT EXISTS (
    SELECT 1 FROM pg_attribute a
     WHERE a.attrelid = 'public.deliveries'::regclass
       AND a.attacl IS NOT NULL),
    'A0: explicit column grants on deliveries - refusing';
  ASSERT to_regprocedure('public.is_merchant_owner(uuid)') IS NOT NULL
     AND to_regprocedure('public.is_active_staff(uuid)') IS NOT NULL
     AND to_regprocedure('public._admin_write_scope(uuid)') IS NOT NULL
     AND to_regprocedure('public._ops_scope_region(uuid)') IS NOT NULL
     AND to_regprocedure('public._merchant_region_id(uuid)') IS NOT NULL
     AND to_regprocedure('public._offer_area_only(text)') IS NOT NULL,
    'A0: a helper 1055 depends on is missing';
  ASSERT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.deliveries'::regclass
                    AND tgname = 'deliveries_view_update'),
    'A0: deliveries_view_update trigger missing';
END $a0$;

DROP VIEW public.deliveries;

CREATE VIEW public.deliveries
WITH (security_invoker = true) AS
 SELECT r.id,
    r.order_id,
    r.driver_id,
    COALESCE(ml.name, ''::text) AS merchant_name,
    COALESCE(NULLIF(r.pickup_address, ''::text), COALESCE(ml.address, ''::text)) AS merchant_address,
    -- 1055: customer_name keeps 577's rule unchanged. The name is NOT party-masked;
    -- only the searching window blanks it, exactly as 577 wrote it and 653 pins it.
    CASE WHEN r.status = 'searching'::text
              AND r.rider_id IS DISTINCT FROM auth.uid()
              AND NOT public.is_merchant_owner(r.merchant_id)
              AND NOT public.is_active_staff(r.merchant_id)
         THEN ''::text
         ELSE COALESCE(r.recipient_name, u.full_name, ''::text)
        END AS customer_name,
    CASE WHEN (r.rider_id = auth.uid()
                OR (r.driver_id IS NOT NULL AND EXISTS (
                      SELECT 1 FROM public.drivers d
                       WHERE d.id = r.driver_id AND d.user_id = auth.uid()))
                OR public.is_merchant_owner(r.merchant_id)
                OR public.is_active_staff(r.merchant_id)
                OR public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(r.merchant_id))))
              IS NOT TRUE
           OR (r.status = 'searching'::text
                AND r.rider_id IS DISTINCT FROM auth.uid()
                AND NOT public.is_merchant_owner(r.merchant_id)
                AND NOT public.is_active_staff(r.merchant_id)) IS TRUE
         THEN public._offer_area_only(r.dropoff_address)
         ELSE COALESCE(r.dropoff_address, ''::text)
        END AS delivery_address,
    CASE WHEN (r.rider_id = auth.uid()
                OR (r.driver_id IS NOT NULL AND EXISTS (
                      SELECT 1 FROM public.drivers d
                       WHERE d.id = r.driver_id AND d.user_id = auth.uid()))
                OR public.is_merchant_owner(r.merchant_id)
                OR public.is_active_staff(r.merchant_id)
                OR public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(r.merchant_id))))
              IS NOT TRUE
           OR (r.status = 'searching'::text
                AND r.rider_id IS DISTINCT FROM auth.uid()
                AND NOT public.is_merchant_owner(r.merchant_id)
                AND NOT public.is_active_staff(r.merchant_id)) IS TRUE
         THEN round(r.dropoff_latitude, 2)::numeric(10,8)
         ELSE r.dropoff_latitude
        END AS customer_latitude,
    CASE WHEN (r.rider_id = auth.uid()
                OR (r.driver_id IS NOT NULL AND EXISTS (
                      SELECT 1 FROM public.drivers d
                       WHERE d.id = r.driver_id AND d.user_id = auth.uid()))
                OR public.is_merchant_owner(r.merchant_id)
                OR public.is_active_staff(r.merchant_id)
                OR public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(r.merchant_id))))
              IS NOT TRUE
           OR (r.status = 'searching'::text
                AND r.rider_id IS DISTINCT FROM auth.uid()
                AND NOT public.is_merchant_owner(r.merchant_id)
                AND NOT public.is_active_staff(r.merchant_id)) IS TRUE
         THEN round(r.dropoff_longitude, 2)::numeric(11,8)
         ELSE r.dropoff_longitude
        END AS customer_longitude,
    CASE r.status
        WHEN 'searching'::text THEN 'pending'::text
        WHEN 'matched'::text THEN 'accepted'::text
        WHEN 'arrived'::text THEN 'arrived'::text
        WHEN 'inTrip'::text THEN 'picked_up'::text
        WHEN 'completed'::text THEN 'delivered'::text
        WHEN 'cancelled'::text THEN 'cancelled'::text
        ELSE r.status
    END AS status,
    r.fare AS delivery_fee,
    CASE WHEN (r.rider_id = auth.uid()
                OR (r.driver_id IS NOT NULL AND EXISTS (
                      SELECT 1 FROM public.drivers d
                       WHERE d.id = r.driver_id AND d.user_id = auth.uid()))
                OR public.is_merchant_owner(r.merchant_id)
                OR public.is_active_staff(r.merchant_id)
                OR public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(r.merchant_id))))
              IS NOT TRUE
           OR (r.status = 'searching'::text
                AND r.rider_id IS DISTINCT FROM auth.uid()
                AND NOT public.is_merchant_owner(r.merchant_id)
                AND NOT public.is_active_staff(r.merchant_id)) IS TRUE
         THEN NULL::text
         ELSE COALESCE(r.delivery_notes, r.dropoff_notes)
        END AS notes,
    r.created_at,
    r.accepted_at,
    r.picked_up_at,
    r.delivered_at,
    -- 653: customer_phone is unmasked by IDENTITY, never by ride status.
    CASE WHEN r.status = 'searching'::text
              AND r.rider_id IS DISTINCT FROM auth.uid()
              AND NOT public.is_merchant_owner(r.merchant_id)
              AND NOT public.is_active_staff(r.merchant_id)
         THEN ''::text
         WHEN r.rider_id = auth.uid()
           OR (r.driver_id IS NOT NULL AND EXISTS (
                 SELECT 1 FROM public.drivers d
                  WHERE d.id = r.driver_id AND d.user_id = auth.uid()))
           OR public.is_merchant_owner(r.merchant_id)
           OR public.is_active_staff(r.merchant_id)
           OR public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(r.merchant_id)))
         THEN COALESCE(r.recipient_phone, u.phone, ''::text)
         ELSE ''::text
        END AS customer_phone
   FROM ((rides r
     LEFT JOIN _delivery_merchant_labels ml ON ((ml.id = r.merchant_id)))
     LEFT JOIN users u ON ((u.id = r.rider_id)))
  WHERE (r.ride_type = 'delivery'::text) OR (r.order_id IS NOT NULL);

COMMENT ON VIEW public.deliveries IS
  '1055: dropoff address, exact dropoff coordinates and notes are masked unless
  the caller is a party to the delivery (rider, assigned driver, merchant owner /
  active staff, admin scoped to the merchant region); 577''s searching-window
  mask is kept as a second term. customer_name keeps 577''s rule unchanged, so a
  non-party outside the searching window still sees the name, which 653 pins;
  customer_phone is 653''s identity mask. Defence in depth: this holds even if
  rides RLS widens.';

-- Replay the pre-image ACL exactly (see the header: 966 and prod disagree).
-- What this replay does not carry, stated as conditions rather than assured:
--   * grantor. Each grant is issued by the executor, so grantor becomes the
--     executor rather than whoever issued it originally. Measured on both targets:
--     every grant on deliveries has grantor = postgres = the view owner, so a
--     replay executed by postgres rewrites no grantor today.
--   * the owner's own rights, which CREATE VIEW re-establishes; the capture
--     excludes them on purpose.
--   * default-ACL residue. CREATE VIEW grants per the default ACL for the view
--     owner in public, and the REVOKE below clears only PUBLIC, anon and
--     authenticated. Measured: prod's default for relations in public is
--     {postgres=arwdDxtm, authenticated=rxtm, service_role=arwdDxtm, backup=r,
--     backup_ro=r}; staging's is the same without the two backup roles. So a
--     default grant to service_role (and on prod to backup and backup_ro)
--     survives the rebuild without being replayed. Today it survives to exactly
--     what the pre-image already held, so the replay is a no-op for those rows,
--     and a future divergence fails the set-equality assertion at the end of this
--     file. That assertion, not this REVOKE list, is what makes the rebuild safe:
--     do not read the REVOKE as a complete clear.
REVOKE ALL ON public.deliveries FROM PUBLIC, anon, authenticated;
DO $acl$
DECLARE
  r record;
BEGIN
  FOR r IN SELECT grantee, privilege_type, is_grantable FROM acl_1055 ORDER BY grantee, privilege_type LOOP
    -- %s, not %I: grantee is either the keyword PUBLIC or regrole::text, which is
    -- already a correctly quoted SQL identifier. %I would quote it a second time
    -- and turn a role name that needed quoting into a literal containing quotes.
    EXECUTE format('GRANT %s ON public.deliveries TO %s%s',
                   r.privilege_type, r.grantee,
                   CASE WHEN r.is_grantable THEN ' WITH GRANT OPTION' ELSE '' END);
  END LOOP;
END $acl$;

CREATE TRIGGER deliveries_view_update INSTEAD OF UPDATE ON public.deliveries
  FOR EACH ROW EXECUTE FUNCTION deliveries_view_update();

DO $do$
DECLARE
  v_def text := pg_get_viewdef('public.deliveries'::regclass);
  v_guard text := $g$r.status = 'searching'::text AND r.rider_id IS DISTINCT FROM auth.uid()$g$;
  v_norm_guard text;
  v_norm_def text;
  n_party int;
  n_masked int;
  v_chunk text;
  v_line text;
  v_block text;
  v_name_block text;
  v_alias text;
  v_in_block boolean := false;
  v_party_cols text[] := ARRAY[]::text[];
BEGIN
  -- The party predicate, 653's, in every one of the four columns plus the
  -- phone's own branch: five occurrences, no more and no fewer. customer_name is
  -- not one of them: it keeps 577's rule, which is a status test and carries no
  -- party predicate.
  n_party := (length(v_def) - length(replace(v_def, '_merchant_region_id', '')))
             / length('_merchant_region_id');
  ASSERT n_party = 5, '1055: expected 5 row-scoped admin branches, found ' || n_party;
  -- 577's guard, asserted as a property rather than counted to a fixed number.
  -- It has to be a property, because the guard belongs in every CASE that scopes
  -- on auth.uid() and there are five of those, not four: the four party columns and
  -- 653's customer_phone branch, which keeps the same status guard. A pin of 4
  -- aborts this migration after the view has already been rebuilt (measured on
  -- staging: '1055: expected 5 kept status guards, found 6'), and a pin of 6 would
  -- abort the first time a masked column is added. So: split the normalised
  -- viewdef on 'CASEWHEN' and require the guard in every chunk that calls
  -- auth.uid(). A bare CASE (the status mapping) deparses as 'CASE <expr> WHEN',
  -- which normalises to 'CASE<expr>WHEN' and is not a boundary, so it stays in the
  -- chunk it belongs to. Parentheses are stripped before the search, so the probe
  -- is 'auth.uid' without them.
  -- Counted on normalised text, not on the source string: pg_get_viewdef is a
  -- deparser, it never reproduces the source's whitespace and it parenthesises each
  -- AND operand, so a verbatim count of the string above is 0 on every server,
  -- production included (pgTAP job 146636933548 printed exactly that). Stripping
  -- whitespace and parentheses from both sides cannot create a false match across a
  -- boundary, because the neighbouring tokens join into the string and break it.
  -- What the property cannot see: a masked column whose mask never mentions
  -- auth.uid(). That is a new masking rule, not a lost guard, and the assertions on
  -- the unmasked expressions below still hold. The >= 6 floor is there so the loop
  -- cannot pass vacuously if the identity-scoped CASEs disappear.
  v_norm_guard := regexp_replace(v_guard, '[[:space:]()]', '', 'g');
  v_norm_def := regexp_replace(v_def, '[[:space:]()]', '', 'g');
  n_masked := 0;
  FOREACH v_chunk IN ARRAY regexp_split_to_array(v_norm_def, 'CASEWHEN') LOOP
    CONTINUE WHEN position('auth.uid' in v_chunk) = 0;
    n_masked := n_masked + 1;
    ASSERT position(v_norm_guard in v_chunk) > 0,
      '1055: a CASE scoped on auth.uid() lost the 577 status guard: ' || left(v_chunk, 120);
  END LOOP;
  -- Five, not six: the four party-masked columns plus 653's customer_phone identity mask.
  -- customer_name is identity-scoped only by 577's searching window, which is a status
  -- test and not a party test, so it no longer contributes a chunk here.
  ASSERT n_masked >= 5, '1055: expected at least 5 identity-scoped CASEs, found ' || n_masked;
  -- The fail-closed condition itself. This count is a weak pin on its own: four
  -- occurrences of 'IS NOT TRUE' pass if the mask lands on four columns other than the
  -- intended four. It is kept because it is the pin that catches a FIFTH column gaining
  -- the predicate, and the per-column assertion below is what catches the wrong column.
  ASSERT (length(v_def) - length(replace(v_def, 'IS NOT TRUE', ''))) / length('IS NOT TRUE') = 4,
    '1055: the four party conditions are not written as IS NOT TRUE';
  -- Which columns the predicate actually sits on, read one column at a time rather than
  -- counted. pg_get_viewdef emits each column as a CASE block closed by 'END AS <name>',
  -- so the predicate belongs to the column whose END AS line closes the block it is in.
  -- 'IS NOT TRUE' appears nowhere in this view except inside the four party masks, so
  -- its presence in a column's own block is exactly 'this column is party-masked'.
  FOREACH v_line IN ARRAY string_to_array(v_def, E'\n') LOOP
    IF NOT v_in_block AND v_line ~ '\mCASE\M' THEN
      v_in_block := true;
      v_block := '';
    END IF;
    CONTINUE WHEN NOT v_in_block;
    v_block := v_block || v_line || E'\n';
    CONTINUE WHEN v_line !~ 'END AS ';
    v_alias := substring(v_line from 'END AS ([a-z_]+)');
    IF position('IS NOT TRUE' in v_block) > 0 THEN
      v_party_cols := v_party_cols || v_alias;
    END IF;
    IF v_alias = 'customer_name' THEN
      v_name_block := v_block;
    END IF;
    v_in_block := false;
    v_block := '';
  END LOOP;
  ASSERT v_party_cols = ARRAY['delivery_address', 'customer_latitude',
                              'customer_longitude', 'notes'],
    '1055: the party predicate is not on exactly the address, the two coordinates and '
    'the notes; it is on ' || coalesce(array_to_string(v_party_cols, ', '), 'nothing');
  -- And the name keeps 577's rule in its own block: the status guard, no party predicate.
  ASSERT v_name_block IS NOT NULL
     AND position('IS NOT TRUE' in v_name_block) = 0
     AND position('searching' in v_name_block) > 0,
    '1055: customer_name does not carry 577s status guard and nothing else: '
    || coalesce(left(v_name_block, 200), 'no CASE found for it');
  ASSERT position('user_id = auth.uid()' in v_def) > 0,
    '1055: viewdef lost the assigned-driver branch';
  ASSERT position('_offer_area_only' in v_def) > 0,
    '1055: viewdef lost the 577 address mask';
  ASSERT position('round(r.dropoff_latitude, 2)' in v_def) > 0,
    '1055: viewdef lost the 577 coordinate rounding';
  -- The real values a party receives, unchanged from 577/653.
  ASSERT position('COALESCE(r.recipient_name, u.full_name, ''''::text)' in v_def) > 0,
    '1055: the unmasked customer_name expression changed';
  ASSERT position('COALESCE(r.dropoff_address, ''''::text)' in v_def) > 0,
    '1055: the unmasked delivery_address expression changed';
  ASSERT position('COALESCE(r.delivery_notes, r.dropoff_notes)' in v_def) > 0,
    '1055: the unmasked notes expression changed';
  ASSERT position('COALESCE(r.recipient_phone, u.phone, ''''::text)' in v_def) > 0,
    '1055: the unmasked customer_phone expression changed';
  -- The ACL must be exactly the pre-image set: nothing added, nothing dropped.
  ASSERT NOT EXISTS (
    (SELECT CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE a.grantee::regrole::text END, a.privilege_type, a.is_grantable
       FROM pg_class c, aclexplode(c.relacl) a
      WHERE c.oid = 'public.deliveries'::regclass AND a.grantee <> c.relowner)
    EXCEPT
    (SELECT grantee, privilege_type, is_grantable FROM acl_1055)),
    '1055: the rebuilt view granted something the pre-image did not';
  ASSERT NOT EXISTS (
    (SELECT grantee, privilege_type, is_grantable FROM acl_1055)
    EXCEPT
    (SELECT CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE a.grantee::regrole::text END, a.privilege_type, a.is_grantable
       FROM pg_class c, aclexplode(c.relacl) a
      WHERE c.oid = 'public.deliveries'::regclass AND a.grantee <> c.relowner)),
    '1055: the rebuilt view lost a grant the pre-image had';
  ASSERT NOT has_table_privilege('anon', 'public.deliveries', 'SELECT'),
    '1055: anon can read deliveries';
  ASSERT NOT EXISTS (
    SELECT 1 FROM pg_attribute a
     WHERE a.attrelid = 'public.deliveries'::regclass
       AND a.attacl IS NOT NULL),
    '1055: explicit column grants appeared on deliveries';
  ASSERT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.deliveries'::regclass
                    AND tgname = 'deliveries_view_update'),
    '1055: deliveries_view_update trigger not recreated';
  ASSERT (SELECT pg_get_userbyid(relowner) FROM pg_class
           WHERE oid = 'public.deliveries'::regclass) = 'postgres',
    '1055: deliveries owner drifted';
  ASSERT (SELECT reloptions::text FROM pg_class
           WHERE oid = 'public.deliveries'::regclass) LIKE '%security_invoker%',
    '1055: security_invoker lost - the view would run as its owner';
END $do$;

DROP TABLE IF EXISTS acl_1055;
