# Delwaqty - Database Report

> **This document is a snapshot, not a description of the current database.**
>
> Everything below was captured on **2026-07-16** and describes the database as it
> stood then - 14 tables, 25+ policies, the indexes listed at the bottom. Production
> has grown far past it since - hundreds of tables in `public` now, against the
> fourteen below.
>
> Do not use this file to answer what the database contains today. The current
> truth lives here instead:
>
> - `supabase/migrations/` - the schema this repository installs, in the order it
>   installs it.
> - the `supabase_migrations.schema_migrations` table on the database itself -
>   what has actually been applied, and the order it went in.
> - `supabase/migrations/DEPENDENCIES.txt` - the ordering edges between
>   migrations, which the directory listing alone does not show.
>
> The body below is kept as written, not corrected. Correcting it would only
> produce a second snapshot that goes stale the same way.

**Generated:** 2026-07-16
**Engine:** PostgreSQL 17.11 (Supabase) - checked against production 2026-12-07; this line read 14.5 when the snapshot was taken
**Schema Location:** `supabase/migrations/001_initial_schema.sql`

---

## Tables (15)

| # | Table | Description | RLS |
|---|-------|-------------|-----|
| 1 | `users` | End users | ✅ 3 policies |
| 2 | `admin_users` | Admin staff | ✅ 4 policies |
| 3 | `merchants` | Business sellers | ✅ 2 policies |
| 4 | `products` | Product listings | ✅ 2 policies |
| 5 | `categories` | Product categories | ✅ 1 policy |
| 6 | `orders` | Customer orders | ✅ 3 policies |
| 7 | `order_items` | Line items per order | ✅ 1 policy |
| 8 | `reviews` | Merchant/product reviews | ✅ 2 policies |
| 9 | `favorites` | User favorites | ✅ 2 policies |
| 10 | `drivers` | Delivery drivers | ✅ 2 policies |
| 11 | `coupons` | Discount codes | ✅ 1 policy |
| 12 | `notifications` | User notifications | ✅ 2 policies |
| 13 | `activity_logs` | Audit trail | ✅ 2 policies |
| 14 | `platform_settings` | Global config | ✅ 2 policies |
| 15 | *(total)* | **14 tables** | **25+ policies** |

## Indexes (16)

```
idx_orders_user_id          idx_orders_merchant_id
idx_orders_status           idx_orders_created_at
idx_products_merchant_id    idx_products_category
idx_merchants_status        idx_merchants_type
idx_reviews_merchant_id     idx_reviews_product_id
idx_favorites_user_id       idx_notifications_user_id
idx_notifications_is_read   idx_activity_logs_timestamp
idx_coupons_code            idx_drivers_is_active
```

## Default Data

### Categories (8)
| Name | Arabic | Icon | Sort |
|------|--------|------|------|
| Food | طعام | restaurant | 1 |
| Grocery | بقالة | shopping_basket | 2 |
| Electronics | إلكترونيات | devices | 3 |
| Furniture | أثاث | chair | 4 |
| Fashion | أزياء | checkroom | 5 |
| Flowers | زهور | local_florist | 6 |
| Bakery | مخبوزات | bakery_dining | 7 |

### Platform Settings (1 row)
- App name: "Delwaqty"
- Support email: support@delwaqty.com
- Maintenance mode: false

## Key Relationships

```
users ──< orders (user_id)
merchants ──< orders (merchant_id)
merchants ──< products (merchant_id)
orders ──< order_items (order_id)
products ──< order_items (product_id)
users ──< reviews (user_id)
users ──< favorites (user_id)
users ──< notifications (user_id)
users ──< drivers (user_id)
merchants ──< coupons (merchant_id)
```

## Setup Status

- [ ] Tables created in Supabase Dashboard
- [ ] RLS policies verified
- [ ] Default data inserted
- [ ] REST API tested with real data
- [ ] Admin repository connected
