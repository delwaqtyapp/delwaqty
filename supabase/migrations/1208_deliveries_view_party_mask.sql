-- 1208: the deliveries view masks the recipient name, the dropoff address, the
-- exact dropoff coordinates and the notes by IDENTITY, not by ride status.
-- 577's 'searching' window is kept exactly as 577 wrote it, as the FIRST branch
-- of the name's CASE, and the party predicate is added after it.
--
-- THIS IS DEFENCE IN DEPTH, NOT AN INCIDENT FIX. Nothing is exposed in
-- production today, and this migration changes no output for any caller who is
-- a party to the delivery. It must not be read later as evidence that
-- something leaked.
--
-- What the 577/653 shape does: those columns mask only while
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
-- admit". This migration gives the other four columns - and the name - that property.
--
-- WHY THE RECIPIENT NAME IS ONE OF THEM NOW
--   The first cut of this file left customer_name on 577's rule alone. What pinned
--   that was 653's TEST, not 653's migration: 653 scopes itself to customer_phone
--   ("Scope: customer_phone ONLY", its line 57) and its postchecks read
--   pg_get_viewdef for the phone mask's substrings; it asserts nothing about the
--   name. The assertion is
--   supabase/tests/653_deliveries_view_recipient_phone_identity_mask_test.sql:106,
--   "653: non-party lost the 577 name behaviour", which expected the real name for
--   a caller who is not a party.
--   That is a decision, not a measurement, and it has been taken the other way: a
--   customer's name is personal data, and the only thing keeping another shop from
--   reading it was that no rides SELECT policy admits them. A protection that
--   depends on a policy nobody has written yet is not a protection - which is the
--   argument 653's own header makes for the phone ("the mask has to hold on its own
--   instead of inheriting whatever a policy happens to admit"). The name is the same
--   case, and 653's test assertion above is flipped to '' in the same change.
--
--   What is NOT changed: 577's searching window. It stays the first branch of the
--   name's CASE, verbatim, including its is_merchant_owner / is_active_staff
--   exemptions, so a rider, an assigned driver, the owning merchant's owner or
--   active staff, and an in-scope admin read exactly what 577 gave them at every
--   status. The party predicate is a second branch that blanks the name for
--   everyone who is not one of those five, which is the same predicate and the same
--   five terms the address, the coordinates and the notes already carry.
--
--   The restored expression is not re-typed from memory: it is the body this file
--   replaced, taken character for character from
--   supabase/rollback/1208_deliveries_view_party_mask_rollback.sql, so the revert
--   is the previous body rather than a reconstruction of it.
--
-- WHAT THE PINS PROVE, AND WHAT THEY CANNOT
--   The postchecks count the mask's shape (five IS NOT TRUE conditions, six
--   _merchant_region_id branches) and a count is a weak pin: five occurrences pass
--   if the mask lands on five columns other than the intended five. So the count is
--   backed by a per-column pin that walks the deparsed view one column at a time and
--   requires the party predicate on the name, the address, the two coordinates and
--   the notes and on nothing else, and requires customer_name's own CASE to keep
--   577's status guard as its first branch AND to carry the party predicate after
--   it. The count stays because it is what catches a SIXTH column gaining the
--   predicate; the per-column pin is what catches the wrong one.
--   Both were seen to fire on the earlier four-column shape of this mask: the count
--   aborted a pre-image (0) and the per-column pin aborted a view with the mask moved
--   from notes onto customer_name while the counts still read as they should. They
--   have NOT been re-run on the five-column shape this file now writes - the next real
--   run of them is CI's pgTAP.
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
-- each of the masked columns, which stay masked unless the caller is a party.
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
-- Rollback: supabase/rollback/1208_deliveries_view_party_mask_rollback.sql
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
  CREATE TEMP TABLE acl_1208 AS
  SELECT CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE a.grantee::regrole::text END AS grantee,
         a.privilege_type,
         a.is_grantable
    FROM pg_class c, aclexplode(c.relacl) a
   WHERE c.oid = 'public.deliveries'::regclass
     AND a.grantee <> c.relowner;
  IF ((SELECT count(*) FROM acl_1208) > 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', 'A0: deliveries has no grants to replay - refusing to rebuild it blind';
  END IF;
  IF (to_regclass('public.deliveries') IS NOT NULL) IS NOT TRUE THEN
    RAISE EXCEPTION '%', 'A0: deliveries view missing';
  END IF;
  IF (position('_delivery_merchant_labels' in v_def) > 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', 'A0: deliveries view pre-image is not the 556/577 shape';
  END IF;
  IF (position('_offer_area_only' in v_def) > 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', 'A0: 577 is not applied (run 577 first)';
  END IF;
  IF (position('_admin_write_scope' in v_def) > 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', 'A0: 653 is not applied (run 653 first)';
  END IF;
  -- The already-applied test, counted on a node-level phrase and not on a string
  -- containing OR: pg_get_viewdef parenthesises a BooleanTest inside an OR, so
  -- 'IS NOT TRUE OR' never appears in deparsed text and this refusal could never
  -- have fired. 'IS NOT TRUE' is what the deparser prints contiguously for the five
  -- party conditions; the pre-image writes the mask as a bare CASE with no
  -- BooleanTest (0 occurrences in 577 and 653), so 0 is the pre-image and 5 is this
  -- file already applied - five, because customer_name now carries the predicate too.
  IF ((length(v_def) - length(replace(v_def, 'IS NOT TRUE', ''))) / length('IS NOT TRUE') = 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1208: already applied';
  END IF;
  IF ((SELECT pg_get_userbyid(relowner) FROM pg_class WHERE oid = 'public.deliveries'::regclass) = 'postgres') IS NOT TRUE THEN
    RAISE EXCEPTION '%', 'A0: deliveries view owner is not postgres';
  END IF;
  IF (NOT EXISTS ( SELECT 1 FROM pg_attribute a WHERE a.attrelid = 'public.deliveries'::regclass AND a.attacl IS NOT NULL)) IS NOT TRUE THEN
    RAISE EXCEPTION '%', 'A0: explicit column grants on deliveries - refusing';
  END IF;
  IF (to_regprocedure('public.is_merchant_owner(uuid)') IS NOT NULL AND to_regprocedure('public.is_active_staff(uuid)') IS NOT NULL AND to_regprocedure('public._admin_write_scope(uuid)') IS NOT NULL AND to_regprocedure('public._ops_scope_region(uuid)') IS NOT NULL AND to_regprocedure('public._merchant_region_id(uuid)') IS NOT NULL AND to_regprocedure('public._offer_area_only(text)') IS NOT NULL) IS NOT TRUE THEN
    RAISE EXCEPTION '%', 'A0: a helper 1208 depends on is missing';
  END IF;
  IF (EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid = 'public.deliveries'::regclass AND tgname = 'deliveries_view_update')) IS NOT TRUE THEN
    RAISE EXCEPTION '%', 'A0: deliveries_view_update trigger missing';
  END IF;
END $a0$;

DROP VIEW public.deliveries;

CREATE VIEW public.deliveries
WITH (security_invoker = true) AS
 SELECT r.id,
    r.order_id,
    r.driver_id,
    COALESCE(ml.name, ''::text) AS merchant_name,
    COALESCE(NULLIF(r.pickup_address, ''::text), COALESCE(ml.address, ''::text)) AS merchant_address,
    -- 1208: 577's searching window stays first and verbatim, exemptions included,
    -- so no party loses a value 577 gave them. The party predicate follows it: a
    -- caller who is not the rider, the assigned driver, the owning merchant's owner
    -- or active staff, or an in-scope admin gets '' for the name at every status,
    -- exactly as they already do for the phone, the address, the coordinates and
    -- the notes. This is the decision recorded in the header, and it is what
    -- 653's test assertion was flipped to match.
    CASE WHEN (r.status = 'searching'::text
                  AND r.rider_id IS DISTINCT FROM auth.uid()
                  AND NOT public.is_merchant_owner(r.merchant_id)
                  AND NOT public.is_active_staff(r.merchant_id))
              OR (r.rider_id = auth.uid()
                    OR (r.driver_id IS NOT NULL AND EXISTS (
                          SELECT 1 FROM public.drivers d
                           WHERE d.id = r.driver_id AND d.user_id = auth.uid()))
                    OR public.is_merchant_owner(r.merchant_id)
                    OR public.is_active_staff(r.merchant_id)
                    OR public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(r.merchant_id))))
                 IS NOT TRUE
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
  '1208: the recipient name, the dropoff address, the exact dropoff coordinates and
  the notes are masked unless the caller is a party to the delivery (rider, assigned
  driver, merchant owner / active staff, admin scoped to the merchant region); 577''s
  searching-window mask is kept as the FIRST term of the name''s condition, so a
  caller 577 blanked is still blanked and no party loses a value 577 gave them;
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
  FOR r IN SELECT grantee, privilege_type, is_grantable FROM acl_1208 ORDER BY grantee, privilege_type LOOP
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
  -- The party predicate, 653's, in the four masked columns AND now in
  -- customer_name, plus the phone's own branch: six _merchant_region_id branches,
  -- no more and no fewer.
  n_party := (length(v_def) - length(replace(v_def, '_merchant_region_id', '')))
             / length('_merchant_region_id');
  IF (n_party = 6) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1208: expected 6 row-scoped admin branches, found ' || n_party;
  END IF;
  -- 577's guard, asserted as a property rather than counted to a fixed number.
  -- It has to be a property, because the guard belongs in every CASE that scopes
  -- on auth.uid() and there are six of those: the four party-masked columns,
  -- 653's customer_phone branch, and customer_name - whose identity logic is ONE
  -- WHEN carrying both 577's searching term and the party predicate, so it is one
  -- chunk and the guard is still required in it. A pin of 4
  -- aborts this migration after the view has already been rebuilt (measured on
  -- staging: '1208: expected 5 kept status guards, found 6'), and a pin of 6 would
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
    IF (position(v_norm_guard in v_chunk) > 0) IS NOT TRUE THEN
      RAISE EXCEPTION '%', '1208: a CASE scoped on auth.uid() lost the 577 status guard: ' || left(v_chunk, 120);
    END IF;
  END LOOP;
  -- Six: the four party-masked columns, 653's customer_phone identity mask, and
  -- customer_name. The floor stays at 5 so it cannot pass vacuously if the
  -- identity-scoped CASEs disappear.
  IF (n_masked >= 5) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1208: expected at least 5 identity-scoped CASEs, found ' || n_masked;
  END IF;
  -- The fail-closed condition itself. This count is a weak pin on its own: five
  -- occurrences of 'IS NOT TRUE' pass if the mask lands on five columns other than the
  -- intended five. It is kept because it is the pin that catches a SIXTH column gaining
  -- the predicate, and the per-column assertion below is what catches the wrong column.
  IF ((length(v_def) - length(replace(v_def, 'IS NOT TRUE', ''))) / length('IS NOT TRUE') = 5) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1208: the five party conditions are not written as IS NOT TRUE';
  END IF;
  -- Which columns the predicate actually sits on, read one column at a time rather than
  -- counted. pg_get_viewdef emits each column as a CASE block closed by 'END AS <name>',
  -- so the predicate belongs to the column whose END AS line closes the block it is in.
  -- 'IS NOT TRUE' appears nowhere in this view except inside the five party masks, so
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
  IF (v_party_cols = ARRAY['customer_name', 'delivery_address', 'customer_latitude', 'customer_longitude', 'notes']) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1208: the party predicate is not on exactly the name, the address, the two '
    'coordinates and the notes; it is on ' || coalesce(array_to_string(v_party_cols, ', '), 'nothing');
  END IF;
  -- And the name's block carries 577's rule before the party predicate. This is a TEXT
  -- pin, not a behaviour pin: the two terms of the OR commute, and nothing here claims
  -- the server evaluates them in written order. What it guards is the text - a future
  -- edit that moves the party predicate ahead of 577's term changes what the file READS
  -- as saying, which is what a reviewer checks and what the header claims.
  IF (v_name_block IS NOT NULL AND position('searching' in v_name_block) > 0 AND position('IS NOT TRUE' in v_name_block) > 0 AND position('searching' in v_name_block) < position('IS NOT TRUE' in v_name_block)) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1208: customer_name does not carry 577s status guard before the party predicate: '
    || coalesce(left(v_name_block, 200), 'no CASE found for it');
  END IF;
  IF (position('user_id = auth.uid()' in v_def) > 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1208: viewdef lost the assigned-driver branch';
  END IF;
  IF (position('_offer_area_only' in v_def) > 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1208: viewdef lost the 577 address mask';
  END IF;
  IF (position('round(r.dropoff_latitude, 2)' in v_def) > 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1208: viewdef lost the 577 coordinate rounding';
  END IF;
  -- The real values a party receives, unchanged from 577/653.
  IF (position('COALESCE(r.recipient_name, u.full_name, ''''::text)' in v_def) > 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1208: the unmasked customer_name expression changed';
  END IF;
  IF (position('COALESCE(r.dropoff_address, ''''::text)' in v_def) > 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1208: the unmasked delivery_address expression changed';
  END IF;
  IF (position('COALESCE(r.delivery_notes, r.dropoff_notes)' in v_def) > 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1208: the unmasked notes expression changed';
  END IF;
  IF (position('COALESCE(r.recipient_phone, u.phone, ''''::text)' in v_def) > 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1208: the unmasked customer_phone expression changed';
  END IF;
  -- The ACL must be exactly the pre-image set: nothing added, nothing dropped.
  IF (NOT EXISTS ( (SELECT CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE a.grantee::regrole::text END, a.privilege_type, a.is_grantable FROM pg_class c, aclexplode(c.relacl) a WHERE c.oid = 'public.deliveries'::regclass AND a.grantee <> c.relowner) EXCEPT (SELECT grantee, privilege_type, is_grantable FROM acl_1208))) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1208: the rebuilt view granted something the pre-image did not';
  END IF;
  IF (NOT EXISTS ( (SELECT grantee, privilege_type, is_grantable FROM acl_1208) EXCEPT (SELECT CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE a.grantee::regrole::text END, a.privilege_type, a.is_grantable FROM pg_class c, aclexplode(c.relacl) a WHERE c.oid = 'public.deliveries'::regclass AND a.grantee <> c.relowner))) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1208: the rebuilt view lost a grant the pre-image had';
  END IF;
  IF (NOT has_table_privilege('anon', 'public.deliveries', 'SELECT')) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1208: anon can read deliveries';
  END IF;
  IF (NOT EXISTS ( SELECT 1 FROM pg_attribute a WHERE a.attrelid = 'public.deliveries'::regclass AND a.attacl IS NOT NULL)) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1208: explicit column grants appeared on deliveries';
  END IF;
  IF (EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid = 'public.deliveries'::regclass AND tgname = 'deliveries_view_update')) IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1208: deliveries_view_update trigger not recreated';
  END IF;
  IF ((SELECT pg_get_userbyid(relowner) FROM pg_class WHERE oid = 'public.deliveries'::regclass) = 'postgres') IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1208: deliveries owner drifted';
  END IF;
  IF ((SELECT reloptions::text FROM pg_class WHERE oid = 'public.deliveries'::regclass) LIKE '%security_invoker%') IS NOT TRUE THEN
    RAISE EXCEPTION '%', '1208: security_invoker lost - the view would run as its owner';
  END IF;
END $do$;

DROP TABLE IF EXISTS acl_1208;
