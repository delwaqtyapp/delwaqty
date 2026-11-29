-- 504: regions data quality, step 1 (names + picker sort key).
-- Source check (2026-11-30): the official OCHA COD-AB workbook ships these village/area names
-- WITHOUT spaces, so spaces cannot be restored from the source. This migration only applies
-- (a) the exact Kom El Nour / Kafr El Dalil split, (b) tier-A spacing (every token known from
-- the already-spaced names, held-out check 16/17), and (c) an Arabic-normalized sort key.
-- Uncertain names are NOT touched here; they ship later from a reviewed CSV.
-- Types ezba/nagaa are NOT added here: the app must know them first (RegionType falls back
-- to country for unknown codes), so they ship in a later migration after the Dart release.
-- No BEGIN/COMMIT: the runner wraps the file. Idempotent.

-- 1. Backup of every row this migration edits.
CREATE TABLE IF NOT EXISTS public.regions_name_fix_backup (
  id uuid NOT NULL,
  batch text NOT NULL,
  old_name_ar text NOT NULL,
  old_code text,
  old_parent_region_id uuid,
  old_type text,
  old_metadata jsonb,
  backed_up_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (id, batch)
);
ALTER TABLE public.regions_name_fix_backup ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.regions_name_fix_backup FROM anon, authenticated;

-- 2. Arabic sort key (strip diacritics/tatweel, unify alef/yaa/taa marbuta forms, drop leading
-- definite article). C collation so the DB sorts by code point = Arabic alphabet order.
CREATE OR REPLACE FUNCTION public.arabic_sort_key(p_name text)
RETURNS text
LANGUAGE sql
IMMUTABLE
PARALLEL SAFE
SET search_path = pg_catalog
AS $$
  SELECT regexp_replace(
           translate(
             regexp_replace(btrim(coalesce(p_name, '')), '[\u064B-\u0652\u0640]', '', 'g'),
             'أإآٱىةؤئ', 'اااايهوي'),
           '^ال(?=..)', '')
$$;

ALTER TABLE public.regions
  ADD COLUMN IF NOT EXISTS sort_key text COLLATE "C"
  GENERATED ALWAYS AS (public.arabic_sort_key(name_ar)) STORED;
CREATE INDEX IF NOT EXISTS idx_regions_parent_sort_key
  ON public.regions (parent_region_id, sort_key);

-- 3. Kom El Nour + Kafr El Dalil (COD-AB EG121345, Mit Ghamr) split into two villages.
-- The old id keeps the first name, so references to it survive.
INSERT INTO public.regions_name_fix_backup (id, batch, old_name_ar, old_code, old_parent_region_id, old_type, old_metadata)
SELECT id, '504', name_ar, code, parent_region_id, type, metadata
  FROM public.regions
 WHERE id = 'fe37483a-0059-5b53-b0f5-fe3251282c45' AND name_ar = 'كومالنوروكفرالدليل'
ON CONFLICT DO NOTHING;

INSERT INTO public.regions (id, code, parent_region_id, country_code, type, name_ar, name_en, is_active, metadata)
SELECT (md5('regions:EG121345:2'))::uuid, 'EG-ADM3-121345-2', r.parent_region_id, r.country_code, r.type, 'كفر الدليل', NULL, TRUE,
       coalesce(r.metadata, '{}'::jsonb) || '{"split_from": "EG121345", "shared_coordinates": true}'::jsonb
  FROM public.regions r
 WHERE r.id = 'fe37483a-0059-5b53-b0f5-fe3251282c45'
ON CONFLICT (id) DO NOTHING;

UPDATE public.regions
   SET name_ar = 'كوم النور',
       metadata = coalesce(metadata, '{}'::jsonb) || '{"split_from": "EG121345", "shared_coordinates": true}'::jsonb
 WHERE id = 'fe37483a-0059-5b53-b0f5-fe3251282c45' AND name_ar = 'كومالنوروكفرالدليل';

INSERT INTO public.geo_aliases (entity_type, entity_id, alias, lang, is_primary, source)
SELECT v.t, v.e, v.a, 'ar', false, 'name_fix_504'
  FROM (VALUES
    ('region', 'fe37483a-0059-5b53-b0f5-fe3251282c45'::uuid, 'كوم النور'),
    ('region', (md5('regions:EG121345:2'))::uuid, 'كفر الدليل'),
    ('region', (md5('regions:EG121345:2'))::uuid, 'كفرالدليل'),
    ('region', (md5('regions:EG121345:2'))::uuid, 'كومالنوروكفرالدليل')
  ) AS v(t, e, a)
ON CONFLICT (entity_type, entity_id, alias, lang) DO NOTHING;

-- 4. Tier-A spacing (113 rows). Guarded by the old name so a re-run or a later manual edit is never overwritten.
CREATE TEMP TABLE _fix504 (id uuid PRIMARY KEY, old_name text NOT NULL, new_name text NOT NULL) ON COMMIT DROP;
INSERT INTO _fix504 (id, old_name, new_name) VALUES
  ('8f3509e6-8a69-53a2-b136-b2c0021cac94', 'أبوأحمد', 'أبو أحمد'),
  ('fa25532b-d251-58e0-a5f4-683674386fe9', 'أولادالشيخ', 'أولاد الشيخ'),
  ('68cc9e67-1992-5a9b-9d36-2235860bb04a', 'أولادحمام', 'أولاد حمام'),
  ('9881a94d-4ca5-59bb-ad6a-f22806ad047b', 'أولادناصر', 'أولاد ناصر'),
  ('86e860c7-be76-5ab4-a02d-6fff3176be53', 'أولادنجمالقبلية', 'أولاد نجم القبلية'),
  ('a301aef2-24aa-537a-9b7b-2aa23ba40e20', 'الجزيرةالجديدة', 'الجزيرة الجديدة'),
  ('e35f8c29-0ce0-5375-9eac-6197dee34d90', 'الجزيرةالشرقية', 'الجزيرة الشرقية'),
  ('23f26c0d-4c2d-5c61-a910-7b7ea3c14666', 'الجزيرةالشرقية', 'الجزيرة الشرقية'),
  ('ac539645-fdfc-56ee-93f2-8a6001216b6b', 'السلامالشرقية', 'السلام الشرقية'),
  ('84e59801-6a71-5087-b948-06a0ea57e450', 'السلامالغربية', 'السلام الغربية'),
  ('cc18dfc0-3fa3-508b-b9e9-cd8962f48200', 'الشيخحسن', 'الشيخ حسن'),
  ('6f3f7015-2a1f-5857-9ab8-39106e81bade', 'الشيخحسين', 'الشيخ حسين'),
  ('f7c04df5-760a-504c-8af5-53a72512251a', 'الشيخمبارك', 'الشيخ مبارك'),
  ('8b505da7-921a-5b71-aa66-309c67700057', 'الشيخيوسف', 'الشيخ يوسف'),
  ('1eb15a8f-7400-59f5-85a9-a854575d534c', 'المطريةالبحرية', 'المطرية البحرية'),
  ('26894d4a-8626-5a58-af06-da6109106566', 'المطريةالغربية', 'المطرية الغربية'),
  ('9247a807-86ff-5c82-90a3-88cb6043c39b', 'المطريةالقبلية', 'المطرية القبلية'),
  ('7bbb680a-8867-5e2f-a1f0-711e647f8714', 'برجرشيد', 'برج رشيد'),
  ('5a7e69a1-62a9-5eb2-8740-917eecbd87de', 'بنيأحمد', 'بني أحمد'),
  ('b1c461ee-e23f-509f-84d1-7243e4c19345', 'بنيأحمد', 'بني أحمد'),
  ('ceca530c-d3cb-5430-9207-26fb30ae3522', 'بنيحسين', 'بني حسين'),
  ('27600e37-2834-586a-add4-edb62e0ed440', 'بنيحسين', 'بني حسين'),
  ('e1350d32-bdf5-5da5-b15c-b2b3bafee2d6', 'بنيسالم', 'بني سالم'),
  ('e89852c8-ffb1-5a66-bb9c-cbf1146b14b9', 'بنيسليمانالشرقية', 'بني سليمان الشرقية'),
  ('968367de-95e0-500c-a615-233180dad470', 'بنيعبيد', 'بني عبيد'),
  ('24c7c3ba-7032-57e9-b1cd-3ff678747e2d', 'بنيمحمدالشرقية', 'بني محمد الشرقية'),
  ('d32f40b6-e8cd-5de6-908e-5c2de1cddc8d', 'بورفؤاد', 'بور فؤاد'),
  ('950fdbfc-10ef-5e28-956e-5b16c4ac6a2a', 'جزيرةالشيخ', 'جزيرة الشيخ'),
  ('a4794dd4-f230-5a74-b3c3-198a3471a4fc', 'دارالسلام', 'دار السلام'),
  ('21480978-5402-54ad-8ab3-09ab5497b0ba', 'دارالسلام', 'دار السلام'),
  ('75fa98c4-6f4a-53e0-a673-74c89c51fe82', 'دارالسلام', 'دار السلام'),
  ('49a47dec-afcd-56d0-b111-56ac4a8a0f92', 'دارالسلام', 'دار السلام'),
  ('67a867fe-d6a4-577d-88a3-ab5cd7327746', 'دارالسلام', 'دار السلام'),
  ('a9e5edb7-e192-5398-8ffc-3825888f5f3f', 'دارالسلام', 'دار السلام'),
  ('e4e2a3e1-9542-547e-a610-dd75dda0462b', 'دارالسلام', 'دار السلام'),
  ('5396c262-3082-5431-ae86-640710ac30f2', 'دمنهورشبرا', 'دمنهور شبرا'),
  ('fdc0f7b6-f55b-578d-ba3f-0cfcb586115c', 'ديرالقصير', 'دير القصير'),
  ('bbf4fa12-5330-5379-9a1b-0e3271e2b09d', 'رأسمحمد', 'رأس محمد'),
  ('5399e4ea-09fe-51e3-8272-bf7fe78d2f04', 'سعدالدين', 'سعد الدين'),
  ('3a21865c-a234-57ba-8c89-c525dfed786b', 'شبراالسلام', 'شبرا السلام'),
  ('88e7e3ae-43f2-5fdf-a88f-ed2019f0efed', 'شرقالمنطقةالسادسة', 'شرق المنطقة السادسة'),
  ('0e069513-c315-5767-a84f-da093c97e9be', 'عزبةالعرب', 'عزبة العرب'),
  ('1ffd53ae-0c82-5aca-a61d-c5f145a008b8', 'عزبةبدرالدين', 'عزبة بدر الدين'),
  ('64e758a3-e570-5b32-99c5-9a67a3575329', 'عزبةسعد', 'عزبة سعد'),
  ('901ee9be-85f6-5eab-80ea-8c1b5b7f7d19', 'غربأسوان', 'غرب أسوان'),
  ('af3a419a-7f34-542e-b6bf-4c3fb1a21970', 'قريةميتأبوالكومالجديدة', 'قرية ميت أبو الكوم الجديدة'),
  ('14520e23-3d47-5cdd-add6-280a90397976', 'كفرأبوجبل', 'كفر أبو جبل'),
  ('c08d8d2c-deb9-5950-88e2-0f4f8d9e3aa1', 'كفرأبوسعد', 'كفر أبو سعد'),
  ('11b3304a-fefb-5b33-aece-34584fd55065', 'كفرأبوناصر', 'كفر أبو ناصر'),
  ('66d99ba7-8b59-5420-847c-fa3fbb695df7', 'كفرأبونجم', 'كفر أبو نجم'),
  ('fc81e5b3-1b5f-5277-972a-386b7a2f55a6', 'كفرأميوسف', 'كفر أم يوسف'),
  ('e3aaaea4-2887-5d6f-b6d9-3791f8593be6', 'كفرالأربعين', 'كفر الأربعين'),
  ('9f93e0a4-a077-5b51-b4f1-62f7dfdbe1f0', 'كفرالجزيرة', 'كفر الجزيرة'),
  ('899e79d8-86fa-53cf-b212-09c283907df3', 'كفرالجزيرة', 'كفر الجزيرة'),
  ('dd0334ab-f91a-55bb-a0ff-cf42b4b22f0e', 'كفرالساحل', 'كفر الساحل'),
  ('b62dd157-6184-516f-9909-e29b9ba7498f', 'كفرالسادات', 'كفر السادات'),
  ('ba9bd328-bcbf-5083-ad00-0eb2421a2380', 'كفرالشهيد', 'كفر الشهيد'),
  ('0fb8e385-e93c-53e7-a4b6-8a4d82b087a8', 'كفرالشيخ', 'كفر الشيخ'),
  ('569afd06-7391-538f-9f2f-18748197a6da', 'كفرالشيخحسن', 'كفر الشيخ حسن'),
  ('79e7f3bf-76f0-5adb-8f74-6af172688d8b', 'كفرالشيخسليم', 'كفر الشيخ سليم'),
  ('b372f5ba-90c0-57e6-87e1-d52b2113e8a4', 'كفرالعرب', 'كفر العرب'),
  ('4cd07147-995f-565b-9ddb-1bb0d5973126', 'كفرالعرب', 'كفر العرب'),
  ('43a53d25-50dc-5585-81a5-5d4c91e50854', 'كفرالعرب', 'كفر العرب'),
  ('d6989925-4348-5e13-b774-693836f83af5', 'كفرالعرب', 'كفر العرب'),
  ('cbdbd85a-0b98-5151-8c15-d63265f266fd', 'كفرالعرب', 'كفر العرب'),
  ('e5a433c2-f1c4-5ada-b6b3-e946805b6978', 'كفرالعرب', 'كفر العرب'),
  ('805eef7a-c411-5fca-8255-829561078786', 'كفرالعرب', 'كفر العرب'),
  ('f54e51fd-6438-55f7-9612-832c61597c75', 'كفرالمنصورة', 'كفر المنصورة'),
  ('2a0a9f14-df9b-5fd3-aabb-f16e7e4591f0', 'كفربنيسالم', 'كفر بني سالم'),
  ('e79cbecd-5e77-590b-b3c8-10ecd10ca18b', 'كفرحسنسعد', 'كفر حسن سعد'),
  ('6e04efa2-6034-50b4-a59b-ef22adda5ac8', 'كفرحسين', 'كفر حسين'),
  ('98ea85cc-80ae-5a5c-b294-113d645ee943', 'كفرسليم', 'كفر سليم'),
  ('d4382f16-2fbd-550b-ae60-307e628cdb17', 'كفرشبين', 'كفر شبين'),
  ('957227c7-b897-5257-ac74-567846b79970', 'كفرمحمدأحمد', 'كفر محمد أحمد'),
  ('b80d381d-5b2b-504d-b965-b1d0381d3b44', 'كفرمحمدحسين', 'كفر محمد حسين'),
  ('0c11a482-9c84-5178-97c2-08a17b580687', 'كفرميتأبوالكوم', 'كفر ميت أبو الكوم'),
  ('4812e65f-0216-571c-98e7-f1a184d2e29e', 'كفرناصر', 'كفر ناصر'),
  ('b00be9a7-5dda-5820-82e8-da5c167e70b2', 'كفريوسف', 'كفر يوسف'),
  ('5f7778bc-620f-506f-b75e-58dd21826f9d', 'كومالشهيد', 'كوم الشهيد'),
  ('85b657c0-dae9-5aa7-b044-0fcbb543214f', 'كومالشيخعبيد', 'كوم الشيخ عبيد'),
  ('cdec0c78-f728-52b1-a5ad-07ead8539d83', 'كومالعرب', 'كوم العرب'),
  ('325dfa9e-6c97-594c-bee3-8cc52cc067dc', 'كومالقناطر', 'كوم القناطر'),
  ('2b7a8a5a-afbf-5485-b785-845b95b89c0f', 'كومالمنصورة', 'كوم المنصورة'),
  ('ad84fa69-428d-581b-880a-a6ba81bcb87d', 'مباركالجديدة', 'مبارك الجديدة'),
  ('dbf830f0-46d4-5865-b23e-719342a4bdec', 'محلةأحمد', 'محلة أحمد'),
  ('f5e04c0e-d9bd-5da5-b6d5-dfdcdffd62c9', 'محلةحسن', 'محلة حسن'),
  ('5eed1187-10af-5045-a91c-03f55d8f4e48', 'محلةعبيد', 'محلة عبيد'),
  ('323e87b1-3e0d-57e9-a7e9-bba1e221976f', 'محلةمنوف', 'محلة منوف'),
  ('d6a60108-665e-5845-a0d8-c23b75c4a7b8', 'محلةنصر', 'محلة نصر'),
  ('951686c4-e29a-5a22-802e-ddd4d600bc06', 'مدينةالسادات', 'مدينة السادات'),
  ('1873b285-db3a-5027-a511-ff09771821aa', 'منشأةأبوعمر', 'منشأة أبو عمر'),
  ('ea6b2274-62bd-5dfb-8dad-d11b1e2a76be', 'منشأةالسادات', 'منشأة السادات'),
  ('a89ab153-c25b-55e2-a4db-f35dedd3a03c', 'منشأةالسادات', 'منشأة السادات'),
  ('c1534b6b-aa33-5385-975e-25d128c6fe1c', 'منشأةالسادات', 'منشأة السادات'),
  ('91e464d3-429c-5a7c-96a4-310e94a15a4e', 'منشأةالسلام', 'منشأة السلام'),
  ('9a750add-cdb6-552c-92ca-3697fe1f1a41', 'منشأةالسلام', 'منشأة السلام'),
  ('f91bd229-7513-5caf-960c-7f5285e5b7dc', 'منشأةالفيوم', 'منشأة الفيوم'),
  ('e096cd94-6f62-54e5-9b83-e7642b0e4f86', 'منشأةبنها', 'منشأة بنها'),
  ('18eebaa7-db49-5030-b725-4ad9039b8d52', 'منشأةحسن', 'منشأة حسن'),
  ('69eef5ba-db24-582e-9b48-9211857a10ce', 'منشأةسليمان', 'منشأة سليمان'),
  ('8ff78a8b-4d04-58f5-95c9-a5fdc6a115d5', 'منشأةسليمان', 'منشأة سليمان'),
  ('9ec43f4b-7937-5f85-87d4-684245aa55f3', 'منشأةسليمان', 'منشأة سليمان'),
  ('fc8f02f1-730d-56a5-baaa-9945819b5982', 'منشأةمبارك', 'منشأة مبارك'),
  ('2b6e9e1c-265b-5c55-b93b-7dbef037194d', 'منشأةمحمد', 'منشأة محمد'),
  ('df70c3ca-0241-5866-8b3e-1a6f316ca0cc', 'منشأةناصر', 'منشأة ناصر'),
  ('853b2b39-77b6-5561-b0e1-f8203e2aa436', 'منشأةناصر', 'منشأة ناصر'),
  ('0262c8ce-e0de-5331-893f-eaa636c291bf', 'منشأةناصر', 'منشأة ناصر'),
  ('62077748-eedf-5e67-abbc-a3ce16e4028a', 'ميتأبوالكوم', 'ميت أبو الكوم'),
  ('f2831fc3-b643-5614-837a-c1adbb81a020', 'ميتالشيخ', 'ميت الشيخ'),
  ('b3a54c56-ea86-59b1-ae45-c02632f37069', 'نزلةأبوسليم', 'نزلة أبو سليم'),
  ('06d03b10-ca4f-55c8-ba50-0c0a1e17ced5', 'نزلةأولادالشيخ', 'نزلة أولاد الشيخ'),
  ('6614eda0-0227-54f5-ac93-5ee2991ef920', 'نزلةأولادالشيخ', 'نزلة أولاد الشيخ'),
  ('d86cd9df-9501-545d-827a-e9ae4da36f05', 'نزلةأولادمحمد', 'نزلة أولاد محمد');

INSERT INTO public.regions_name_fix_backup (id, batch, old_name_ar, old_code, old_parent_region_id, old_type, old_metadata)
SELECT r.id, '504', r.name_ar, r.code, r.parent_region_id, r.type, r.metadata
  FROM public.regions r JOIN _fix504 f ON f.id = r.id AND f.old_name = r.name_ar
ON CONFLICT DO NOTHING;

UPDATE public.regions r SET name_ar = f.new_name
  FROM _fix504 f WHERE f.id = r.id AND r.name_ar = f.old_name;

-- New spaced spelling and the old compact spelling both stay searchable as aliases
-- (the old one usually already exists as source 'cod-ab'; the conflict clause skips it).
INSERT INTO public.geo_aliases (entity_type, entity_id, alias, lang, is_primary, source)
SELECT 'region', f.id, a.alias, 'ar', false, 'name_fix_504'
  FROM _fix504 f
  JOIN public.regions r ON r.id = f.id AND r.name_ar = f.new_name
  CROSS JOIN LATERAL (VALUES (f.new_name), (f.old_name)) AS a(alias)
ON CONFLICT (entity_type, entity_id, alias, lang) DO NOTHING;
