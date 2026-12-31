-- 1387: shop-types registry, phase 2 (number issued 2026-12-14 by the
-- acting DB keeper, issue #1933 comment 7713649509). Written against
-- master 294d6e1b (1381 merged and applied to production).
--
-- DEPENDENCIES.txt line:
--   1387 requires 445 446 704 1207 1355 1366 1381
-- (445/1207 installed the partition bodies and CHECK this file pins;
-- 446 installed the preset functions it generalizes; 704 is the
-- selling-unit vocabulary the registry validates against; 1355/1366
-- are the pharmacy gates the registry declares but never re-implements
-- and the _valid_permission body re-emitted here; 1381 created
-- shop_type_requests and the cashier_create_shop body replaced below.)
--
-- WHY. A merchant type is today five copies of one list: the
-- merchants_type_check CHECK (1207), is_cashier_type (1207),
-- is_simple_service_type (445), the client lists, and the customer
-- enum. Adding a type means a numbered migration editing the CHECK
-- and the partition together. This migration makes public.shop_types
-- the single source of truth: merchants.type references it by foreign
-- key, the two partition functions read it under their existing
-- signatures, cashier_create_shop validates against it and returns
-- the type's bundle, and an admin approval can create a genuinely new
-- type - registry row, customer category, merchant flip, request
-- close - in one transaction with no programming per type.
--
-- WHAT.
--   1. shop_types: one row per type - key, surface (the 445 partition
--      itself), display names, icon/color, sort order, is_active,
--      customer_visible, gate_kind (declared, never implemented here),
--      default_unit_kinds (704 vocabulary only), preset_key,
--      pos_known_units, created_via. Seeded with the 46 inherited
--      keys verbatim from 1207, 'petShop' camelCase included; new
--      keys must match ^[a-z][a-z0-9_]*$ (petShop is the one
--      documented legacy exception). shop_type_presets generalizes
--      446: the cafe preset moves in byte-equivalent (same products,
--      groups, idempotent keys, cafe+juice_shop match).
--   2. merchants_type_check is replaced by merchants_type_fkey. The
--      swap is proven before it happens: registry vs the 1207/445
--      arrays must agree on all 46, and every live merchants.type
--      must exist in the registry, or the file aborts naming the
--      drift. is_cashier_type / is_simple_service_type are re-emitted
--      reading the registry, same signatures, STABLE now (a table
--      read is not IMMUTABLE); a guard refuses first if an index or
--      check constraint depends on their volatility. Inactive types
--      still classify: deactivation stops new shops, it never breaks
--      a running one.
--   3. cashier_create_shop keeps 1381's locks, idempotency and license
--      behaviour; the type gate now reads the registry. Unknown
--      spelling -> {ok:false, reason:'UNKNOWN_SHOP_TYPE',
--      did_you_mean:<key>} where the hint names the key that differs
--      only by case ('petshop' -> 'petShop'). A known simple-service
--      type keeps 1381's TYPE_NOT_CASHIER. A deactivated cashier type
--      -> SHOP_TYPE_INACTIVE, but only after the replay lookup: an
--      owner who already has a shop gets it back even if their type
--      was deactivated since. Success (created or replayed) returns
--      the shop_type bundle. Nothing is ever converted silently.
--   4. admin_decide_shop_type_request grows bundle parameters with
--      defaults (4-argument calls keep working) and the old signature
--      is dropped. Approval onto an existing active cashier type is
--      1381's flip. Approval onto a key the registry does not know
--      creates the type in the same transaction - registry row,
--      catalog_categories row, flip, close - and additionally
--      requires SHOP_TYPES_MANAGE. Without the name bundle the new
--      key is refused as UNKNOWN_SHOP_TYPE and the request stays
--      pending. Approval onto a simple-service or inactive type is
--      refused by name, as in 1381.
--   5. SHOP_TYPES_MANAGE joins _valid_permission (1366 body re-emitted
--      whole, pinned). By the 603 inversion it is owner-only to grant
--      the moment it is valid; it is not in the default set. Registry
--      writes are RPC-only: shop_types_list is the public read,
--      admin_upsert_shop_type / admin_upsert_shop_type_preset /
--      admin_list_shop_types are SHOP_TYPES_MANAGE-gated, and direct
--      table writes are revoked from anon and authenticated. An
--      existing key's surface is immutable through the upsert:
--      flipping it would reclassify running shops, so
--      reclassification goes through a new key (T11).
--   6. merchant_apply_preset reads shop_type_presets: unknown preset
--      and wrong-type refusals keep 446's exact messages, the
--      merchant_presets flag and the preset_source/preset_key
--      idempotency are unchanged. merchant_remove_preset accepts any
--      registered preset key instead of only 'cafe'.
--
-- PHARMACY. gate_kind='pharmacy_license' on the pharmacy row is a
-- declaration. The 1355/1366 gates remain the only implementation:
-- medicine writes still need an approved license, and the 1366
-- storefront/merchant hiding still outranks any registry flag. The
-- category sync is the one registry-driven customer surface, so it
-- refuses absolutely: it never activates a catalog category for a
-- pharmacy_license-gated type (nor for the 'pharmacy' key with its
-- declaration cleared), whatever customer_visible says. T5 plants
-- both flags through admin_upsert_shop_type and proves no active
-- pharmacy category appears and both 1355/1366 surfaces still
-- refuse. Seed keeps customer_visible=false for pharmacy; no
-- medicine sale through the customer apps changes here (company
-- registration still gates it). A new key that itself names
-- medicine is refused by both write paths (upsert and approval):
-- 721 auto-fills product category from the merchant type and 1366
-- R3 exempts that auto-fill value, so a 'medicine_*' type would
-- nullify the category arm for its shops. The refusal mirrors
-- 1366's own _medicine_category_match; the seed carries no such
-- key ('pharmacy' excepted, the licensed type itself).
--
-- DEVIATIONS FROM THE DESIGN DRAFT, stated plainly. The design
-- (shop-types-registry-design-2026-12-14) was read on master 78b319ee,
-- before 1381 merged, and its conflict note orders the two drafts
-- merged into one requests table. 1381 merged first, so: the
-- requests table is 1381's (its column names stand), and a request
-- shop sells as 'general' while pending exactly as 1381 shipped -
-- this file does not strand it as 'other'. The permission name is
-- settled to the catalog vocabulary (SHOP_TYPES_MANAGE). The rollback
-- therefore preserves shop_type_requests instead of dropping it.
-- Scope is the design's phase A (server); POS list-from-RPC, admin
-- pages and customer/provider label fallbacks are phases B-D on this
-- base. The Dart permission catalog and labels ride along because
-- the catalog pin test binds them to _valid_permission.
--
-- No top-level BEGIN/COMMIT: the applier wraps the batch.
-- Rollback: rollback/1387_shop_types_registry_rollback.sql.
-- Tests: supabase/tests/1387_shop_types_registry_test.sql (T1-T12),
-- supabase/harness/1387_harness.sh (T6 against the real rollback).

-- ─── 0. pre-image guard: refuse drift before any mutation ────────────
DO $pre$
DECLARE
  v_src text;
  v_def text;
  v_deps int;
  c_check constant text := 'CHECK ((type = ANY (ARRAY[''food''::text, ''restaurant''::text, ''grocery''::text, ''supermarket''::text, ''pharmacy''::text, ''electronics''::text, ''fashion''::text, ''flowers''::text, ''bakery''::text, ''general''::text, ''fruits''::text, ''meat''::text, ''seafood''::text, ''sweets''::text, ''clothing''::text, ''shoes''::text, ''mobile''::text, ''furniture''::text, ''home''::text, ''cafe''::text, ''petShop''::text, ''fitness''::text, ''gas''::text, ''carwash''::text, ''perfumes''::text, ''spices''::text, ''dairy''::text, ''accessories''::text, ''butcher''::text, ''vegetables''::text, ''service''::text, ''home_services''::text, ''plumbing''::text, ''electrical''::text, ''cleaning''::text, ''handyman''::text, ''carpentry''::text, ''ac_maintenance''::text, ''painting''::text, ''pest_control''::text, ''appliance_repair''::text, ''doctor''::text, ''clinic''::text, ''other''::text, ''juice_shop''::text, ''advertising''::text])))';
BEGIN
  SELECT pg_get_constraintdef(oid) INTO v_def FROM pg_constraint
   WHERE conname = 'merchants_type_check' AND conrelid = 'public.merchants'::regclass;
  IF v_def IS NULL THEN
    RAISE EXCEPTION 'shop_types_registry: merchants_type_check is missing - schema drift, aborting before any mutation';
  END IF;
  IF v_def <> c_check THEN
    RAISE EXCEPTION 'shop_types_registry: merchants_type_check drifted from the 1207 post-image, aborting before any mutation. live: %', v_def;
  END IF;

  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public.is_cashier_type(text)'::regprocedure;
  IF v_src IS NULL OR md5(v_src) <> '87bf45152b4624621729ad8163d3641f' OR length(v_src) <> 377 THEN
    RAISE EXCEPTION 'shop_types_registry: is_cashier_type drifted from the 1207 body (md5 %, length %), aborting', md5(v_src), length(v_src);
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public.is_simple_service_type(text)'::regprocedure;
  IF v_src IS NULL OR md5(v_src) <> '4a6a2508321d151d4499743207c2fb81' OR length(v_src) <> 266 THEN
    RAISE EXCEPTION 'shop_types_registry: is_simple_service_type drifted from the 445 body (md5 %, length %), aborting', md5(v_src), length(v_src);
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public.cashier_create_shop(text, text)'::regprocedure;
  -- This pre-check refuses a body that is not 1381's, and it stays a refusal on purpose: 1444 replaces this
  -- two-argument door with a wrapper that adds the ownership parameter, so re-applying 1387 under a live 1444
  -- would write 1387's body back over that door and silently drop the ownership fix. Refusing is the correct
  -- answer; the message says so in words, because a refusal that does not explain itself gets routed around.
  IF v_src IS NOT NULL AND md5(v_src) = '8bb0b09c7ecc4b362a5df3420794709e' AND length(v_src) = 355 THEN
    RAISE EXCEPTION 'shop_types_registry: this database already runs 1444, which supersedes 1387 at the two-argument cashier_create_shop(text, text) - that door is now 1444''s wrapper carrying the shop-owner parameter. Re-applying 1387 would replace the door with 1387''s body and silently lose the ownership fix (a shop created through the cashier would again belong to whoever pressed the button). Nothing has been changed. The sequence that works: roll 1444 back - its rollback restores this file''s body and records the rollback - apply the block in numeric order, then re-apply 1444, which has no pre-check on 1387 and puts the ownership fix back at this door.';
  END IF;
  IF v_src IS NULL OR md5(v_src) <> '98e08ceaa4d48c3b686351beda95acc4' OR length(v_src) <> 2778 THEN
    RAISE EXCEPTION 'shop_types_registry: cashier_create_shop drifted from the 1381 body (md5 %, length %), aborting', md5(v_src), length(v_src);
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public.admin_decide_shop_type_request(uuid, boolean, text, text)'::regprocedure;
  IF v_src IS NULL OR md5(v_src) <> '3ea086ba44c8aa8fd4334f72bc29776b' OR length(v_src) <> 3211 THEN
    RAISE EXCEPTION 'shop_types_registry: admin_decide_shop_type_request drifted from the 1381 body (md5 %, length %), aborting', md5(v_src), length(v_src);
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public.merchant_apply_preset(text, uuid)'::regprocedure;
  IF v_src IS NULL OR md5(v_src) <> 'f9a642abd5ff6592503fdcbc7ea30857' OR length(v_src) <> 4628 THEN
    RAISE EXCEPTION 'shop_types_registry: merchant_apply_preset drifted from the 446 body (md5 %, length %), aborting', md5(v_src), length(v_src);
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public.merchant_remove_preset(text, uuid)'::regprocedure;
  IF v_src IS NULL OR md5(v_src) <> '3b379dc1fdb7d04b707311947d56402a' OR length(v_src) <> 3333 THEN
    RAISE EXCEPTION 'shop_types_registry: merchant_remove_preset drifted from the 446 body (md5 %, length %), aborting', md5(v_src), length(v_src);
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public._valid_permission(text)'::regprocedure;
  IF v_src IS NULL OR md5(v_src) <> '6de15e4551652f368c5cf18f79f1d9b9' OR length(v_src) <> 1152 THEN
    RAISE EXCEPTION 'shop_types_registry: _valid_permission drifted from the 1366 body (md5 %, length %), aborting', md5(v_src), length(v_src);
  END IF;

  -- The partition functions become STABLE. An index expression or a
  -- check constraint depending on their IMMUTABLE promise would be
  -- silently invalidated by that change, so refuse loudly instead;
  -- the design's fallback (regenerating the bodies per registry
  -- change) is the documented alternative if this ever fires.
  SELECT count(*) INTO v_deps
    FROM pg_depend d
    JOIN pg_class c ON c.oid = d.objid AND d.classid = 'pg_class'::regclass
   WHERE d.refobjid IN ('public.is_cashier_type(text)'::regprocedure::oid,
                        'public.is_simple_service_type(text)'::regprocedure::oid)
     AND c.relkind = 'i';
  IF v_deps > 0 THEN
    RAISE EXCEPTION 'shop_types_registry: % index(es) depend on the partition functions; volatility change refused', v_deps;
  END IF;
  SELECT count(*) INTO v_deps
    FROM pg_depend d
   WHERE d.refobjid IN ('public.is_cashier_type(text)'::regprocedure::oid,
                        'public.is_simple_service_type(text)'::regprocedure::oid)
     AND d.classid = 'pg_constraint'::regclass;
  IF v_deps > 0 THEN
    RAISE EXCEPTION 'shop_types_registry: % constraint(s) depend on the partition functions; volatility change refused', v_deps;
  END IF;

  IF to_regclass('public.shop_types') IS NOT NULL
     OR to_regclass('public.shop_type_presets') IS NOT NULL
     OR to_regprocedure('public.shop_types_list(text)') IS NOT NULL
     OR to_regprocedure('public.admin_upsert_shop_type(text,text,text,text,text,text,integer,boolean,boolean,text,text[],text,text[])') IS NOT NULL THEN
    RAISE EXCEPTION 'shop_types_registry: registry objects already exist; aborting';
  END IF;
  IF to_regclass('public.shop_type_requests') IS NULL
     OR to_regclass('public.catalog_categories') IS NULL
     OR to_regprocedure('public.cashier_create_shop_with_type_request(text,text)') IS NULL THEN
    RAISE EXCEPTION 'shop_types_registry: 1381 request objects or catalog_categories missing - schema drift, aborting';
  END IF;
  IF to_regprocedure('public._medicine_category_match(text)') IS NULL THEN
    RAISE EXCEPTION 'shop_types_registry: 1366 medicine category arm missing - schema drift, aborting';
  END IF;
  IF (SELECT count(*) FROM information_schema.columns
       WHERE table_schema = 'public' AND table_name = 'catalog_categories'
         AND column_name IN ('name','name_ar','name_en','merchant_type','icon',
                             'icon_name','color_code','sort_order','is_active','is_visible')) <> 10 THEN
    RAISE EXCEPTION 'shop_types_registry: catalog_categories columns drifted from the shape the category sync writes, aborting';
  END IF;
END
$pre$;

-- ─── 1. the registry ─────────────────────────────────────────────────
CREATE TABLE public.shop_types (
  key text NOT NULL,
  surface text NOT NULL,
  name_ar text NOT NULL,
  name_en text NOT NULL,
  icon_name text,
  color_code text,
  sort_order integer DEFAULT 0 NOT NULL,
  is_active boolean DEFAULT true NOT NULL,
  customer_visible boolean DEFAULT true NOT NULL,
  gate_kind text DEFAULT 'none'::text NOT NULL,
  default_unit_kinds text[] DEFAULT '{}'::text[] NOT NULL,
  preset_key text,
  pos_known_units text[] DEFAULT '{}'::text[] NOT NULL,
  created_via text DEFAULT 'seed'::text NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  updated_at timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT shop_types_pkey PRIMARY KEY (key),
  CONSTRAINT shop_types_surface_check CHECK ((surface = ANY (ARRAY['cashier'::text, 'simple_service'::text]))),
  CONSTRAINT shop_types_name_ar_check CHECK ((btrim(name_ar) <> ''::text)),
  CONSTRAINT shop_types_name_en_check CHECK ((btrim(name_en) <> ''::text)),
  CONSTRAINT shop_types_gate_kind_check CHECK ((gate_kind = ANY (ARRAY['none'::text, 'pharmacy_license'::text]))),
  CONSTRAINT shop_types_created_via_check CHECK ((created_via = ANY (ARRAY['seed'::text, 'admin_request'::text]))),
  -- New keys are lowercase snake_case. 'petShop' is the one inherited
  -- spelling (1207) and stays byte-for-byte: renaming it would break
  -- the customer enum and every stored merchant.
  CONSTRAINT shop_types_key_shape CHECK (((key = 'petShop'::text) OR (key ~ '^[a-z][a-z0-9_]*$'::text))),
  -- Default selling units speak 704's vocabulary and nothing else.
  CONSTRAINT shop_types_unit_kinds_check CHECK ((default_unit_kinds <@ ARRAY['weight'::text, 'money'::text, 'bundle'::text, 'piece'::text, 'pack'::text, 'carton'::text, 'liter'::text]))
);

CREATE TABLE public.shop_type_presets (
  preset_key text NOT NULL,
  shop_type_key text NOT NULL,
  payload jsonb NOT NULL,
  is_active boolean DEFAULT true NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  updated_at timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT shop_type_presets_pkey PRIMARY KEY (preset_key),
  CONSTRAINT shop_type_presets_key_shape CHECK ((preset_key ~ '^[a-z][a-z0-9_]*$'::text)),
  CONSTRAINT shop_type_presets_payload_shape CHECK ((jsonb_typeof(payload) = 'object'::text AND jsonb_typeof(payload -> 'products'::text) = 'array'::text)),
  CONSTRAINT shop_type_presets_shop_type_fkey FOREIGN KEY (shop_type_key) REFERENCES public.shop_types(key)
);

ALTER TABLE public.shop_types ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.shop_type_presets ENABLE ROW LEVEL SECURITY;

-- Catalog data: anyone may read, nobody writes directly. Every write
-- goes through a SECURITY DEFINER RPC that checks SHOP_TYPES_MANAGE,
-- the same shape as the 1355 license tables with the read opened
-- because this data is a public catalog, not a secret.
CREATE POLICY shop_types_public_read ON public.shop_types
  FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY shop_type_presets_public_read ON public.shop_type_presets
  FOR SELECT TO anon, authenticated USING (true);

REVOKE ALL ON TABLE public.shop_types FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.shop_types TO anon, authenticated;
REVOKE ALL ON TABLE public.shop_type_presets FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.shop_type_presets TO anon, authenticated;

-- ─── 2. seed: the 46 inherited keys, verbatim ────────────────────────
INSERT INTO public.shop_types
  (key, surface, name_ar, name_en, icon_name, color_code, sort_order,
   is_active, customer_visible, gate_kind, default_unit_kinds, preset_key,
   pos_known_units, created_via)
VALUES
  ('grocery','cashier','بقالة','Grocery','shopping_basket','#43A047',10,true,true,'none',ARRAY['piece','pack'],NULL,ARRAY['piece','kg','g','litre','pack'],'seed'),
  ('supermarket','cashier','سوبر ماركت','Supermarket','store','#2E7D32',20,true,true,'none',ARRAY['piece','pack'],NULL,ARRAY['piece','kg','g','litre','pack'],'seed'),
  ('restaurant','cashier','مطعم','Restaurant','restaurant','#E65100',30,true,true,'none',ARRAY['piece','pack'],NULL,ARRAY['piece','kg','g','litre','pack'],'seed'),
  ('cafe','cashier','كافيه','Cafe','local_cafe','#6D4C41',40,true,true,'none',ARRAY['piece','pack'],'cafe',ARRAY['piece','kg','g','litre','pack'],'seed'),
  ('bakery','cashier','مخبز','Bakery','bakery_dining','#AD6800',50,true,true,'none',ARRAY['piece','pack'],NULL,ARRAY['piece','kg','g','litre','pack'],'seed'),
  ('sweets','cashier','حلواني','Sweets','cake','#C2185B',60,true,true,'none',ARRAY['piece','pack'],NULL,ARRAY['piece','kg','g','litre','pack'],'seed'),
  ('butcher','cashier','جزارة','Butcher','restaurant','#B71C1C',70,true,true,'none',ARRAY['weight','money','bundle','piece'],NULL,ARRAY['piece','kg','g','litre','pack'],'seed'),
  ('meat','cashier','لحوم','Meat','set_meal','#C62828',80,true,true,'none',ARRAY['weight','money','bundle','piece'],NULL,ARRAY['piece','kg','g','litre','pack'],'seed'),
  ('seafood','cashier','أسماك','Seafood','set_meal','#0277BD',90,true,true,'none',ARRAY['weight','money','bundle','piece'],NULL,ARRAY['piece','kg','g','litre','pack'],'seed'),
  ('vegetables','cashier','خضار','Vegetables','eco','#558B2F',100,true,true,'none',ARRAY['weight','money','bundle','piece'],NULL,ARRAY['piece','kg','g','litre','pack'],'seed'),
  ('fruits','cashier','فاكهة','Fruits','nutrition','#EF6C00',110,true,true,'none',ARRAY['weight','money','bundle','piece'],NULL,ARRAY['piece','kg','g','litre','pack'],'seed'),
  ('dairy','cashier','ألبان','Dairy','egg','#F9A825',120,true,true,'none',ARRAY['weight','money','bundle','piece'],NULL,ARRAY['piece','kg','g','litre','pack'],'seed'),
  ('spices','cashier','عطارة','Spices','soup_kitchen','#8D6E63',130,true,true,'none',ARRAY['weight','money','bundle','piece'],NULL,ARRAY['piece','kg','g','litre','pack'],'seed'),
  ('juice_shop','cashier','عصير','Juice shop','local_drink','#7CB342',140,true,true,'none',ARRAY['piece','pack'],'cafe',ARRAY['piece','kg','g','litre','pack'],'seed'),
  ('food','cashier','أكل جاهز','Ready food','fastfood','#D84315',150,true,true,'none',ARRAY['piece','pack'],NULL,ARRAY['piece','kg','g','litre','pack'],'seed'),
  ('pharmacy','cashier','صيدلية','Pharmacy','local_pharmacy','#00897B',160,true,false,'pharmacy_license',ARRAY['piece','pack'],NULL,ARRAY['piece','kg','g','litre','pack'],'seed'),
  ('electronics','cashier','إلكترونيات','Electronics','devices','#3949AB',170,true,true,'none',ARRAY['piece','pack'],NULL,ARRAY['piece','kg','g','litre','pack'],'seed'),
  ('mobile','cashier','موبايل','Mobile phones','smartphone','#5E35B1',180,true,true,'none',ARRAY['piece','pack'],NULL,ARRAY['piece','kg','g','litre','pack'],'seed'),
  ('fashion','cashier','فاشون','Fashion','checkroom','#8E24AA',190,true,true,'none',ARRAY['piece','pack'],NULL,ARRAY['piece','kg','g','litre','pack'],'seed'),
  ('clothing','cashier','ملابس','Clothing','apparel','#AD1457',200,true,true,'none',ARRAY['piece','pack'],NULL,ARRAY['piece','kg','g','litre','pack'],'seed'),
  ('shoes','cashier','أحذية','Shoes','steps','#6A1B9A',210,true,true,'none',ARRAY['piece','pack'],NULL,ARRAY['piece','kg','g','litre','pack'],'seed'),
  ('accessories','cashier','إكسسوارات','Accessories','diamond','#00838F',220,true,true,'none',ARRAY['piece','pack'],NULL,ARRAY['piece','kg','g','litre','pack'],'seed'),
  ('perfumes','cashier','عطور','Perfumes','spa','#7B1FA2',230,true,true,'none',ARRAY['piece','pack'],NULL,ARRAY['piece','kg','g','litre','pack'],'seed'),
  ('flowers','cashier','زهور','Flowers','local_florist','#E91E63',240,true,true,'none',ARRAY['piece','pack'],NULL,ARRAY['piece','kg','g','litre','pack'],'seed'),
  ('petShop','cashier','مستلزمات حيوانات','Pet shop','pets','#795548',250,true,true,'none',ARRAY['piece','pack'],NULL,ARRAY['piece','kg','g','litre','pack'],'seed'),
  ('furniture','cashier','أثاث','Furniture','chair','#4E342E',260,true,true,'none',ARRAY['piece','pack'],NULL,ARRAY['piece','kg','g','litre','pack'],'seed'),
  ('home','cashier','أدوات منزلية','Home goods','home','#546E7A',270,true,true,'none',ARRAY['piece','pack'],NULL,ARRAY['piece','kg','g','litre','pack'],'seed'),
  ('advertising','cashier','إعلانات','Advertising','campaign','#4527A0',280,true,true,'none',ARRAY['piece','pack'],NULL,ARRAY['piece','kg','g','litre','pack'],'seed'),
  ('general','cashier','محل عام','General store','storefront','#37474F',290,true,true,'none',ARRAY['piece','pack'],NULL,ARRAY['piece','kg','g','litre','pack'],'seed'),
  ('service','simple_service','خدمات','Services','handyman','#607D8B',310,true,true,'none',ARRAY[]::text[],NULL,ARRAY[]::text[],'seed'),
  ('home_services','simple_service','خدمات منزلية','Home services','home_repair_service','#607D8B',320,true,true,'none',ARRAY[]::text[],NULL,ARRAY[]::text[],'seed'),
  ('plumbing','simple_service','سباكة','Plumbing','plumbing','#607D8B',330,true,true,'none',ARRAY[]::text[],NULL,ARRAY[]::text[],'seed'),
  ('electrical','simple_service','كهرباء','Electrical','electrical_services','#607D8B',340,true,true,'none',ARRAY[]::text[],NULL,ARRAY[]::text[],'seed'),
  ('cleaning','simple_service','تنظيف','Cleaning','cleaning_services','#607D8B',350,true,true,'none',ARRAY[]::text[],NULL,ARRAY[]::text[],'seed'),
  ('handyman','simple_service','صيانة منزلية','Handyman','handyman','#607D8B',360,true,true,'none',ARRAY[]::text[],NULL,ARRAY[]::text[],'seed'),
  ('carpentry','simple_service','نجارة','Carpentry','carpenter','#607D8B',370,true,true,'none',ARRAY[]::text[],NULL,ARRAY[]::text[],'seed'),
  ('ac_maintenance','simple_service','صيانة تكييف','AC maintenance','ac_unit','#607D8B',380,true,true,'none',ARRAY[]::text[],NULL,ARRAY[]::text[],'seed'),
  ('painting','simple_service','دهانات','Painting','format_paint','#607D8B',390,true,true,'none',ARRAY[]::text[],NULL,ARRAY[]::text[],'seed'),
  ('pest_control','simple_service','مكافحة حشرات','Pest control','pest_control','#607D8B',400,true,true,'none',ARRAY[]::text[],NULL,ARRAY[]::text[],'seed'),
  ('appliance_repair','simple_service','صيانة أجهزة','Appliance repair','home_repair_service','#607D8B',410,true,true,'none',ARRAY[]::text[],NULL,ARRAY[]::text[],'seed'),
  ('doctor','simple_service','طبيب','Doctor','medical_services','#607D8B',420,true,true,'none',ARRAY[]::text[],NULL,ARRAY[]::text[],'seed'),
  ('clinic','simple_service','عيادة','Clinic','local_hospital','#607D8B',430,true,true,'none',ARRAY[]::text[],NULL,ARRAY[]::text[],'seed'),
  ('fitness','simple_service','لياقة بدنية','Fitness','fitness_center','#607D8B',440,true,true,'none',ARRAY[]::text[],NULL,ARRAY[]::text[],'seed'),
  ('gas','simple_service','غاز','Gas','local_gas_station','#607D8B',450,true,true,'none',ARRAY[]::text[],NULL,ARRAY[]::text[],'seed'),
  ('carwash','simple_service','غسيل سيارات','Car wash','local_car_wash','#607D8B',460,true,true,'none',ARRAY[]::text[],NULL,ARRAY[]::text[],'seed'),
  ('other','simple_service','أخرى','Other','more_horiz','#607D8B',470,true,true,'none',ARRAY[]::text[],NULL,ARRAY[]::text[],'seed');

-- 446's cafe catalog, moved as data: same six products, same two
-- modifier groups on every drink, same prices. juice_shop points at
-- the same preset_key, which is how 446's ('cafe','juice_shop')
-- match survives the generalization.
INSERT INTO public.shop_type_presets (preset_key, shop_type_key, payload, is_active)
VALUES ('cafe', 'cafe', '{
  "products": [
    {"key":"espresso","name":"Espresso","name_ar":"إسبريسو","price":25},
    {"key":"latte","name":"Latte","name_ar":"لاتيه","price":35},
    {"key":"cappuccino","name":"Cappuccino","name_ar":"كابتشينو","price":35},
    {"key":"orange_juice","name":"Fresh Orange Juice","name_ar":"عصير برتقال طازج","price":30},
    {"key":"mango_juice","name":"Mango Juice","name_ar":"عصير مانجو","price":35},
    {"key":"mint_lemonade","name":"Mint Lemonade","name_ar":"ليمون بالنعناع","price":28}
  ],
  "groups": [
    {"key":"size","name":"Size","name_ar":"الحجم","min":1,"max":1,"mods":[
      {"key":"small","name":"Small","name_ar":"صغير","delta":0},
      {"key":"medium","name":"Medium","name_ar":"وسط","delta":10},
      {"key":"large","name":"Large","name_ar":"كبير","delta":15}]},
    {"key":"extras","name":"Extras","name_ar":"إضافات","min":0,"max":3,"mods":[
      {"key":"shot","name":"Extra shot","name_ar":"شوت إضافي","delta":8},
      {"key":"cream","name":"Whipped cream","name_ar":"كريمة مخفوقة","delta":10},
      {"key":"caramel","name":"Caramel","name_ar":"كراميل","delta":6}]}
  ]
}'::jsonb, true);

-- ─── 3. prove the seed equals the old partition, then bind by FK ─────
DO $equiv$
DECLARE
  v_bad text;
  c_cashier constant text[] := ARRAY[
    'food','restaurant','cafe','juice_shop','bakery','sweets','grocery',
    'supermarket','pharmacy','fruits','vegetables','butcher','meat','seafood',
    'dairy','spices','general','electronics','mobile','fashion','clothing',
    'shoes','accessories','perfumes','flowers','petShop','furniture','home',
    'advertising'];
  c_simple constant text[] := ARRAY[
    'service','home_services','plumbing','electrical','cleaning','handyman',
    'carpentry','ac_maintenance','painting','pest_control',
    'appliance_repair','doctor','clinic','other','gas','carwash','fitness'];
BEGIN
  SELECT string_agg(k, ', ') INTO v_bad FROM (
    (SELECT unnest(c_cashier) AS k EXCEPT SELECT key FROM public.shop_types WHERE surface = 'cashier')
    UNION ALL
    (SELECT key FROM public.shop_types WHERE surface = 'cashier' EXCEPT SELECT unnest(c_cashier))
    UNION ALL
    (SELECT unnest(c_simple) AS k EXCEPT SELECT key FROM public.shop_types WHERE surface = 'simple_service')
    UNION ALL
    (SELECT key FROM public.shop_types WHERE surface = 'simple_service' EXCEPT SELECT unnest(c_simple))
  ) d;
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'shop_types_registry: seed partition disagrees with 1207/445 on: %', v_bad;
  END IF;

  -- Every live merchant type must exist in the registry before the FK
  -- can stand. The 46 cover the CHECK, so this is a proof, not a data
  -- repair: a value outside the registry aborts and names itself.
  SELECT string_agg(DISTINCT m.type, ', ') INTO v_bad
    FROM public.merchants m
   WHERE m.type IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM public.shop_types st WHERE st.key = m.type);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'shop_types_registry: live merchant types missing from the registry: %', v_bad;
  END IF;
END
$equiv$;

ALTER TABLE public.merchants DROP CONSTRAINT merchants_type_check;
ALTER TABLE public.merchants ADD CONSTRAINT merchants_type_fkey
  FOREIGN KEY (type) REFERENCES public.shop_types(key);

-- ─── 4. the partition reads the registry now ─────────────────────────
CREATE OR REPLACE FUNCTION public.is_cashier_type(p_type text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SECURITY INVOKER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.shop_types st
     WHERE st.key = p_type AND st.surface = 'cashier');
$function$;

CREATE OR REPLACE FUNCTION public.is_simple_service_type(p_type text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SECURITY INVOKER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.shop_types st
     WHERE st.key = p_type AND st.surface = 'simple_service');
$function$;

REVOKE EXECUTE ON FUNCTION public.is_cashier_type(text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.is_simple_service_type(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.is_cashier_type(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_simple_service_type(text) TO authenticated;

-- ─── 5. SHOP_TYPES_MANAGE joins the permission vocabulary ────────────
CREATE OR REPLACE FUNCTION public._valid_permission(p_permission text)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 1387: the 51-code list 1366 installed, re-emitted whole, plus
  -- SHOP_TYPES_MANAGE. Owner-only to grant by the 603 inversion.
  SELECT p_permission IN (
    'ADMIN_CREATE', 'ADMIN_ASSIGN', 'ADMIN_ROLE_ASSIGN', 'ADMIN_REGION_ASSIGN',
    'ADMIN_SUPERVISOR_ASSIGN', 'ADMIN_SUSPEND',
    'MEMBER_VIEW', 'MEMBER_VIEW_LOCATION', 'MEMBER_VIEW_CHAT_HISTORY',
    'MEMBER_VIEW_COMPLAINTS', 'MEMBER_VIEW_TIMELINE', 'MEMBER_VIEW_DOCUMENTS',
    'MEMBER_MODERATE', 'MEMBER_WARN', 'MEMBER_RESTRICT', 'MEMBER_SUSPEND',
    'MEMBER_BAN', 'MEMBER_DELETE',
    'EMERGENCY_VIEW', 'EMERGENCY_AUDIO',
    'OFFER_CREATE', 'OFFER_REVIEW', 'OFFER_APPROVE', 'OFFER_PUBLISH',
    'PLATFORM_REVENUE',
    'FINANCIAL_VIEW', 'FINANCIAL_SETTLEMENT_APPROVE', 'FINANCIAL_TOPUP_APPROVE', 'FINANCIAL_WALLET_MANAGE', 'FINANCIAL_COLLECT',
    'ORDER_VIEW', 'ORDER_MANAGE', 'ORDER_DISPATCH', 'ORDER_CANCEL',
    'MERCHANT_VIEW', 'MERCHANT_APPROVE', 'MERCHANT_SUSPEND', 'MERCHANT_EDIT',
    'DRIVER_VIEW', 'DRIVER_APPROVE', 'DRIVER_VERIFY', 'DRIVER_SUSPEND',
    'ESCALATION_VIEW', 'ESCALATION_RESOLVE',
    'SETTINGS_VIEW', 'SETTINGS_EDIT',
    'AUDIT_LOG_VIEW', 'ANALYTICS_VIEW',
    'VERIFICATION_GRANT', 'PHARMACY_LICENSE_APPROVE', 'SHOP_TYPES_MANAGE' /* 1387 */
  );
$function$;

-- ─── 6. customer category follows the registry ───────────────────────
CREATE OR REPLACE FUNCTION public._sync_shop_type_category(p_key text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_st public.shop_types%ROWTYPE;
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock(hashtext('shop_type_category:' || p_key)::bigint);
  SELECT * INTO v_st FROM public.shop_types WHERE key = p_key;
  IF NOT FOUND THEN
    RETURN;
  END IF;
  -- A live, customer-visible cashier type owns an active browse
  -- category, so a newly approved type appears to customers with no
  -- app release. Anything else hides the chip; the shops themselves
  -- are untouched (1366's pharmacy hiding outranks this either way).
  -- catalog_categories carries the legacy single-name shape beside the
  -- localized columns (000_baseline: name NOT NULL, no updated_at), so
  -- the sync writes both projections and never touches updated_at.
  -- Pharmacy exception, absolute: the sync never activates a
  -- category for a pharmacy_license-gated type, nor for the
  -- 'pharmacy' key itself if its gate declaration were cleared -
  -- an active pharmacy catalog category is the exact state 431
  -- retired, and offers join this table on is_active. Registry
  -- flags open no pharmacy surface; 1355/1366 stay governor (T5).
  IF v_st.surface = 'cashier' AND v_st.is_active AND v_st.customer_visible
     AND v_st.gate_kind <> 'pharmacy_license' AND v_st.key <> 'pharmacy' THEN
    UPDATE public.catalog_categories
       SET name = v_st.name_ar,
           name_ar = v_st.name_ar,
           name_en = v_st.name_en,
           icon = v_st.icon_name,
           icon_name = v_st.icon_name,
           color_code = v_st.color_code,
           sort_order = v_st.sort_order,
           is_active = true,
           is_visible = true
     WHERE merchant_type = p_key;
    IF NOT FOUND THEN
      INSERT INTO public.catalog_categories
        (name, name_ar, name_en, merchant_type, icon, icon_name, color_code,
         sort_order, is_active, is_visible)
      VALUES
        (v_st.name_ar, v_st.name_ar, v_st.name_en, p_key, v_st.icon_name,
         v_st.icon_name, v_st.color_code, v_st.sort_order, true, true);
    END IF;
  ELSE
    UPDATE public.catalog_categories
       SET is_active = false
     WHERE merchant_type = p_key;
  END IF;
END;
$function$;
REVOKE ALL ON FUNCTION public._sync_shop_type_category(text) FROM PUBLIC, anon, authenticated;

-- ─── 7. reads ────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.shop_types_list(p_surface text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SECURITY INVOKER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF p_surface IS NOT NULL AND p_surface NOT IN ('cashier', 'simple_service') THEN
    RAISE EXCEPTION 'Invalid shop type surface: %', p_surface;
  END IF;
  RETURN (
    SELECT COALESCE(jsonb_agg(entry ORDER BY sort_order, key), '[]'::jsonb)
      FROM (
        SELECT jsonb_build_object(
                 'key', st.key,
                 'surface', st.surface,
                 'name_ar', st.name_ar,
                 'name_en', st.name_en,
                 'icon_name', st.icon_name,
                 'color_code', st.color_code,
                 'sort_order', st.sort_order,
                 'customer_visible', st.customer_visible,
                 'gate_kind', st.gate_kind,
                 'default_unit_kinds', st.default_unit_kinds,
                 'preset_key', st.preset_key,
                 'pos_known_units', st.pos_known_units) AS entry,
               st.sort_order, st.key
          FROM public.shop_types st
         WHERE st.is_active
           AND (p_surface IS NULL OR st.surface = p_surface)
      ) s
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.shop_types_list(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.shop_types_list(text) TO anon, authenticated;

CREATE OR REPLACE FUNCTION public.admin_list_shop_types()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not authenticated' USING ERRCODE = '28000';
  END IF;
  IF NOT public.admin_has_permission('SHOP_TYPES_MANAGE') THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  RETURN (
    SELECT COALESCE(jsonb_agg(entry ORDER BY sort_order, key), '[]'::jsonb)
      FROM (
        SELECT jsonb_build_object(
                 'key', st.key,
                 'surface', st.surface,
                 'name_ar', st.name_ar,
                 'name_en', st.name_en,
                 'icon_name', st.icon_name,
                 'color_code', st.color_code,
                 'sort_order', st.sort_order,
                 'is_active', st.is_active,
                 'customer_visible', st.customer_visible,
                 'gate_kind', st.gate_kind,
                 'default_unit_kinds', st.default_unit_kinds,
                 'preset_key', st.preset_key,
                 'pos_known_units', st.pos_known_units,
                 'created_via', st.created_via,
                 'merchants_count', (SELECT count(*) FROM public.merchants m WHERE m.type = st.key),
                 'created_at', st.created_at,
                 'updated_at', st.updated_at) AS entry,
               st.sort_order, st.key
          FROM public.shop_types st
      ) s
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_list_shop_types() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_shop_types() TO authenticated, service_role;

-- ─── 8. registry writes ──────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_upsert_shop_type(
  p_key text, p_surface text, p_name_ar text, p_name_en text,
  p_icon_name text DEFAULT NULL, p_color_code text DEFAULT NULL,
  p_sort_order integer DEFAULT 0, p_is_active boolean DEFAULT true,
  p_customer_visible boolean DEFAULT true, p_gate_kind text DEFAULT 'none',
  p_default_unit_kinds text[] DEFAULT '{}', p_preset_key text DEFAULT NULL,
  p_pos_known_units text[] DEFAULT '{}')
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_key text := btrim(COALESCE(p_key, ''));
  v_old public.shop_types%ROWTYPE;
  v_created boolean;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not authenticated' USING ERRCODE = '28000';
  END IF;
  IF NOT public.admin_has_permission('SHOP_TYPES_MANAGE') THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF v_key <> 'petShop' AND v_key !~ '^[a-z][a-z0-9_]*$' THEN
    RAISE EXCEPTION 'Invalid shop type key: %', COALESCE(p_key, '(null)');
  END IF;
  -- A key that names medicine is refused outright. 721 auto-fills a
  -- product's empty category from the merchant type, and 1366 R3
  -- exempts exactly that auto-fill value from the medicine
  -- definition - so a new type keyed 'medicine_shop' (or 'drug_*',
  -- 'pharmacy_*') would make its merchants' auto-filled products
  -- read as non-medicine and open unlicensed medicine sales to
  -- customers. The mirror is 1366's own predicate, not a copy of
  -- its patterns. 'pharmacy' is the one exception: it is the
  -- licensed type itself, gated by the 1355/1366 merchant arms,
  -- and the auto-fill exemption exists for it.
  IF v_key <> 'pharmacy' AND public._medicine_category_match(v_key) THEN
    RAISE EXCEPTION 'Shop type key % matches the medicine category pattern and is refused', v_key;
  END IF;
  IF p_surface NOT IN ('cashier', 'simple_service') THEN
    RAISE EXCEPTION 'Invalid shop type surface: %', COALESCE(p_surface, '(null)');
  END IF;
  IF btrim(COALESCE(p_name_ar, '')) = '' OR btrim(COALESCE(p_name_en, '')) = '' THEN
    RAISE EXCEPTION 'Shop type name required';
  END IF;
  IF COALESCE(p_gate_kind, 'none') NOT IN ('none', 'pharmacy_license') THEN
    RAISE EXCEPTION 'Invalid gate kind: %', p_gate_kind;
  END IF;
  IF NOT (COALESCE(p_default_unit_kinds, '{}'::text[])
          <@ ARRAY['weight','money','bundle','piece','pack','carton','liter']) THEN
    RAISE EXCEPTION 'Unknown selling unit kind';
  END IF;
  IF p_preset_key IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM public.shop_type_presets pr WHERE pr.preset_key = p_preset_key) THEN
    RAISE EXCEPTION 'unknown preset';
  END IF;

  -- Surface is the partition identity, not a bundle knob: flipping
  -- it on an existing key would instantly reclassify every running
  -- shop of that type (the 445 staff gates read is_cashier_type
  -- live), which design 2.7 forbids - bundle edits affect new
  -- creations only. Reclassification goes through a new key. The
  -- row lock serializes edits of an existing key, and the conflict
  -- WHERE below closes the create race (two admins creating the
  -- same new key on different surfaces in one instant).
  SELECT * INTO v_old FROM public.shop_types WHERE key = v_key FOR UPDATE;
  IF v_old.key IS NOT NULL AND v_old.surface <> p_surface THEN
    RAISE EXCEPTION 'Shop type surface is immutable for existing key %: % -> %; reclassify under a new key',
      v_key, v_old.surface, p_surface;
  END IF;

  INSERT INTO public.shop_types
    (key, surface, name_ar, name_en, icon_name, color_code, sort_order,
     is_active, customer_visible, gate_kind, default_unit_kinds, preset_key,
     pos_known_units, created_via)
  VALUES
    (v_key, p_surface, btrim(p_name_ar), btrim(p_name_en), p_icon_name, p_color_code,
     COALESCE(p_sort_order, 0), COALESCE(p_is_active, true),
     COALESCE(p_customer_visible, true), COALESCE(p_gate_kind, 'none'),
     COALESCE(p_default_unit_kinds, '{}'::text[]), p_preset_key,
     COALESCE(p_pos_known_units, '{}'::text[]), 'admin_request')
  ON CONFLICT (key) DO UPDATE SET
     name_ar = EXCLUDED.name_ar,
     name_en = EXCLUDED.name_en,
     icon_name = EXCLUDED.icon_name,
     color_code = EXCLUDED.color_code,
     sort_order = EXCLUDED.sort_order,
     is_active = EXCLUDED.is_active,
     customer_visible = EXCLUDED.customer_visible,
     gate_kind = EXCLUDED.gate_kind,
     default_unit_kinds = EXCLUDED.default_unit_kinds,
     preset_key = EXCLUDED.preset_key,
     pos_known_units = EXCLUDED.pos_known_units,
     updated_at = now()
  WHERE shop_types.surface = EXCLUDED.surface
  RETURNING (xmax = 0) INTO v_created;
  IF v_created IS NULL THEN
    RAISE EXCEPTION 'Shop type surface is immutable for existing key %; reclassify under a new key',
      v_key;
  END IF;

  PERFORM public._sync_shop_type_category(v_key);
  PERFORM public.log_admin_action(
    'SHOP_TYPE_UPSERTED', 'shop_types', v_key,
    CASE WHEN v_old.key IS NULL THEN NULL ELSE to_jsonb(v_old) END,
    jsonb_build_object('key', v_key, 'surface', p_surface,
                       'is_active', COALESCE(p_is_active, true),
                       'customer_visible', COALESCE(p_customer_visible, true),
                       'gate_kind', COALESCE(p_gate_kind, 'none'),
                       'preset_key', p_preset_key, 'created', v_created),
    NULL, NULL);
  RETURN jsonb_build_object('ok', true, 'key', v_key, 'created', v_created);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_upsert_shop_type(text, text, text, text, text, text, integer, boolean, boolean, text, text[], text, text[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_upsert_shop_type(text, text, text, text, text, text, integer, boolean, boolean, text, text[], text, text[]) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_upsert_shop_type_preset(
  p_preset_key text, p_shop_type_key text, p_payload jsonb,
  p_is_active boolean DEFAULT true)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_prod jsonb;
  v_grp jsonb;
  v_mod jsonb;
  v_created boolean;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not authenticated' USING ERRCODE = '28000';
  END IF;
  IF NOT public.admin_has_permission('SHOP_TYPES_MANAGE') THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF btrim(COALESCE(p_preset_key, '')) !~ '^[a-z][a-z0-9_]*$' THEN
    RAISE EXCEPTION 'Invalid preset key: %', COALESCE(p_preset_key, '(null)');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.shop_types st WHERE st.key = p_shop_type_key) THEN
    RAISE EXCEPTION 'UNKNOWN_SHOP_TYPE: %', COALESCE(p_shop_type_key, '(null)');
  END IF;
  IF jsonb_typeof(p_payload) <> 'object'
     OR jsonb_typeof(p_payload -> 'products') <> 'array' THEN
    RAISE EXCEPTION 'Invalid preset payload';
  END IF;
  FOR v_prod IN SELECT value FROM jsonb_array_elements(p_payload -> 'products') LOOP
    IF btrim(COALESCE(v_prod ->> 'key', '')) = ''
       OR btrim(COALESCE(v_prod ->> 'name', '')) = ''
       OR (v_prod ->> 'price') IS NULL
       OR (v_prod ->> 'price')::numeric < 0 THEN
      RAISE EXCEPTION 'Invalid preset payload';
    END IF;
  END LOOP;
  FOR v_grp IN SELECT value FROM jsonb_array_elements(COALESCE(p_payload -> 'groups', '[]'::jsonb)) LOOP
    IF btrim(COALESCE(v_grp ->> 'key', '')) = ''
       OR btrim(COALESCE(v_grp ->> 'name', '')) = ''
       OR jsonb_typeof(COALESCE(v_grp -> 'mods', '[]'::jsonb)) <> 'array' THEN
      RAISE EXCEPTION 'Invalid preset payload';
    END IF;
    FOR v_mod IN SELECT value FROM jsonb_array_elements(COALESCE(v_grp -> 'mods', '[]'::jsonb)) LOOP
      IF btrim(COALESCE(v_mod ->> 'key', '')) = ''
         OR btrim(COALESCE(v_mod ->> 'name', '')) = ''
         OR (v_mod ->> 'delta') IS NULL THEN
        RAISE EXCEPTION 'Invalid preset payload';
      END IF;
    END LOOP;
  END LOOP;

  INSERT INTO public.shop_type_presets (preset_key, shop_type_key, payload, is_active)
  VALUES (btrim(p_preset_key), p_shop_type_key, p_payload, COALESCE(p_is_active, true))
  ON CONFLICT (preset_key) DO UPDATE SET
     shop_type_key = EXCLUDED.shop_type_key,
     payload = EXCLUDED.payload,
     is_active = EXCLUDED.is_active,
     updated_at = now()
  RETURNING (xmax = 0) INTO v_created;

  PERFORM public.log_admin_action(
    'SHOP_TYPE_PRESET_UPSERTED', 'shop_type_presets', btrim(p_preset_key),
    NULL,
    jsonb_build_object('preset_key', btrim(p_preset_key),
                       'shop_type_key', p_shop_type_key,
                       'is_active', COALESCE(p_is_active, true),
                       'created', v_created),
    NULL, NULL);
  RETURN jsonb_build_object('ok', true, 'preset_key', btrim(p_preset_key), 'created', v_created);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_upsert_shop_type_preset(text, text, jsonb, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_upsert_shop_type_preset(text, text, jsonb, boolean) TO authenticated, service_role;

-- ─── 9. cashier_create_shop validates against the registry ───────────
CREATE OR REPLACE FUNCTION public.cashier_create_shop(p_name text, p_type text DEFAULT 'general'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_name text;
  v_type text;
  v_shop uuid;
  v_email text;
  v_phone text;
  v_st public.shop_types%ROWTYPE;
  v_hint text;
  v_bundle jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.users u WHERE u.id = v_uid AND u.account_status = 'active') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'ACCOUNT_NOT_ACTIVE');
  END IF;

  v_name := btrim(COALESCE(p_name, ''));
  IF length(v_name) < 2 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'NAME_REQUIRED');
  END IF;
  v_name := left(v_name, 80);

  -- The registry is the whitelist now. An unknown spelling is refused
  -- as UNKNOWN_SHOP_TYPE and, when it differs from a real key only by
  -- case, the hint names that key ('petshop' -> 'petShop'): a client
  -- typo surfaces in words, it never stores 'general' and it is never
  -- silently corrected. A known simple-service type keeps 1381's
  -- TYPE_NOT_CASHIER. Those two refusals stay first; the replay below
  -- runs before the SHOP_TYPE_INACTIVE refusal, because deactivation
  -- stops new shops only - an owner who already has a shop and
  -- retries after their type was deactivated gets their shop back
  -- (1381's retry-after-lost-answer contract), never a refusal.
  v_type := btrim(COALESCE(p_type, ''));
  SELECT * INTO v_st FROM public.shop_types st WHERE st.key = v_type;
  IF NOT FOUND THEN
    SELECT st.key INTO v_hint FROM public.shop_types st
     WHERE lower(st.key) = lower(v_type)
     ORDER BY st.key
     LIMIT 1;
    RETURN jsonb_build_object('ok', false, 'reason', 'UNKNOWN_SHOP_TYPE',
                              'did_you_mean', v_hint);
  END IF;
  IF v_st.surface <> 'cashier' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'TYPE_NOT_CASHIER');
  END IF;
  v_bundle := jsonb_build_object(
    'key', v_st.key, 'surface', v_st.surface,
    'name_ar', v_st.name_ar, 'name_en', v_st.name_en,
    'icon_name', v_st.icon_name, 'color_code', v_st.color_code,
    'gate_kind', v_st.gate_kind,
    'default_unit_kinds', v_st.default_unit_kinds,
    'preset_key', v_st.preset_key,
    'pos_known_units', v_st.pos_known_units,
    'customer_visible', v_st.customer_visible);

  -- One cashier shop per account. The lock makes two concurrent taps (or a
  -- retry after a lost answer) return the same row instead of two shops.
  PERFORM pg_catalog.pg_advisory_xact_lock(hashtext('cashier_shop:' || v_uid::text)::bigint);
  -- _cashier_grant() serializes on the per-user license key, not on this one, so
  -- a payment and a creation for the same account could each read before the
  -- other committed: the grant's merchant loop would see no shop, this insert's
  -- license trigger would see no active user license, and both would commit with
  -- the shop unlicensed and LICENSE_REQUIRED forever after. Take that key too,
  -- always after the shop key, so the two paths run in one order. The grant never
  -- takes the shop key, so this order cannot deadlock.
  PERFORM pg_catalog.pg_advisory_xact_lock(hashtext('cashier_user_lic:' || v_uid::text)::bigint);
  SELECT m.id INTO v_shop
    FROM public.merchants m
   WHERE m.owner_user_id = v_uid
   ORDER BY m.created_at
   LIMIT 1;
  IF FOUND THEN
    -- A replay answers with the bundle of the type the shop actually
    -- carries, which may differ from the type the retry sent.
    SELECT * INTO v_st FROM public.shop_types st
     WHERE st.key = (SELECT m.type FROM public.merchants m WHERE m.id = v_shop);
    IF FOUND THEN
      v_bundle := jsonb_build_object(
        'key', v_st.key, 'surface', v_st.surface,
        'name_ar', v_st.name_ar, 'name_en', v_st.name_en,
        'icon_name', v_st.icon_name, 'color_code', v_st.color_code,
        'gate_kind', v_st.gate_kind,
        'default_unit_kinds', v_st.default_unit_kinds,
        'preset_key', v_st.preset_key,
        'pos_known_units', v_st.pos_known_units,
        'customer_visible', v_st.customer_visible);
    END IF;
    RETURN jsonb_build_object('ok', true, 'shop_id', v_shop, 'created', false,
                              'shop_type', v_bundle);
  END IF;

  -- No shop to replay: only now does deactivation refuse, so it
  -- stops genuinely new shops and never strands a running one.
  -- v_st still holds the requested type here (the replay branch
  -- above returns before reaching this line).
  IF NOT v_st.is_active THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'SHOP_TYPE_INACTIVE');
  END IF;

  SELECT u.email, u.phone INTO v_email, v_phone FROM public.users u WHERE u.id = v_uid;

  INSERT INTO public.merchants (owner_user_id, name, type, status, is_open, email, phone)
  VALUES (v_uid, v_name, v_type, 'pending', false, v_email, v_phone)
  RETURNING id INTO v_shop;

  -- Same label cashier_register_account() writes, so the account is a cashier
  -- account whichever call comes first.
  INSERT INTO public.cashier_accounts (user_id) VALUES (v_uid) ON CONFLICT DO NOTHING;

  RETURN jsonb_build_object('ok', true, 'shop_id', v_shop, 'created', true,
                            'shop_type', v_bundle);
END;
$function$;
REVOKE ALL ON FUNCTION public.cashier_create_shop(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_create_shop(text, text) TO authenticated;

-- ─── 10. the decision can create the type it approves ────────────────
DROP FUNCTION public.admin_decide_shop_type_request(uuid, boolean, text, text);
CREATE OR REPLACE FUNCTION public.admin_decide_shop_type_request(
  p_request_id uuid, p_approve boolean, p_type text DEFAULT NULL,
  p_note text DEFAULT NULL, p_name_ar text DEFAULT NULL,
  p_name_en text DEFAULT NULL, p_icon_name text DEFAULT NULL,
  p_color_code text DEFAULT NULL, p_sort_order integer DEFAULT NULL,
  p_default_unit_kinds text[] DEFAULT NULL, p_preset_key text DEFAULT NULL,
  p_pos_known_units text[] DEFAULT NULL, p_gate_kind text DEFAULT NULL,
  p_customer_visible boolean DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_req public.shop_type_requests%ROWTYPE;
  v_old_type text;
  v_new_type text;
  v_st public.shop_types%ROWTYPE;
  v_created_type boolean := false;
  v_note text := NULLIF(btrim(p_note), '');
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not authenticated' USING ERRCODE = '28000';
  END IF;
  IF NOT public.admin_has_permission('MERCHANT_EDIT') THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_approve IS NULL THEN
    RAISE EXCEPTION 'Decision required';
  END IF;

  SELECT * INTO v_req FROM public.shop_type_requests WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Type request not found';
  END IF;
  -- The same region scope 1035 applies to a merchant edit: deciding a
  -- type request edits the merchant, so it takes the merchant-edit scope.
  IF NOT (public._admin_write_scope(public._merchant_region_id(v_req.merchant_id))
          AND public.admin_has_row_permission('MERCHANT_EDIT', public._merchant_region_id(v_req.merchant_id))) THEN
    RAISE EXCEPTION 'Outside authorized region';
  END IF;
  IF v_req.status <> 'pending' THEN
    RAISE EXCEPTION 'Request already decided';
  END IF;

  SELECT m.type INTO v_old_type FROM public.merchants m WHERE m.id = v_req.merchant_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Merchant not found';
  END IF;

  IF p_approve THEN
    v_new_type := btrim(COALESCE(p_type, ''));
    SELECT * INTO v_st FROM public.shop_types st WHERE st.key = v_new_type;
    IF FOUND THEN
      -- Approval lands only on a live cashier type, as in 1381.
      IF v_st.surface <> 'cashier' THEN
        RAISE EXCEPTION 'Not a cashier type: %', v_new_type;
      END IF;
      IF NOT v_st.is_active THEN
        RAISE EXCEPTION 'Shop type is inactive: %', v_new_type;
      END IF;
    ELSE
      -- A key the registry does not know is created here, in this
      -- transaction: registry row, customer category, flip, close.
      -- Creating a type is registry management, so it additionally
      -- requires SHOP_TYPES_MANAGE; the merchant-edit scope above
      -- still decides whose shop may be flipped.
      IF NOT public.admin_has_permission('SHOP_TYPES_MANAGE') THEN
        RAISE EXCEPTION 'Not authorized to create shop types';
      END IF;
      IF v_new_type !~ '^[a-z][a-z0-9_]*$' THEN
        RAISE EXCEPTION 'Invalid shop type key: %', COALESCE(p_type, '(null)');
      END IF;
      -- The same medicine-key refusal as the upsert (1366 R3
      -- auto-fill exemption): a created key must never name
      -- medicine, or its shops' products escape the definition.
      IF public._medicine_category_match(v_new_type) THEN
        RAISE EXCEPTION 'Shop type key % matches the medicine category pattern and is refused', v_new_type;
      END IF;
      IF btrim(COALESCE(p_name_ar, '')) = '' OR btrim(COALESCE(p_name_en, '')) = '' THEN
        RAISE EXCEPTION 'UNKNOWN_SHOP_TYPE: % (a new type needs name_ar and name_en)', v_new_type;
      END IF;
      IF COALESCE(p_gate_kind, 'none') NOT IN ('none', 'pharmacy_license') THEN
        RAISE EXCEPTION 'Invalid gate kind: %', p_gate_kind;
      END IF;
      IF NOT (COALESCE(p_default_unit_kinds, ARRAY['piece','pack'])
              <@ ARRAY['weight','money','bundle','piece','pack','carton','liter']) THEN
        RAISE EXCEPTION 'Unknown selling unit kind';
      END IF;
      IF p_preset_key IS NOT NULL
         AND NOT EXISTS (SELECT 1 FROM public.shop_type_presets pr WHERE pr.preset_key = p_preset_key) THEN
        RAISE EXCEPTION 'unknown preset';
      END IF;
      INSERT INTO public.shop_types
        (key, surface, name_ar, name_en, icon_name, color_code, sort_order,
         is_active, customer_visible, gate_kind, default_unit_kinds, preset_key,
         pos_known_units, created_via)
      VALUES
        (v_new_type, 'cashier', btrim(p_name_ar), btrim(p_name_en), p_icon_name,
         p_color_code, COALESCE(p_sort_order, 100), true,
         COALESCE(p_customer_visible, true), COALESCE(p_gate_kind, 'none'),
         COALESCE(p_default_unit_kinds, ARRAY['piece','pack']), p_preset_key,
         COALESCE(p_pos_known_units, ARRAY['piece','kg','g','litre','pack']),
         'admin_request');
      PERFORM public._sync_shop_type_category(v_new_type);
      PERFORM public.log_admin_action(
        'SHOP_TYPE_CREATED', 'shop_types', v_new_type, NULL,
        jsonb_build_object('key', v_new_type, 'surface', 'cashier',
                           'requested_name', v_req.requested_name,
                           'request_id', v_req.id),
        v_note, NULL);
      v_created_type := true;
    END IF;

    UPDATE public.merchants
       SET type = v_new_type,
           updated_at = now()
     WHERE id = v_req.merchant_id;
    UPDATE public.shop_type_requests
       SET status = 'approved',
           approved_type = v_new_type,
           review_note = v_note,
           reviewed_by = auth.uid(),
           reviewed_at = now(),
           updated_at = now()
     WHERE id = v_req.id;
    PERFORM public.log_admin_action(
      'SHOP_TYPE_REQUEST_APPROVED', 'merchants', v_req.merchant_id::text,
      jsonb_build_object('type', v_old_type),
      jsonb_build_object('type', v_new_type, 'requested_name', v_req.requested_name,
                         'created_type', v_created_type),
      v_note, NULL);
    RETURN jsonb_build_object('request_id', v_req.id, 'status', 'approved',
                              'merchant_id', v_req.merchant_id, 'type', v_new_type,
                              'created_type', v_created_type);
  END IF;

  UPDATE public.shop_type_requests
     SET status = 'rejected',
         review_note = v_note,
         reviewed_by = auth.uid(),
         reviewed_at = now(),
         updated_at = now()
   WHERE id = v_req.id;
  PERFORM public.log_admin_action(
    'SHOP_TYPE_REQUEST_REJECTED', 'merchants', v_req.merchant_id::text,
    jsonb_build_object('type', v_old_type),
    jsonb_build_object('type', v_old_type, 'requested_name', v_req.requested_name),
    v_note, NULL);
  RETURN jsonb_build_object('request_id', v_req.id, 'status', 'rejected',
                            'merchant_id', v_req.merchant_id, 'type', v_old_type);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_decide_shop_type_request(uuid, boolean, text, text, text, text, text, text, integer, text[], text, text[], text, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_decide_shop_type_request(uuid, boolean, text, text, text, text, text, text, integer, text[], text, text[], text, boolean) TO authenticated, service_role;

-- ─── 11. presets read the registry ───────────────────────────────────
CREATE OR REPLACE FUNCTION public.merchant_apply_preset(p_preset text, p_merchant_id uuid DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_m public.merchants%ROWTYPE;
  v_preset public.shop_type_presets%ROWTYPE;
  v_type_preset text;
  v_catalog jsonb;
  v_groups jsonb;
  v_prod record;
  v_grp record;
  v_mod record;
  v_pid uuid;
  v_gid uuid;
  v_inserted int := 0;
  v_existing int := 0;
BEGIN
  -- Flag-gated (security NB-5): platform kill switch, default off. Note
  -- _resolve_owned_merchant also passes for IN-SCOPE ADMINS
  -- (is_merchant_owner semantics), so "owner-only" here is
  -- owner-or-scoped-admin -- accepted: the admin app is the control room.
  IF NOT public.feature_enabled('merchant_presets') THEN
    RAISE EXCEPTION 'presets are not enabled';
  END IF;
  v_m := public._resolve_owned_merchant(p_merchant_id);
  -- 1387: the preset catalog is data now. The refusals keep 446's
  -- words, and the type match is the merchant type's registry
  -- preset_key - 'cafe' matches cafe and juice_shop exactly as 446
  -- hardcoded, because both rows point at the cafe preset.
  SELECT * INTO v_preset FROM public.shop_type_presets pr
   WHERE pr.preset_key = p_preset AND pr.is_active;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'unknown preset';
  END IF;
  SELECT st.preset_key INTO v_type_preset FROM public.shop_types st
   WHERE st.key = v_m.type;
  IF v_type_preset IS DISTINCT FROM p_preset THEN
    RAISE EXCEPTION 'preset does not match this shop type';
  END IF;
  v_catalog := COALESCE(v_preset.payload -> 'products', '[]'::jsonb);
  v_groups := COALESCE(v_preset.payload -> 'groups', '[]'::jsonb);
  FOR v_prod IN SELECT value FROM jsonb_array_elements(v_catalog) LOOP
    INSERT INTO public.products
      (merchant_id, name, name_ar, price, stock_quantity, is_available, preset_source, preset_key)
    VALUES
      (v_m.id, v_prod.value ->> 'name', v_prod.value ->> 'name_ar',
       (v_prod.value ->> 'price')::numeric, NULL, true, p_preset, v_prod.value ->> 'key')
    ON CONFLICT (merchant_id, preset_source, preset_key) WHERE preset_source IS NOT NULL
    DO NOTHING
    RETURNING id INTO v_pid;
    IF v_pid IS NULL THEN
      SELECT p2.id INTO v_pid FROM public.products p2
       WHERE p2.merchant_id = v_m.id AND p2.preset_source = p_preset
         AND p2.preset_key = v_prod.value ->> 'key';
      v_existing := v_existing + 1;
    ELSE
      v_inserted := v_inserted + 1;
    END IF;
    -- every product: the preset's modifier groups (446 applied the
    -- same size/extras groups to every drink; the payload keeps that
    -- shape, per product)
    FOR v_grp IN SELECT value FROM jsonb_array_elements(v_groups) LOOP
      INSERT INTO public.product_modifier_groups
        (product_id, name, name_ar, is_required, max_selections, preset_source, preset_key)
      VALUES
        (v_pid, v_grp.value ->> 'name', v_grp.value ->> 'name_ar',
         ((v_grp.value ->> 'min')::int > 0), (v_grp.value ->> 'max')::int,
         p_preset, v_grp.value ->> 'key')
      ON CONFLICT (product_id, preset_source, preset_key) WHERE preset_source IS NOT NULL
      DO NOTHING
      RETURNING id INTO v_gid;
      IF v_gid IS NULL THEN
        SELECT g2.id INTO v_gid FROM public.product_modifier_groups g2
         WHERE g2.product_id = v_pid AND g2.preset_source = p_preset
           AND g2.preset_key = v_grp.value ->> 'key';
      END IF;
      FOR v_mod IN SELECT value FROM jsonb_array_elements(v_grp.value -> 'mods') LOOP
        INSERT INTO public.product_modifier_options
          (group_id, name, name_ar, price_adjustment, preset_source, preset_key)
        VALUES
          (v_gid, v_mod.value ->> 'name', v_mod.value ->> 'name_ar',
           (v_mod.value ->> 'delta')::numeric, p_preset, v_mod.value ->> 'key')
        ON CONFLICT (group_id, preset_source, preset_key) WHERE preset_source IS NOT NULL
        DO NOTHING;
      END LOOP;
    END LOOP;
  END LOOP;
  INSERT INTO public.merchant_staff_events (staff_id, merchant_id, kind, detail, actor_id)
  VALUES (NULL, v_m.id, 'preset_applied',
          jsonb_build_object('preset', p_preset, 'products_inserted', v_inserted,
                             'products_existing', v_existing),
          auth.uid());
  RETURN jsonb_build_object('ok', true, 'preset', p_preset,
                            'products_inserted', v_inserted,
                            'products_existing', v_existing);
END;
$function$;
REVOKE ALL ON FUNCTION public.merchant_apply_preset(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_apply_preset(text, uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.merchant_remove_preset(p_preset text, p_merchant_id uuid DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_m public.merchants%ROWTYPE;
  v_pid uuid;
  v_deleted int := 0;
  v_soft int := 0;
  v_detached int := 0;
  v_has_children boolean;
  v_referenced boolean;
BEGIN
  IF NOT public.feature_enabled('merchant_presets') THEN
    RAISE EXCEPTION 'presets are not enabled';
  END IF;
  v_m := public._resolve_owned_merchant(p_merchant_id);
  -- 1387: any registered preset may be removed, active or not - a
  -- deactivated preset's products must still be removable.
  IF NOT EXISTS (SELECT 1 FROM public.shop_type_presets pr WHERE pr.preset_key = p_preset) THEN
    RAISE EXCEPTION 'unknown preset';
  END IF;
  -- 1) preset marker options go (only preset_source rows)
  DELETE FROM public.product_modifier_options o
   WHERE o.preset_source = p_preset
     AND o.group_id IN (SELECT g.id FROM public.product_modifier_groups g
                         JOIN public.products pr ON pr.id = g.product_id
                        WHERE pr.merchant_id = v_m.id AND pr.preset_source = p_preset);
  -- 2) preset groups with NO owner-added options left are deleted; a
  -- preset group the owner extended keeps the owner's options and is
  -- detached (markers cleared) instead.
  DELETE FROM public.product_modifier_groups g
   WHERE g.preset_source = p_preset
     AND g.product_id IN (SELECT pr.id FROM public.products pr
                           WHERE pr.merchant_id = v_m.id AND pr.preset_source = p_preset)
     AND NOT EXISTS (SELECT 1 FROM public.product_modifier_options o
                      WHERE o.group_id = g.id);
  UPDATE public.product_modifier_groups g
     SET preset_source = NULL, preset_key = NULL
   WHERE g.preset_source = p_preset
     AND g.product_id IN (SELECT pr.id FROM public.products pr
                           WHERE pr.merchant_id = v_m.id AND pr.preset_source = p_preset);
  -- 3) products: owner-customized -> detach; FK-referenced -> soft-remove;
  -- otherwise hard delete.
  FOR v_pid IN SELECT pr.id FROM public.products pr
                WHERE pr.merchant_id = v_m.id AND pr.preset_source = p_preset LOOP
    v_has_children := EXISTS (SELECT 1 FROM public.product_modifier_groups g
                               WHERE g.product_id = v_pid);
    v_referenced := EXISTS (SELECT 1 FROM public.order_items oi WHERE oi.product_id = v_pid)
                 OR EXISTS (SELECT 1 FROM public.reviews r WHERE r.product_id = v_pid)
                 OR EXISTS (SELECT 1 FROM public.pos_stock_moves sm WHERE sm.product_id = v_pid)
                 OR EXISTS (SELECT 1 FROM public.pos_price_history ph WHERE ph.product_id = v_pid);
    IF v_has_children THEN
      UPDATE public.products SET preset_source = NULL, preset_key = NULL WHERE id = v_pid;
      v_detached := v_detached + 1;
    ELSIF v_referenced THEN
      UPDATE public.products SET preset_source = NULL, preset_key = NULL,
                                 is_available = false
       WHERE id = v_pid;
      v_soft := v_soft + 1;
    ELSE
      DELETE FROM public.products WHERE id = v_pid;
      v_deleted := v_deleted + 1;
    END IF;
  END LOOP;
  INSERT INTO public.merchant_staff_events (staff_id, merchant_id, kind, detail, actor_id)
  VALUES (NULL, v_m.id, 'preset_removed',
          jsonb_build_object('preset', p_preset, 'deleted', v_deleted,
                             'soft_removed', v_soft, 'detached', v_detached),
          auth.uid());
  RETURN jsonb_build_object('ok', true, 'preset', p_preset, 'deleted', v_deleted,
                            'soft_removed', v_soft, 'detached', v_detached);
END;
$function$;
REVOKE ALL ON FUNCTION public.merchant_remove_preset(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_remove_preset(text, uuid) TO authenticated;

-- ─── 12. postchecks ──────────────────────────────────────────────────
DO $post$
DECLARE
  v_src text;
BEGIN
  ASSERT (SELECT count(*) FROM public.shop_types) = 46,
    'shop_types_registry: registry must hold 46 rows';
  ASSERT (SELECT count(*) FROM public.shop_types WHERE surface = 'cashier') = 29,
    'shop_types_registry: cashier surface must hold 29';
  ASSERT (SELECT count(*) FROM public.shop_types WHERE surface = 'simple_service') = 17,
    'shop_types_registry: simple-service surface must hold 17';
  ASSERT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conname = 'merchants_type_fkey'
                    AND conrelid = 'public.merchants'::regclass AND contype = 'f'),
    'shop_types_registry: merchants_type_fkey missing';
  ASSERT NOT EXISTS (SELECT 1 FROM pg_constraint
                      WHERE conname = 'merchants_type_check'
                        AND conrelid = 'public.merchants'::regclass),
    'shop_types_registry: merchants_type_check must be gone';

  -- The partition answers as 1207/445 did, spot-checked at the
  -- spellings this registry exists for.
  ASSERT public.is_cashier_type('petShop'), 'shop_types_registry: petShop must be a cashier type';
  ASSERT NOT public.is_cashier_type('petshop'), 'shop_types_registry: petshop must not be a cashier type';
  ASSERT NOT public.is_cashier_type('other'), 'shop_types_registry: other must not be a cashier type';
  ASSERT public.is_simple_service_type('other'), 'shop_types_registry: other must be simple-service';
  ASSERT public.is_cashier_type('pharmacy'), 'shop_types_registry: pharmacy must be a cashier type';
  ASSERT NOT public.is_cashier_type(NULL), 'shop_types_registry: NULL must fail closed';
  ASSERT (SELECT provolatile FROM pg_proc WHERE oid = 'public.is_cashier_type(text)'::regprocedure) = 's',
    'shop_types_registry: is_cashier_type must be STABLE over the registry';

  ASSERT public._valid_permission('SHOP_TYPES_MANAGE'),
    'shop_types_registry: SHOP_TYPES_MANAGE is not a valid permission';
  ASSERT public._owner_only_permission('SHOP_TYPES_MANAGE'),
    'shop_types_registry: SHOP_TYPES_MANAGE must be owner-only to grant';
  ASSERT (SELECT gate_kind FROM public.shop_types WHERE key = 'pharmacy') = 'pharmacy_license',
    'shop_types_registry: pharmacy gate declaration missing';
  ASSERT NOT EXISTS (SELECT 1 FROM public.catalog_categories
                      WHERE merchant_type = 'pharmacy' AND is_active),
    'shop_types_registry: an active pharmacy catalog category must never exist (431)';
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public._sync_shop_type_category(text)'::regprocedure;
  ASSERT position('pharmacy_license' in v_src) > 0,
    'shop_types_registry: category sync lost its pharmacy refusal';
  ASSERT NOT EXISTS (SELECT 1 FROM public.shop_types
                      WHERE key <> 'pharmacy'
                        AND public._medicine_category_match(key)),
    'shop_types_registry: a registry key matches the medicine category pattern (1366 R3)';
  ASSERT (SELECT jsonb_array_length(payload -> 'products') FROM public.shop_type_presets
           WHERE preset_key = 'cafe') = 6,
    'shop_types_registry: cafe preset must carry 446''s six products';

  ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.shop_types'::regclass),
    'shop_types_registry: shop_types must have row security on';
  ASSERT NOT has_table_privilege('anon', 'public.shop_types', 'INSERT'),
    'shop_types_registry: anon must not write shop_types';
  ASSERT NOT has_table_privilege('authenticated', 'public.shop_types', 'UPDATE'),
    'shop_types_registry: authenticated must not write shop_types directly';
  ASSERT has_function_privilege('anon', 'public.shop_types_list(text)', 'EXECUTE'),
    'shop_types_registry: anon must read the catalog list';
  ASSERT NOT has_function_privilege('anon', 'public.admin_upsert_shop_type(text, text, text, text, text, text, integer, boolean, boolean, text, text[], text, text[])', 'EXECUTE'),
    'shop_types_registry: anon must not execute admin_upsert_shop_type';
  ASSERT NOT has_function_privilege('anon', 'public.admin_decide_shop_type_request(uuid, boolean, text, text, text, text, text, text, integer, text[], text, text[], text, boolean)', 'EXECUTE'),
    'shop_types_registry: anon must not execute admin_decide_shop_type_request';
  ASSERT NOT has_function_privilege('authenticated', 'public._sync_shop_type_category(text)', 'EXECUTE'),
    'shop_types_registry: category sync is internal';

  -- Body pins on the refusal vocabulary: an edit that drops the loud
  -- refusal or the category sync aborts the apply instead of shipping.
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.cashier_create_shop(text, text)'::regprocedure;
  ASSERT position('UNKNOWN_SHOP_TYPE' in v_src) > 0,
    'shop_types_registry: cashier_create_shop lost its UNKNOWN_SHOP_TYPE refusal';
  ASSERT position('did_you_mean' in v_src) > 0,
    'shop_types_registry: cashier_create_shop lost its spelling hint';
  ASSERT position('''TYPE_NOT_CASHIER''' in v_src) < position('cashier_shop:' in v_src)
     AND position('cashier_shop:' in v_src) < position('''SHOP_TYPE_INACTIVE''' in v_src),
    'shop_types_registry: cashier_create_shop must replay before refusing an inactive type';
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.admin_upsert_shop_type(text, text, text, text, text, text, integer, boolean, boolean, text, text[], text, text[])'::regprocedure;
  ASSERT position('surface is immutable' in v_src) > 0,
    'shop_types_registry: admin_upsert_shop_type lost its surface-immutability refusal';
  ASSERT position('_medicine_category_match' in v_src) > 0,
    'shop_types_registry: admin_upsert_shop_type lost its medicine-key refusal';
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.admin_decide_shop_type_request(uuid, boolean, text, text, text, text, text, text, integer, text[], text, text[], text, boolean)'::regprocedure;
  ASSERT position('_sync_shop_type_category' in v_src) > 0,
    'shop_types_registry: decide lost its category sync';
  ASSERT position('SHOP_TYPES_MANAGE' in v_src) > 0,
    'shop_types_registry: decide lost its type-creation gate';
  ASSERT position('_medicine_category_match' in v_src) > 0,
    'shop_types_registry: decide lost its medicine-key refusal';
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.merchant_apply_preset(text, uuid)'::regprocedure;
  ASSERT position('shop_type_presets' in v_src) > 0,
    'shop_types_registry: merchant_apply_preset must read the presets table';
END $post$;
