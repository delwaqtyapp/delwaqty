> **This is a snapshot, not a description of the current database.** It was generated on
> 2026-07-16 against a much smaller schema - it lists 15 tables, while production carries 236
> tables in `public` alone - and its Setup Status checklist is the state of that July build.
> Production is the source of truth for what exists now. The engine line below has been
> re-checked against production; nothing else in this document has been re-read since July.

# Delwaqty - Database Report

**Generated:** 2026-07-16
**Engine:** PostgreSQL 17.11 (checked against production 2026-12-07; the file said 14.5)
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
