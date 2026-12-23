# CommerceHub — Project Specification & Decision Record

> **Status:** Design phase — decisions agreed, gaps resolved, implementation not started
> **Spec version:** v3 (schema-v4 sync pass + v5 late-payment refund fix)
> **Last updated:** 2026-12-09
> **Portfolio position:** Project 01 of 3 (CommerceHub → SupportAI → Bookwise) + portfolio website
> **Column-level data model:** `CommerceHub-schema-v5.sql` (source of truth for tables, columns and constraints; PostgreSQL 15+). It is schema v4 (generated from `CommerceHub-ERD-v4.csv`, which is not in the project files) plus the late-payment refund fix in §10.5. The ERD v3 CSV is superseded.
> **Late-payment refund fix merged:** §10.1, §10.5, §11 and §13.2 follow `spec-patch-v5-late-payment-refund.md` (an expired order stays `expired`; the payment goes `paid → refund_pending → refunded`). See §24.1.

---

## 0. How to Read This Document

- **Decided** = confirmed explicitly during design discussion.
- **Agreed design** = proposed during discussion and accepted (not objected to); treat as decided unless changed.
- **Assumption — confirm** = still open; a default was chosen so work is not blocked.
- **Proposed v3 — confirm** = written in the v3 schema-sync pass to describe something the schema already has but the spec did not. The MVP/P2 placement is a guess until confirmed (§17.3).
- Section 17 lists every open item in one place.
- Section 24 is the changelog (v2 gap-resolution pass and v3 schema-sync pass).

---

## 1. Product Definition

### 1.1 What CommerceHub is (Decided)

A **multi-store e-commerce platform on the Shopify model**:

- Any registered user can open **one store**, which gets its own public storefront, a customizable landing page, and a vendor dashboard.
- **Product pages use one fixed design across all stores.** Only the store landing page is customizable.
- A **platform admin dashboard** manages the platform (store approval, categories, featured products, oversight).
- Customers have **one platform account** and can shop from any store.

### 1.2 What it is NOT (Decided)

- **Not an Etsy-style unified marketplace.** There is **no single cart across stores** and **no order splitting**.
- Every **cart and every order belongs to exactly one store**.

> Note: the original blueprint listed "multi-vendor marketplace" as out of scope. This was deliberately changed to a multi-store platform, chosen to show more engineering depth without the complexity of order splitting.

### 1.3 Positioning goal

Production-usable, not over-engineered. The project should prove these engineering skills:

1. Transactional consistency (checkout, inventory reservation, payments, refunds).
2. Multi-tenant data isolation enforced at the database level.
3. Split payments via Stripe Connect.
4. A schema-validated landing-page section system.
5. Secure auth across two domains (BFF pattern).
6. Idempotent webhook processing.
7. Tested, documented, deployable delivery.

### 1.4 Name (Decided)

Keep the name **CommerceHub**.

---

## 2. Roles & Accounts

### 2.1 Role model (Decided)

**One account can hold several roles.** There is no separate roles table.

| Role | How it is determined | Capabilities |
|---|---|---|
| **Customer** | Every authenticated user | Browse, cart, checkout, order history, cancel eligible orders |
| **Vendor** | User owns a row in `stores` (`stores.owner_id UNIQUE`, so one store per user) | Vendor dashboard, catalog, inventory, orders, coupons, landing page, Stripe onboarding |
| **Platform admin** | `users.is_platform_admin = true` | Platform dashboard |

**Store staff is out of scope.** Each store has a single owner.

### 2.2 Vendor registration (Decided)

- **Self-registration.** The user creates a store, which starts in `pending` status.
- A platform admin **approves** or **rejects** it (with a reason). An approved store can later be **suspended**, and a suspended store can be **reactivated**.
- Store status values: `pending | active | suspended | rejected`.
- Allowed transitions:

| From | To | Actor |
|---|---|---|
| `pending` | `active` / `rejected` | admin |
| `rejected` | `pending` (resubmit after editing store info) | vendor |
| `active` | `suspended` | admin |
| `suspended` | `active` | admin |

- **Rejected stores (Decided v2):** the vendor sees `rejection_reason`, can edit the store information, and resubmit (`rejected → pending`). Resubmission is rate-limited. `reviewed_at` and `reviewed_by` record the last admin decision; `submitted_at` is reset on every (re)submission and orders the admin review queue.
- DB guarantees: a `rejected` store must have a `rejection_reason`; any non-`pending` store must have `reviewed_at`.

#### 2.2.1 Store status history (Proposed v3 — confirm; guess: **P0**)

Every store status change is written to `store_status_history`, mirroring `order_status_history` for orders.

| Column | Meaning |
|---|---|
| `from_status` / `to_status` | `NULL → pending` on creation, then only the transitions in the table above (enforced by a DB CHECK, so an illegal transition cannot be logged) |
| `actor_type` / `actor_id` | `vendor` (create, resubmit), `admin` (approve, reject, suspend, reactivate), `system` (seeding, demo reset, sandbox) |
| `reason` | Free text: rejection or suspension reason shown to the vendor; optional otherwise |

- The status change and the history row are written in **one transaction** by a single `ChangeStoreStatus` action, which is the only code path that updates `stores.status`.
- Uses: the vendor's store status banner shows the latest reason; the admin store page shows the full timeline; the resubmission rate limit counts `rejected → pending` rows (guess: max 3 per 24 h).
- Why P0: approval/rejection/resubmission is P0 (§18.1) and the table costs one insert per transition.
- **A store can sell only when both conditions hold:**
  - `status = active`
  - `stripe_charges_enabled = true`
- This rule lives in **one method, `Store::canSell()`**, used by search, storefront pages, cart preview and checkout.

### 2.3 Suspended store behaviour (Decided v2)

| Area | Behaviour |
|---|---|
| Public storefront and product pages | "Store unavailable" page; products removed from search, featured list and store directory |
| Orders in `pending_payment` | A queued job expires their Stripe sessions → release stock → `expired` (reason `STORE_SUSPENDED`) |
| Customer carts for that store | Kept, but checkout is rejected; the cart page shows a "store unavailable" notice |
| Paid, unfulfilled orders | The vendor may still update **fulfillment status only** (customers already paid). Customer and admin can still cancel (refund). |
| Vendor dashboard | Read-only, except fulfillment updates on existing orders |

- Enforced by an `EnsureStoreWritable` middleware on `/api/vendor/*` plus Policies.
- Suspension and reactivation both trigger storefront revalidation (§14.5).

### 2.4 Email verification (Decided v2)

Not required to purchase in the MVP, so the demo flow stays smooth (resolved in §17.1 #3). The order confirmation email is always sent. `users.email_verified_at` exists (Laravel default) but gates nothing in the MVP.

---

## 3. Demo Environment (Decided)

Visitors must be able to try every part of the platform.

### 3.1 Shared demo accounts

- Three ready accounts, with credentials shown on the login page:
  - Demo customer.
  - Demo vendor, with a complete demo store.
  - Demo admin.
- The demo store is **pre-connected to a Stripe test connected account**, so checkout works end to end with test card `4242 4242 4242 4242`.
- Flags: `users.is_demo` and `stores.is_demo`.
- `users.demo_role` (`customer | vendor | admin`) identifies each demo account for the login page and the reset job. It is allowed only when `is_demo = true`, and a partial unique index guarantees **exactly one account per demo role**.
- The demo admin is still an `is_platform_admin = true` user; `demo_role` only labels it.
- **Nightly reset:** a scheduled job restores all demo users, stores and data to their seed state.

### 3.2 Nightly reset procedure (Decided v2)

1. Put queue workers into maintenance (pause processing).
2. Delete pending queued jobs that reference demo orders/stores that will be removed (e.g. refund jobs, revalidation jobs).
3. Restore demo users, stores, catalog, orders, coupons, landing pages, newsletter subscribers and store status history to seed state in one transaction. Admin alerts that reference demo orders are deleted with them (`ON DELETE CASCADE`).
4. Resume workers.
5. Dispatch storefront revalidation for the demo store and the platform home tags (§14.5).

Stripe objects created by visitors (test payments, refunds) remain in Stripe test mode; this is acceptable.

### 3.3 Demo permissions

**Demo admin: fully read-only.**
- The admin can see every screen and every action button. Buttons are not hidden or disabled.
- Any mutating request returns `403` with code `DEMO_READ_ONLY`.
- The frontend shows a toast: the action is not allowed in the demo environment.
- A persistent banner in the admin UI reads: "Demo mode — you can explore all actions but not execute them."
- Backend enforcement is a middleware on `/api/admin/*` that blocks every non-safe HTTP method for `is_demo` users.

```php
// app/Http/Middleware/BlockDemoMutations.php
final class BlockDemoMutations
{
    public function handle(Request $request, Closure $next): Response
    {
        if ($request->user()?->is_demo && ! $request->isMethodSafe()) {
            return response()->json([
                'code'    => 'DEMO_READ_ONLY',
                'message' => 'This action is disabled in the demo environment.',
            ], 403);
        }

        return $next($request);
    }
}
```

**Demo vendor and demo customer:**
- Can perform **all normal actions**, since the nightly reset cleans up after visitors.
- **Blocked:** changing email or password, deleting the store, and Stripe onboarding or account changes.

### 3.4 P2 — ephemeral sandbox store (Decided as P2)

- A per-visitor temporary demo store, cloned from a template and deleted automatically after 24 hours.
- Build it only if time remains.
- It solves the collision problem of shared demo accounts.

**Data model (already in schema v4, unused until P2 is built):**

| Object | Role |
|---|---|
| `sandbox_sessions` | One row per sandbox: `id` (UUID, used as the visitor's handle), `user_id` (UNIQUE), `store_id` (UNIQUE), `template_store_id` (must differ from `store_id`; `ON DELETE RESTRICT`, so a template cannot be deleted while sandboxes use it), `expires_at` |
| `users.is_sandbox`, `stores.is_sandbox` | Mark the throwaway user and store so they are excluded from platform search, directory, featured list and stats |

**Flow (Proposed v3 — confirm):**
1. Visitor clicks "Try your own store" → rate-limited per IP (guess: 3 per hour).
2. In one transaction: create a sandbox user and an `active` sandbox store cloned from the template (catalog, landing page, coupons; no orders), insert `sandbox_sessions` with `expires_at = now + 24 h`, write `store_status_history` with `actor_type = system`.
3. Log the visitor in as the sandbox user (normal BFF cookie).
4. The sandbox store **reuses the template store's Stripe test connected account**. This is why `stores_stripe_account_id_unique` excludes `is_sandbox` rows. It also means a sandbox store needs no onboarding, and the vendor-side Stripe restrictions of §3.3 apply.
5. A scheduled job deletes expired sandboxes (`sandbox_sessions_expires_index`): expire any pending Stripe sessions first, then delete the user, which cascades to the session and store data.

Open point for P2: orders reference stores and users with `ON DELETE RESTRICT`, so sandbox cleanup must delete the sandbox's orders explicitly before the store and user. Decide this when P2 starts.

---

## 4. Platform Features

### 4.1 Platform home page (Decided)

- Hero section.
- **Store directory:** active stores, with logo and description.
- **Featured products:** products with `featured_status = approved`.
- **Global product search** across all active stores.
  - Uses a PostgreSQL `pg_trgm` GIN index on `products.name`.
  - **Every product card shows the name of the store that sells it.**
  - Results include only products that are active and belong to stores where `Store::canSell()` is true.
  - Search is fully dynamic (no ISR).

### 4.2 Featured products (Decided v2)

- Status flow: `none → nominated → approved | rejected`.
- A **vendor nominates** their own products.
- A **platform admin approves or rejects** nominations, or **features any product directly**.
- The platform home shows `approved` products only, ordered by `featured_at`.
- Reason for the approval step: if vendor nominations appeared directly, every vendor would feature everything.
- **Separate concept:** the "Featured Products" section on a store's own landing page is chosen freely by the vendor in that section's settings. It does not use `featured_status`.

### 4.3 Categories (Agreed design)

- **Global categories**, managed by the platform admin, with a maximum of 2 levels (`parent_id`).
- Vendors assign each product to one global category. Vendors cannot create categories.

### 4.4 Platform admin dashboard (Agreed design)

- Store review: approve, reject (with reason), suspend, reactivate.
- Global category management.
- Featured product moderation and direct featuring.
- Read access to all stores, users and orders.
- Alerts: `refund_failed` orders and auto-refunded orders (§10.5), stored in `admin_alerts` (§4.5).
- Platform stats: sales volume, commission earned, top stores.
  - **Commission earned is shown as gross** (before Stripe processing fees, net of refunded application fees). The label says so explicitly.
- Commission rate is **platform configuration** (5%), not a per-store setting.

### 4.5 Admin alerts (Proposed v3 — confirm; guess: **P0**)

`admin_alerts` is the persistent inbox behind the dashboard's alert panel. Guess P0 because the auto-refund path and `refund_failed` handling are P0/P1 and "raise an admin alert" needs somewhere to go.

| `type` | Raised when | `order_id` |
|---|---|---|
| `refund_failed` | A refund webhook reports failure (`payment_status → refund_failed`) | required |
| `auto_refund_amount_mismatch` | Auto-refund path, reason `AMOUNT_MISMATCH` | required |
| `auto_refund_order_not_payable` | Auto-refund path, reason `ORDER_NOT_PAYABLE` | required |
| `webhook_processing_failed` | A `payment_events` row ends with `outcome = failed` after its retries | optional (set when the event could be matched to an order) |

- Rows carry `store_id`, `payment_event_id`, a short `message` (≤ 500 chars, no secrets or card data) and a `context` jsonb for debugging.
- **Deduplication:** a partial unique index allows **one open alert per `(type, order_id)`**. Raising is an `INSERT … ON CONFLICT DO NOTHING`, so webhook retries cannot flood the inbox.
- Alerts are raised **after commit** of the transaction that caused them (`afterCommit`).
- **Resolving:** an admin marks an alert resolved with an optional note (`resolved_at`, `resolved_by`, `resolution_note`). Resolved alerts stay for audit. The demo admin cannot resolve (`DEMO_READ_ONLY`).
- Dashboard: open alerts newest first (`admin_alerts_open_index`), with a count badge in the admin nav.
- Email notification to admins on new alerts: P2 (guess).

---

## 5. Store Features

### 5.1 Store URLs (Decided — consequence of having no custom domain)

**Path-based routing.** Subdomains are not possible on `*.vercel.app` without a custom domain.

- `/s/{store-slug}` — the store landing page.
- `/s/{store-slug}/products/{product-slug}` — a product page, with the fixed design.

### 5.2 Landing page builder (Agreed design — "not complex")

- **Fixed section library:** Hero, Featured Products, Categories Grid, Banner, Text + Image, FAQ, Newsletter CTA.
- The vendor can:
  - add or remove sections;
  - reorder sections (up/down, or a simple list drag);
  - edit each section's content through its own form.
- **Theme settings:** primary color (hex), font from an allowed list. Stored in `stores.theme` (`jsonb` object; a DB CHECK enforces `primary_color` as `#RRGGBB` when present; the font is validated against the allowed list in the app).
- **Logo** is **not** part of `theme`. It is stored in `stores.logo_object_key` (base key `stores/{store_id}/{uuid}`), uploaded and processed like product images (§6.1.1). Changing the logo triggers the same revalidation as a theme change (§14.5).
- **Draft and publish:**
  - The vendor edits `store_pages.draft_sections`.
  - Publishing copies the draft to `published_sections`.
  - The public page renders only the published version.
- **Engineering showcase:**
  - Sections are stored as `jsonb`, an ordered array of `{ id, type, props }`.
  - Each section type has a schema: Zod on the frontend, matching Laravel validation rules on the backend.
  - A frontend **section registry** maps each `type` to its React component.
  - The public store page uses **ISR** with tag-based revalidation (§14.5). Publishing revalidates **that store only**.
  - `schema_version` exists so section props can be migrated in the future.
- **Explicitly excluded:** free-form drag and drop, custom CSS, custom HTML.
- The **Newsletter CTA** section collects emails into `store_newsletter_subscribers` (§5.4). Its props are display text only (heading, body, button label); it has no settings that change data handling.

### 5.3 Vendor dashboard (Agreed design)

- Product CRUD: archive instead of delete when referenced by orders. Includes images, variants, SKU, price, compare-at price, and stock.
- Inventory adjustments, recorded as `adjustment` movements.
- Orders: list, filter, details, fulfillment status updates, cancellation of eligible orders.
- Per-store coupons.
- Landing page builder and theme.
- Nominate products for platform featuring.
- Stripe onboarding status, plus a link to the Stripe-hosted dashboard for payouts and balance. No custom payouts system is built.
- Basic store stats: revenue, orders by status, best sellers, low stock.
- Store status banner: pending review, rejected (with reason and "edit & resubmit"), suspended (read-only notice).
- Newsletter subscribers: list and CSV export (§5.4).

### 5.4 Store newsletter signup (Proposed v3 — confirm; guess: **P1**, ships with the landing page builder)

**Scope guess: collection only.** CommerceHub stores subscriber emails per store and lets the vendor export them. **It does not send newsletters or campaigns** (that would add bulk email, bounce handling and deliverability work for no core engineering proof). See §17.3.

**Table `store_newsletter_subscribers`:** `store_id`, `email` (lower-case, enforced by CHECK), `user_id` (set when the subscriber was logged in; `ON DELETE SET NULL`), `subscribed_at`, `unsubscribed_at`. `UNIQUE (store_id, email)`.

**Endpoints:**

| Method & path | Auth | Purpose |
|---|---|---|
| `POST /api/stores/{slug}/newsletter` | Public (via BFF), rate-limited | Subscribe. Body `{ "email": "...", "consent": true }` |
| `GET /api/newsletter/unsubscribe?store=…&email=…&signature=…` | Signed URL | Show the unsubscribe confirmation |
| `POST /api/newsletter/unsubscribe` (same signed params) | Signed URL | Unsubscribe (POST, so link scanners in mail clients cannot unsubscribe people by prefetching a GET) |
| `GET /api/vendor/newsletter-subscribers` | Vendor | Paginated list of active subscribers for the vendor's own store |
| `GET /api/vendor/newsletter-subscribers/export` | Vendor | CSV export of active subscribers |

**Subscribe rules:**
- The store must pass `Store::canSell()`; otherwise `404 STORE_UNAVAILABLE`.
- `email` is validated (`email:rfc`, max 255), trimmed and lower-cased. `consent` must be `true`; the form shows a checkbox with the text "I agree to receive emails from {store name}. Unsubscribe any time."
- Upsert on `(store_id, email)`: a new row, or a previously unsubscribed row gets `unsubscribed_at = NULL` and a fresh `subscribed_at`.
- **The response is always `202 Accepted`** with the same body, whether the email was new, already subscribed or re-subscribed. This avoids revealing who is subscribed.
- If the request is authenticated, `user_id` is set; the email is still the one typed (not forced to the account email).
- **Single opt-in (guess).** Double opt-in would need a `confirmed_at` column and a confirmation email; it is not in schema v4. Since nothing is ever sent to subscribers, single opt-in is acceptable for the MVP.
- Rate limit (guess): 5 per minute per IP, and 20 per hour per IP across all stores. A hidden honeypot field is rejected silently (still `202`).

**Unsubscribe:**
- Unsubscribe links are Laravel **signed URLs** (`URL::signedRoute`) without expiry, so no token column is needed. The CSV export includes an `unsubscribe_url` column per subscriber, so a vendor who emails their list from an outside tool can include it. Any email CommerceHub itself sends in future would include it too.
- Unsubscribing sets `unsubscribed_at`; the row is kept so a re-subscribe is an update and the history is visible to the vendor. Unsubscribing an unknown or already-unsubscribed address also returns success.

**Privacy and tenancy:**
- A vendor sees and exports **only their own store's** subscribers (store resolved from the authenticated user, §14.3). Cross-store access returns `404`.
- Subscribers are not visible to other vendors or on any public page. Admins can see counts per store, not the lists (guess).
- The demo store's subscriber list is reset nightly (§3.2). The demo vendor's export works on seed data only.
- Deleting a store cascades to its subscribers.

---

## 6. Catalog Model (Decided: mixed catalog)

The demo stores sell **mixed product types** (clothing, electronics, books, and so on), so variant options must be generic.

- **Every product has at least one variant.** A simple product has one variant with an empty `options_signature`. As a result, price, SKU and stock always live on the variant, with no special cases in code.
- Variant options are stored in `product_variants.attributes` (`jsonb`), for example `{"color":"Red","size":"M"}`.
- `options_signature` is the sorted string `color:red|size:m`. `UNIQUE (product_id, options_signature)` prevents duplicate combinations.
- SKU is unique **per store**: `UNIQUE (store_id, sku)`.
- **Images are at product level only** (Decided v2). Per-variant images are P2.
  - Schema v4 already has a nullable `product_images.variant_id` for P2. **In the MVP it is always `NULL`**; the API does not accept it. A composite FK `(product_id, variant_id) → product_variants (product_id, id)` guarantees a variant image belongs to the same product, and `ON DELETE SET NULL (variant_id)` turns it back into a product-level image if the variant is deleted.
- Variants have their own `status` (`active | archived`) and a `position` for display order. An archived variant is hidden from the product page and dropped from carts (§7.2) but kept for order history.
- Product status values: `draft | active | archived`.

### 6.1 Product images (Decided v2)

- Images are **public content**, stored in a **public R2 bucket** (product images and store logos only; nothing private is stored there).
- **Uploads always go through the Laravel API** (multipart via the BFF). There are no client-side presigned uploads.
- Server-side processing on upload:
  - MIME type verified from file content (not the extension), max **5 MB**.
  - Re-encoded to **WebP** in three sizes: `400`, `800`, `1600` px width.
  - EXIF metadata stripped.
  - Object key is a random UUID: `products/{store_id}/{uuid}_{size}.webp`.
- The database stores the **base key only**. Public URLs are built from `R2_PUBLIC_BASE_URL` (env), so moving to a custom domain later is a configuration change.
- Frontend uses `next/image` with a **custom loader** that picks the closest pre-generated size, so Vercel image optimization quota is not used.
- `r2.dev` public URLs are rate-limited and not intended for heavy production traffic; this is accepted for a portfolio project and documented in an ADR.
- Rejected alternative: proxying images through Laravel (costs VPS bandwidth and latency with no security benefit, since images are public).
- DB guarantees: `object_key` is UNIQUE, must match `products/{store_id}/{uuid}`, and the `{store_id}` in the key must equal the row's `store_id`. `width` and `height` of the original are stored (for `next/image` aspect ratio).
- The DB stores the base key **without** size suffix; the three files are `{key}_{400|800|1600}.webp`.

#### 6.1.1 Store logos (Proposed v3 — confirm; guess: **P0**, the store directory shows logos)

- Stored in `stores.logo_object_key` (nullable), base key `stores/{store_id}/{uuid}`. Not in `stores.theme`.
- Same pipeline as product images: upload through the API, content-based MIME check, max **2 MB** (guess), EXIF stripped, re-encoded to WebP. Sizes (guess): `128` and `512` px bounding boxes. Logos keep their aspect ratio and are not cropped.
- Replacing a logo writes a new random key and deletes the old objects **after** the DB commit (queued), so a failed transaction never leaves the store pointing to a deleted file.
- No logo → the UI shows the store's initials.
- Schema note for the next revision (§13.4): unlike `product_images`, the `logo_object_key` CHECK does not verify that the `{store_id}` in the key equals `stores.id`. Add `split_part(logo_object_key, '/', 2) = id::text` in the next schema revision.

---

## 7. Cart (Decided)

### 7.1 Behaviour

- **Guest checkout is not allowed.**
- **Guests:** the cart is stored in `localStorage`, containing only `[{ variant_id, quantity }]`. **It never stores prices.**
  - Prices and availability come from the server via `POST /api/cart/preview`, a public endpoint with rate limiting.
- **Carts are per store.** The `/cart` page shows items **grouped by store**, each group with its own subtotal and its own checkout button. The header cart badge shows the total item count across all stores.
- **Checkout flow for a guest:**
  1. The guest completes the whole browsing journey normally.
  2. Clicking a store group's checkout button redirects to `/login?redirect=/checkout/{store-slug}`.
     - The redirect must be a relative path that starts with `/` and not `//`, to prevent open redirects.
  3. After login, the frontend calls `POST /api/cart/merge` with the `localStorage` contents.
  4. The frontend clears `localStorage` and redirects to `/checkout/{store-slug}`.
- **Logged-in users:** every cart operation goes straight to the database.
- Rows in `cart_items` carry `user_id` and `store_id`, so a user can have open carts in several stores.
- `cart/preview` and `cart/merge` responses are grouped by store:

```json
{
  "stores": [
    { "store": { "id": 1, "slug": "acme", "name": "Acme", "can_sell": true },
      "items": [ { "variant_id": 10, "quantity": 2, "unit_price_cents": 2500, "available": 8 } ],
      "subtotal_cents": 5000 }
  ],
  "adjustments": [ { "variant_id": 10, "type": "quantity_reduced", "from": 12, "to": 10 } ]
}
```

### 7.2 Merge rules (Decided)

- If the same variant is in both carts, **quantities are summed**, capped by available stock and by the per-item maximum of **10**.
- Unavailable or archived variants, and variants from stores that cannot sell, are dropped.
- The merge response returns an `adjustments` list so the UI can explain changes, for example "quantity of X reduced".
- The merge is an upsert on `UNIQUE (user_id, variant_id)`.

### 7.3 Adding to the cart does not reserve stock

Stock is reserved only when an order is created (see section 9).

### 7.4 When the cart is cleared (Decided v2)

- The cart is **not** cleared when the order is created.
- It is cleared only on **commit** (verified payment-succeeded webhook): the cart rows of that store whose `variant_id` is in the order are deleted.
- If the order expires, the cart is untouched and the customer can retry.

---

## 8. Pricing, Tax, Shipping, Commission (Decided)

### 8.1 Rules

- **Currency:** USD only. Money is stored as **integer cents**; floats are never used.
- **Tax:** a fixed **14%** (1400 bps). **Displayed prices exclude tax** (Decided v2); product pages show an "excl. tax" label.
- **Shipping:** a flat **$15** per order, **free when (subtotal − discount) ≥ $300**. The threshold is applied **after** the discount.
- **Platform commission:** **5%** (500 bps), calculated on **(subtotal − discount)**. Tax and shipping are excluded.
- **Platform-level configuration** (not per store): tax rate, shipping rate, free-shipping threshold, commission rate.

### 8.2 Calculation order (authoritative, backend only)

```
subtotal       = Σ (unit_price × qty)
discount       = fixed:      min(subtotal, amount_cents)
                 percentage: min(subtotal, round_half_up(subtotal × bps / 10000))
taxable        = subtotal − discount
shipping       = taxable ≥ 30000 ? 0 : 1500
tax            = round_half_up(taxable × 1400 / 10000)
grand_total    = taxable + tax + shipping
platform_fee   = round_half_up(taxable × 500 / 10000)
```

- Rounding happens **once per order**, not per line.
- Snapshots stored on the order: `tax_rate_bps`, `platform_fee_bps`, and all computed amounts.
- A database CHECK enforces: `grand_total = subtotal − discount + shipping + tax`.

### 8.3 Worked example

| Step | Amount |
|---|---|
| Subtotal | $280.00 |
| Coupon 10% | −$28.00 |
| Taxable | $252.00 |
| Shipping (taxable < $300) | $15.00 |
| Tax 14% | $35.28 |
| **Grand total** | **$302.28** |
| Platform fee 5% of $252.00 | $12.60 |

The UI must explain when a coupon drops the order below the free-shipping threshold.

---

## 9. Inventory (Decided: reservation model)

### 9.1 Model

- `product_variants.on_hand` and `product_variants.reserved`. Available stock = `on_hand − reserved`.
- DB constraint: `CHECK (reserved >= 0 AND reserved <= on_hand)`.
- Every change is recorded in `inventory_movements`. Movement types: `adjustment | reserve | release | commit | restock`.
- Partial unique index `(order_id, variant_id, type) WHERE order_id IS NOT NULL` guarantees **exactly-once** reserve, release, commit and restock per order, even with duplicate webhooks or double clicks.

### 9.2 Lifecycle

| Event | Effect |
|---|---|
| Order created | **reserve:** `reserved += qty` |
| Payment succeeded (amount verified) | **commit:** `on_hand −= qty`, `reserved −= qty` |
| Order expired (session expired, async payment failed, customer abandoned, store suspended) | **release:** `reserved −= qty` |
| Auto-refund of an uncommitted order (§10.5, `AMOUNT_MISMATCH`) | **release:** `reserved −= qty` (a late payment on an `expired` order has nothing to release) |
| Paid order cancelled (unfulfilled) | **restock:** `on_hand += qty` |

### 9.3 Concurrency-safe reservation

```php
DB::transaction(function () use ($order) {
    // Fixed ordering by variant_id prevents deadlocks
    foreach ($order->items->sortBy('variant_id') as $item) {
        $affected = DB::table('product_variants')
            ->where('id', $item->variant_id)
            ->where('store_id', $order->store_id)
            ->whereRaw('on_hand - reserved >= ?', [$item->quantity])
            ->update(['reserved' => DB::raw('reserved + ' . (int) $item->quantity)]);

        if ($affected === 0) {
            throw new InsufficientStockException($item->variant_id);
        }

        // + insert inventory_movements row (type = reserve)
    }
});
```

### 9.4 Reservation expiry

- The Stripe Checkout Session is created with `expires_at = now + 31 minutes`. Stripe's minimum is 30 minutes, measured when Stripe receives the request, so exactly 30 could be refused. `orders.reserved_until` stores the same value.
- **The primary release signal is Stripe's session-expired webhook**, not a local timer.
- A local safety-net job, if added, **must expire the Stripe session first**. Otherwise a customer could pay for stock that was already released.
- Only immediate payment methods are enabled (§12.1), so a completed session is never left waiting days for an asynchronous result.

---

## 10. Orders

### 10.1 Three independent status axes (Decided v2)

| Axis | Values and transitions |
|---|---|
| `status` | `pending_payment → confirmed \| expired \| cancelled`; `confirmed → cancelled`. `expired` and `cancelled` are terminal. |
| `payment_status` | `unpaid → paid \| failed`; `paid → refund_pending → refunded \| refund_failed` |
| `fulfillment_status` | `unfulfilled → processing → shipped → delivered` |

- **`expired` = the order ended without a payment we accepted.** If a payment arrives after expiry, the order stays `expired` and the payment is refunded on the payment axis (§10.5).
- **`cancelled` = the order was cancelled after payment (§10.4), or a payment for a still-pending order was rejected for `AMOUNT_MISMATCH` (§10.5).**
- `pending_payment → cancelled` is allowed only with reason `AMOUNT_MISMATCH` and actor `system`.
- Allowed `(status, payment_status)` pairs: `pending_payment/unpaid`, `confirmed/paid`, `expired/{unpaid, failed, refund_pending, refunded, refund_failed}`, `cancelled/{refund_pending, refunded, refund_failed}`.
- A late-paid order is identified by `status = 'expired' AND payment_status IN ('refund_pending', 'refunded', 'refund_failed')`.
- All transitions go through one state machine (enum + `canTransitionTo()`).
- The status machine is enforced twice: in `OrderStatus::canTransitionTo()` and in the database (trigger `orders_status_transition_guard`, plus a CHECK on `order_status_history` rows for the `status` axis). An illegal transition fails with a clear `check_violation`, never with an unrelated duplicate key error.
- Every transition is recorded in `order_status_history`. Actor types: `customer | vendor | admin | system | stripe`.
- `order_status_history.reason` values: `SESSION_EXPIRED | ASYNC_PAYMENT_FAILED | CUSTOMER_ABANDONED | STORE_SUSPENDED | CUSTOMER_CANCELLED | VENDOR_CANCELLED | ADMIN_CANCELLED | AMOUNT_MISMATCH | ORDER_NOT_PAYABLE` (nullable for normal transitions).
- Fulfillment transitions are allowed only when `status = confirmed`.
- Order numbers look like `CH-000123` and are generated from a sequence.
- Snapshots taken at order time:
  - product name, variant label, SKU and unit price on each order item;
  - shipping address as `jsonb`;
  - coupon code.
- **Shipping address is a snapshot only** (Decided v2). A saved address book is P2.

### 10.2 Unpaid order endings (Decided v2)

| Trigger | Result |
|---|---|
| `checkout.session.expired` webhook | release → `expired` / `unpaid`, reason `SESSION_EXPIRED` |
| `checkout.session.async_payment_failed` webhook | release → `expired` / `failed`, reason `ASYNC_PAYMENT_FAILED` |
| Customer abandons a pending order | see below → `expired`, reason `CUSTOMER_ABANDONED` |
| Store suspended | expire session → release → `expired`, reason `STORE_SUSPENDED` |

All `expired` paths also **release the coupon** (§11).

**Customer abandons a pending order:**
1. Call Stripe `checkout.sessions.expire` **first** (outside the DB transaction).
2. If Stripe confirms expiry: in one transaction → release stock, `status → expired`, release coupon, write history. The later `session.expired` webhook is a no-op thanks to the exactly-once indexes and the state machine.
3. If Stripe refuses because the session is already complete: **payment wins**; the abandon request returns `409 ORDER_ALREADY_PAID` and the webhook confirms the order.

### 10.3 One pending order per customer per store (Decided v2)

Prevents double clicks and multiple tabs from creating several orders that each reserve stock and consume the coupon.

```sql
CREATE UNIQUE INDEX orders_one_pending_per_store
    ON orders (user_id, store_id)
    WHERE status = 'pending_payment';
```

- `orders.cart_hash` = SHA-256 of the sorted `variant_id:quantity` list plus the coupon code.

**`POST /api/checkout/{store}` flow:**

1. Load the customer's cart for that store and compute `cart_hash`.
2. **Existing pending order with the same `cart_hash`, the same total and `reserved_until > now + 5 min`** → return its existing `checkout_url`.
3. **Existing pending order with a different hash or total, or about to expire** → expire its Stripe session first, then release and mark `expired` (reason `CUSTOMER_ABANDONED`), then continue to step 4.
4. **Create a new order:**
   1. DB transaction: create the order and items, compute totals, reserve stock, consume the coupon.
   2. **Outside the transaction:** create the Stripe Checkout Session with idempotency key `checkout-order-{id}`.
   3. Save `stripe_checkout_session_id` and `checkout_url` on the order.
5. **If the Stripe call fails:** compensating action → release stock, release coupon, mark `expired`. Return `502 PAYMENT_PROVIDER_UNAVAILABLE`.
6. **Concurrent requests:** the second insert hits the unique index; catch the violation and return the existing pending order.

### 10.4 Cancellation after payment (Decided)

- **Allowed only when** `payment_status = paid` and `fulfillment_status = unfulfilled`. After shipping it becomes a return, which is out of scope.
- **Full refunds only.** No partial refunds.
- Who can cancel (Decided v2): the customer, the store's vendor, and the platform admin.
- **Sequence:**
  1. In one DB transaction:
     - `status → cancelled`;
     - `payment_status → refund_pending`;
     - **restock** inventory (exactly once);
     - write history.
  2. After commit, a queued job creates the Stripe refund with idempotency key `refund-order-{id}`.
     - It uses **reverse transfer** (pulls the money back from the vendor).
     - It uses **refund application fee** (the platform returns its 5%).
  3. A refund webhook sets `refunded`. On failure it sets `refund_failed` and raises an alert in the admin dashboard.
- **Coupon usage is NOT restored** on cancellation after payment (Decided).

### 10.5 Auto-refund of unfulfillable payments (Decided v2, revised v3: late-payment fix)

Two rare cases, one refund path:

- **`AMOUNT_MISMATCH`:** the webhook's `amount_total` ≠ `order.grand_total_cents`, and the order is still `pending_payment`.
- **`ORDER_NOT_PAYABLE`:** a payment succeeds for an order whose status is no longer `pending_payment` (in practice `expired`). This check runs first: an amount mismatch on an expired order is handled as `ORDER_NOT_PAYABLE`.

Sequence, in one DB transaction (lock the order row with `SELECT … FOR UPDATE`):

| | `AMOUNT_MISMATCH` (order is `pending_payment`) | `ORDER_NOT_PAYABLE` (order is `expired`) |
|---|---|---|
| Stock | release the reservation | nothing to do (released on expiry) |
| `status` | `pending_payment → cancelled`, set `cancelled_at` | **unchanged** (`expired`) |
| `payment_status` | `unpaid → paid → refund_pending` | `unpaid\|failed → paid → refund_pending` |
| Timestamps | `paid_at`, `refund_requested_at` | `paid_at`, `refund_requested_at` |
| Coupon | not restored (slot and `used_count` stay held) | nothing to do (released on expiry) |
| History | status row + two payment rows, `actor = system`, reason `AMOUNT_MISMATCH` | two payment rows (`paid` by `stripe`, `refund_pending` by `system`, reason `ORDER_NOT_PAYABLE`) |

After commit: the **same refund job** as §10.4 (`refund-order-{id}`, reverse transfer, refund application fee) and an admin alert. The refund webhook moves `refund_pending → refunded | refund_failed` the same way for both cases.

Note: `failed → paid` is accepted only inside this path (a payment that succeeds after an async failure). It is recorded in history like any other payment transition.

**Why a late payment does not move the order to `cancelled`:** every `expired` path has already released the coupon (§11). If the customer reused the same coupon after the expiry, moving the old order to `cancelled` would put it back into `orders_coupon_once_per_customer`, fail with `23505 duplicate key`, roll back the webhook and leave a paid customer without a refund (reproduced on PostgreSQL 16 against schema v4). Keeping `status = expired` and refunding on the payment axis avoids that, keeps `used_count` consistent, and needs no new status value or index change.

Reason for one path: never leave a customer who paid with an order stuck in limbo, and reuse the existing refund code instead of a second path.

**Laravel notes:**
- `App\Enums\OrderStatus::canTransitionTo()` must match the DB trigger exactly; a unit test asserts the full 4 × 4 matrix.
- In the `checkout.session.completed` handler, branch on the locked order's current status **before** comparing amounts: not `pending_payment` → `ORDER_NOT_PAYABLE`; pending with a mismatch → `AMOUNT_MISMATCH`; otherwise confirm.
- Map SQLSTATE `23514` with constraint `orders_status_transition_guard` to a logged, non-retried state-machine rejection (consistent with §12.2: record and ignore), not a 500 retry loop.

---

## 11. Coupons (Decided)

- Coupons are **per store** and created by the vendor. Codes are stored upper-case, with `UNIQUE (store_id, code)`.
- Types: `fixed` (cents) or `percentage` (bps, from 1 to 10000).
- Discount rounding: see §8.2 (`round_half_up`, capped at the subtotal).
- Optional settings: minimum subtotal (checked against the subtotal before discount), start and expiry dates, global `usage_limit`, active flag.
- **Each customer can use a given coupon once.**
  - Enforced by a partial unique index on `orders (coupon_id, user_id) WHERE coupon_id IS NOT NULL AND status <> 'expired'`.
  - This index is correct because **every unpaid ending is `expired`** (§10.2), **`expired` is terminal** (a late payment is refunded without leaving `expired`, §10.5), and `cancelled` is only reachable from a state that already holds the coupon slot (`pending_payment` or `confirmed`).
- `used_count` is incremented atomically at order creation (`WHERE used_count < usage_limit`).
- **If the order expires unpaid** (any reason in §10.2), the coupon is released: `used_count − 1`, and the per-customer slot is freed automatically by the index predicate.
- **If the order is cancelled after payment** (§10.4, or `AMOUNT_MISMATCH` in §10.5), the coupon is **not** released.
- **If a late payment arrives for an expired order** (§10.5), the coupon was already released at expiry and stays released.
- A composite FK `(store_id, coupon_id)` ensures a coupon can only apply to its own store's orders.

---

## 12. Payments — Stripe Connect (Decided)

### 12.1 Setup

- **Stripe test mode only.** No real payment credentials are ever committed.
- **Connect with destination charges:**
  - Checkout Sessions are created on the platform account.
  - Funds go to the vendor's connected account.
  - The platform keeps the 5% via `application_fee_amount`.
  - With destination charges the platform pays Stripe processing fees, so reported commission is gross (§4.4).
- **Vendor onboarding:**
  - The connected account is created with **Accounts v2** (Stripe's current recommendation) — **event format to verify** (§17).
  - Onboarding happens on the Stripe-hosted flow. **CommerceHub never collects bank details.**
  - Account capability changes arrive by webhook/event and update `stores.stripe_charges_enabled`, `stores.stripe_payouts_enabled`, `stores.stripe_details_submitted`, `stores.stripe_requirements` (jsonb copy of outstanding requirements, shown in the vendor onboarding panel) and `stores.stripe_synced_at`.
  - DB guarantee: `stripe_charges_enabled` cannot be `true` without a `stripe_account_id`. `stripe_account_id` is unique across non-sandbox stores (§3.4).
- **Checkout:** Stripe Checkout (hosted) Sessions.
  - No `payment_method_types`. Instead, a platform **Payment Method Configuration** containing **immediate methods only** (cards, Apple Pay, Google Pay, Link) is passed as `payment_method_configuration` (ID from config). Delayed methods such as ACH are not enabled.
  - `expires_at = now + 31 min` (§9.4).
  - Idempotency key `checkout-order-{id}`.
  - The Stripe API call is **never made inside a DB transaction** (§10.3).
- **Line items:** send **a single line item** named `Order #CH-000123` with amount `grand_total`. The breakdown is shown on CommerceHub's own pages.
  - Reason: if Stripe recomputed taxes and discounts, its rounding could differ by a cent.
- **Webhook rule:** verify `amount_total === order.grand_total_cents`. On mismatch → **auto-refund path** (§10.5).
- **The return URL is never proof of payment.** Only verified webhooks change payment state. The return page polls the order status.
- **Recommended:** use restricted API keys (`rk_`) instead of secret keys.
- **Prerequisite (to verify before building):** see §17 item 7.

### 12.2 Webhooks

- Endpoint: `POST /api/webhooks/stripe` (plus a Connect / event-destination endpoint if Stripe requires a separate one). **It is called directly by Stripe and does not go through the BFF.**
- **Signature verification is mandatory.**
- **Idempotency:** `payment_events.stripe_event_id UNIQUE`. The raw payload is stored, and `processed_at` and `error` are tracked.
- `payment_events` columns added in schema v4 (Proposed v3 — confirm):
  - `endpoint` (`platform | connect`): which webhook endpoint received the event.
  - `payload_format` (`snapshot | thin`): classic snapshot events vs Stripe v2 thin events (relevant to Accounts v2, §17.2 #9). For thin events, the handler fetches the related object before acting.
  - `stripe_account_id`, `object_type`, `object_id`, `order_id`, `store_id`: resolved references for lookup and admin debugging.
  - `outcome` (`processed | ignored | failed`) and `attempts`. `processed` and `ignored` require `processed_at`. An event that does not match the current state is stored as `ignored` (see below). A `failed` event after the final retry raises a `webhook_processing_failed` admin alert (§4.5).
  - `livemode` has a CHECK that it is `false`: **a live-mode event can never be stored**, which backs the test-mode-only rule in §12.1.
- `order_status_history.payment_event_id` links a transition to the webhook event that caused it.
- Events handled:
  - checkout session completed → commit + confirm (or auto-refund, §10.5);
  - async payment succeeded / failed (defensive; delayed methods are disabled);
  - checkout session expired → release + `expired`;
  - charge refunded / refund updated → `refunded` / `refund_failed`;
  - connected-account capability updates.
- Every handler is a state-machine transition; an event that does not match the current state is recorded and ignored (no error retry loop).

---

## 13. Data Model Summary

**Full column-level definition: `CommerceHub-schema-v5.sql`** (PostgreSQL 15+; already includes the §13.2 changes, including the v5 late-payment fix). There are **19 domain tables**, plus Laravel defaults (`personal_access_tokens`, `password_reset_tokens`, `failed_jobs`, `jobs`). Tables 15–19 were added in schema v4 and are specified in v3 of this document; the Priority column says when each is built. A table marked P2 is created by the first migration but has no code path until its feature is built.

| # | Table | Purpose | Priority | Spec |
|---|---|---|---|---|
| 1 | `users` | Accounts; `is_platform_admin`, `is_demo`, `demo_role`, `is_sandbox` | P0 | §2.1, §3.1 |
| 2 | `stores` | One per owner; status, review fields, theme, `logo_object_key`, Stripe account and capabilities, `is_demo`, `is_sandbox` | P0 | §2.2, §5.2, §12.1 |
| 3 | `store_pages` | Landing page draft and published sections (`jsonb`), `schema_version` | P0 (render) / P1 (builder) | §5.2 |
| 4 | `categories` | Global, 2 levels (enforced by a generated `level` and a composite FK) | P0 | §4.3 |
| 5 | `products` | Per store; status, `featured_status`, `pg_trgm` search | P0 | §6 |
| 6 | `product_images` | Product-level images (R2 base object keys); nullable `variant_id` reserved for P2 | P0 (`variant_id`: P2) | §6, §6.1 |
| 7 | `product_variants` | SKU, `attributes` jsonb, price, compare-at, `on_hand`, `reserved`, `status`, `position` | P0 | §6, §9 |
| 8 | `inventory_movements` | Stock audit trail and exactly-once guarantee | P0 | §9 |
| 9 | `cart_items` | Per user and per store | P0 | §7 |
| 10 | `coupons` | Per store | P1 | §11 |
| 11 | `orders` | Totals, snapshots, three status axes, Stripe IDs, coupon, commission, `cart_hash` | P0 | §8, §10 |
| 12 | `order_items` | Snapshots per line | P0 | §10.1 |
| 13 | `order_status_history` | Every status transition, with actor, reason and causing webhook event | P0 | §10.1 |
| 14 | `payment_events` | Stripe webhook idempotency log | P0 | §12.2 |
| 15 | `store_status_history` | Every store status transition, with actor and reason | P0 *(guess)* | §2.2.1 |
| 16 | `admin_alerts` | Persistent admin alert inbox, one open alert per type and order | P0 *(guess)* | §4.5 |
| 17 | `store_newsletter_subscribers` | Per-store email signups from the Newsletter CTA section | P1 *(guess)* | §5.4 |
| 18 | `user_addresses` | Saved address book | P2 (Decided v2) | §13.3 |
| 19 | `sandbox_sessions` | Ephemeral per-visitor sandbox stores | P2 (Decided v2) | §3.4 |

### 13.1 Key modeling decisions

- **Tenant isolation through composite foreign keys on `(store_id, id)`:**
  - `product_variants → products`
  - `cart_items → product_variants`
  - `order_items → orders`
  - `order_items → product_variants`
  - `orders → coupons`

  As a result, the database itself rejects an order containing another store's product, or a coupon from another store, even if the application has a bug.
- **Stock lives on `product_variants`** (a lean design; no separate inventory table).
- **Payment fields live on `orders`** (1:1, so there is no separate payments table).
- **Coupon redemption lives on `orders`** (no separate redemptions table).
- **Archive instead of delete** for anything referenced by orders (`ON DELETE RESTRICT`).
- DB-level CHECKs:
  - non-negative prices;
  - compare-at price greater than price;
  - reserved stock bounds;
  - order total equation;
  - line total = unit price × quantity;
  - cart quantity between 1 and 10.
- **Why not fewer tables (for example 9)?** `order_status_history`, `inventory_movements` and `payment_events` are explicit requirements: status history, inventory traceability, and webhook idempotency. They are the core engineering proof of the project.

### 13.2 Schema changes from the v2 gap resolution (apply to ERD v4)

| Table | Change |
|---|---|
| `orders` | Add `cart_hash char(64) NULL` |
| `orders` | Add `checkout_url text NULL` (if not already present) |
| `orders` | Add partial unique index `(user_id, store_id) WHERE status = 'pending_payment'` |
| `orders.status` | Values `pending_payment \| confirmed \| expired \| cancelled`. Transitions: `pending_payment → confirmed \| expired \| cancelled` (cancelled only for `AMOUNT_MISMATCH`); `confirmed → cancelled`. `expired` and `cancelled` are terminal. *(v5)* |
| `orders` | `orders_axes_consistency_check`: `expired` also allows `refund_pending \| refunded \| refund_failed` (late payment refunded). *(v5)* |
| `orders` | Trigger `orders_status_transition_guard` (BEFORE UPDATE OF status) rejects any transition outside the state machine. *(v5)* |
| `order_status_history` | CHECK `order_status_history_status_transition_check`: rows on the `status` axis must be legal transitions. *(v5)* |
| `orders.payment_status` | Values `unpaid \| paid \| failed \| refund_pending \| refunded \| refund_failed` |
| `order_status_history` | Add `reason varchar(40) NULL` with the values listed in §10.1 |
| `stores` | Ensure `rejection_reason text NULL` and `reviewed_at timestamptz NULL` exist; allow `rejected → pending` |
| `product_images` | Store a single base `object_key`; sizes derived as `{key}_{400\|800\|1600}.webp` |

### 13.3 Tables added in schema v4 that v2 did not specify (v3 sync)

Tables 15–17 are specified in their feature sections (§2.2.1, §4.5, §5.4) and `sandbox_sessions` in §3.4. The one left is:

**`user_addresses` — saved address book (P2, Decided v2; §17.1 #4).**
- Columns: `label`, `recipient_name`, `phone`, `line1`, `line2`, `city`, `state`, `postal_code`, `country` (ISO 3166-1 alpha-2, upper-case), `is_default`. A partial unique index allows **one default address per user**.
- Its fields match the keys required in `orders.shipping_address` (`recipient_name`, `line1`, `city`, `postal_code`, `country`), so checkout can copy a saved address into the order snapshot as-is.
- **Orders never reference `user_addresses`.** The order keeps its own `jsonb` snapshot (§10.1), so editing or deleting a saved address never changes a past order.
- MVP behaviour: the table exists but has no endpoints; checkout always takes a typed address. P2 adds `/api/me/addresses` CRUD and an address picker on checkout.

### 13.4 Schema notes for the next revision (v6)

Not blockers; found while syncing v3. Schema v5 only carries the late-payment fix, so these are still open.

| # | Table | Note |
|---|---|---|
| 1 | `stores` | Add `split_part(logo_object_key, '/', 2) = id::text` to the logo key CHECK, matching `product_images` (§6.1.1). |
| 2 | `store_newsletter_subscribers` | If double opt-in is chosen (§17.3), add `confirmed_at timestamptz NULL`. |
| 3 | `jobs` | The Laravel database-queue table is created, but queues run on Redis (§14.1). Keep it only if the database driver is used as a fallback; otherwise drop it. |

---

## 14. Architecture

### 14.1 Stack

| Layer | Choice | Status |
|---|---|---|
| Frontend | Next.js (App Router) + TypeScript + Tailwind CSS, a single app for platform, storefronts, vendor and admin | Decided |
| Backend | Laravel modular monolith, REST API | Decided |
| Database | PostgreSQL | Decided |
| Cache / queue | Redis (Laravel queues + scheduler) | Agreed design |
| Payments | Stripe Connect, test mode | Decided |
| File storage | Cloudflare R2, public bucket for public images (S3-compatible, free tier) | Decided v2 |
| Image processing | Intervention Image (WebP, 3 sizes) on upload | Decided v2 |
| Email | Resend free tier in production; Mailpit locally | Decided |
| API docs | Scramble (OpenAPI auto-generated from Form Requests and Resources) | Agreed design |
| Typed client | `openapi-typescript` to generate TS types into `packages/api-types` | Agreed design |
| Client data | TanStack Query (client side); react-hook-form + Zod for forms | Proposed |
| Testing | Pest (backend), Playwright (E2E), plus a concurrency script | Agreed design |
| Local environment | Docker Compose | Decided (blueprint) |
| CI/CD | GitHub Actions: CI per app with path filters; API deploy to VPS over SSH | Agreed design |

### 14.2 Monorepo layout (Decided: monorepo)

```
commercehub/
├── apps/
│   ├── api/                 # Laravel (standalone composer project)
│   └── web/                 # Next.js — platform, storefronts, vendor, admin
├── packages/
│   └── api-types/           # generated from OpenAPI
├── infra/
│   ├── docker-compose.yml       # local
│   ├── docker-compose.prod.yml  # VPS
│   └── Caddyfile
├── docs/                    # ADRs, ERD, API contract, demo guide
├── .github/workflows/       # api.yml + web.yml (path filters)
└── pnpm-workspace.yaml      # JS workspaces only
```

### 14.3 Laravel internal structure (Agreed design)

No modules package. Organized by domain, with thin controllers:

```
app/Domain/{Identity,Stores,StorePages,Catalog,Cart,Checkout,Orders,Inventory,Payments,Coupons,Newsletter,Alerts,Reporting}/
    Actions/  Models/  Enums/  Policies/  Data/  Exceptions/
app/Http/Controllers/Api/{Public,Customer,Vendor,Admin,Webhooks}/
app/Http/Requests/   app/Http/Resources/   app/Http/Middleware/
```

- **Vendor endpoints** live under `/api/vendor/...`. The store is **always resolved from the authenticated user, never from request input**.
- Authorization uses Laravel Policies everywhere.
- Middleware: `BlockDemoMutations` (admin), demo restrictions (vendor/customer), `EnsureStoreWritable` (vendor).

### 14.4 Next.js route groups (Agreed design)

- `(platform)` — home, global search, store directory.
- `s/[store]` — storefront landing page and product pages.
- `(account)` — `/cart` (grouped by store), `/checkout/[storeSlug]`, `/checkout/[storeSlug]/return`, orders.
- `vendor/` — vendor dashboard.
- `admin/` — platform admin.
- `api/revalidate` — on-demand revalidation endpoint (§14.5).

### 14.5 Storefront caching & revalidation (Decided v2)

- **Cache tags:**

| Page | Tags |
|---|---|
| Store landing page `/s/{store}` | `store:{id}` |
| Product page | `product:{id}`, `store:{id}` |
| Platform home | `featured`, `store-directory` |

- **Stock is never baked into ISR pages.** Availability is fetched client-side from `GET /api/variants/availability?ids=...` (public, rate-limited). Otherwise every sale would require a revalidation.
- **Laravel side:** domain events (product price/status change, archive, publish, theme change, store status change, featured moderation, demo reset) dispatch a `RevalidateStorefront` job:
  - `afterCommit`;
  - `ShouldBeUnique` per store for 10 seconds (debounce);
  - calls Next.js with the affected tags.
- **Next.js side:** `POST /api/revalidate`, protected by `Authorization: Bearer ${REVALIDATE_SECRET}`, body `{ "tags": [...] }`, calls `revalidateTag` for each tag.
- **Fallback:** time-based revalidation every hour.
- Global search and all authenticated pages are dynamic (no ISR).
- Checkout remains server-authoritative, so a briefly stale price on a cached page can never be charged.

---

## 15. Authentication — BFF Pattern (Decided — consequence of having no custom domain)

### 15.1 Why BFF

The frontend is on `*.vercel.app` and the API is on the VPS. These are different domains, so Sanctum SPA cookie auth cannot work.

```
Browser ──(same-origin httpOnly cookie)──► Next.js /bff/* ──(Bearer token)──► Laravel API
Stripe ──────────────────────────────────────────────────(signed webhooks)──► Laravel API
Laravel ─────────────────────────────(Bearer REVALIDATE_SECRET)──► Next.js /api/revalidate
```

### 15.2 How it works

- **Login, register and logout** are dedicated Next.js Route Handlers.
  - Login and register receive a Sanctum token from Laravel and store it in an httpOnly cookie (`secure`, `sameSite=lax`). **The token is never returned to browser JavaScript.**
  - Tokens expire after 7 days. Logout deletes the token server-side.
- **Generic proxy:** `/bff/[...path]` attaches the Bearer token and forwards the request to Laravel.
  - **Path validation:** any segment that is empty, `.` or `..` is rejected with `400`.
  - **CSRF protection:** mutations are rejected unless the `Origin` header equals `APP_ORIGIN`.
  - The request body is forwarded as `arrayBuffer`, so multipart image uploads work.
- **Server Components** read the token with `cookies()` and call Laravel directly.
- **Rate limiting:** Laravel sees Vercel's IP, not the client's.
  - The BFF sends `X-Client-IP` together with `X-BFF-Secret`.
  - Laravel trusts `X-Client-IP` only when the secret is valid.
  - Authenticated routes are limited per `user_id`.

```ts
// apps/web/app/bff/[...path]/route.ts
import { cookies } from 'next/headers';
import type { NextRequest } from 'next/server';

const API = process.env.API_INTERNAL_URL!;

async function handler(req: NextRequest, { params }: { params: Promise<{ path: string[] }> }) {
  if (req.method !== 'GET' && req.headers.get('origin') !== process.env.APP_ORIGIN) {
    return Response.json({ message: 'Forbidden' }, { status: 403 });
  }

  const { path } = await params;
  if (path.some((s) => s === '' || s === '.' || s === '..')) {
    return Response.json({ message: 'Bad request' }, { status: 400 });
  }

  const token = (await cookies()).get('ch_session')?.value;

  const res = await fetch(`${API}/api/${path.map(encodeURIComponent).join('/')}${req.nextUrl.search}`, {
    method: req.method,
    headers: {
      Accept: 'application/json',
      ...(req.headers.get('content-type') && { 'Content-Type': req.headers.get('content-type')! }),
      ...(token && { Authorization: `Bearer ${token}` }),
      'X-Client-IP': req.headers.get('x-forwarded-for')?.split(',')[0]?.trim() ?? '',
      'X-BFF-Secret': process.env.BFF_SHARED_SECRET!,
    },
    body: ['GET', 'HEAD'].includes(req.method) ? undefined : await req.arrayBuffer(),
    cache: 'no-store',
  });

  return new Response(res.body, {
    status: res.status,
    headers: { 'Content-Type': res.headers.get('content-type') ?? 'application/json' },
  });
}

export { handler as GET, handler as POST, handler as PATCH, handler as PUT, handler as DELETE };
```

### 15.3 Data fetching

- **Public catalog and store pages:** fetched server-side without auth, using ISR with tags (§14.5). Stock is fetched client-side.
- **Cart, orders, vendor and admin pages:** fetched client-side with TanStack Query through `/bff`.

---

## 16. Deployment & Operations

### 16.1 Hosting (Decided)

- **Frontend:** **Vercel** (Decided v2), because it runs Next.js natively; Cloudflare would need the OpenNext adapter and has runtime limits. Root directory: `apps/web`.
- **Backend and database:** the existing **VPS**, running Docker Compose.
- **No custom domain** for now. If one is added later, nothing changes architecturally (image base URL and API URL are env values).

### 16.2 HTTPS without a domain (Agreed design)

- Use **sslip.io** (for example `api.203-0-113-10.sslip.io`) with **Caddy**, which obtains Let's Encrypt certificates automatically.
- **Never expose the API over plain HTTP.**

### 16.3 VPS services

`caddy` · `api` (php-fpm or FrankenPHP) · `queue` (worker) · `scheduler` · `postgres` · `redis`

- PostgreSQL is reachable on the internal Docker network only, and is never exposed publicly.
- Product images and store logos are stored in a public Cloudflare R2 bucket (§6.1). The database stores object keys, not URLs.
- A daily `pg_dump` runs from cron. The backup and recovery assumptions are documented in the README.
- The scheduler runs the nightly demo reset (§3.2), any reservation safety-net job, and (P2) the expired-sandbox cleanup (§3.4).
- Separate dev and production configuration. `.env.example` contains placeholders only.
- Required secrets (placeholders in `.env.example`): Stripe restricted key, webhook signing secret(s), Stripe payment method configuration ID, `BFF_SHARED_SECRET`, `REVALIDATE_SECRET`, R2 credentials, `R2_PUBLIC_BASE_URL`, Resend key.

### 16.4 Email

- **Resend** (free tier) in production; **Mailpit** locally.
- Emails sent: order confirmation, cancellation and refund notices, store approval and rejection.
- **Not sent:** newsletters or any email to newsletter subscribers (§5.4, collection only).

---

## 17. Open Items & Assumptions

### 17.1 Resolved in v2

| # | Item | Decision |
|---|---|---|
| 1 | Featured products interpretation | Vendor nominates, admin approves; admin can also feature directly |
| 2 | Displayed prices exclude tax | Yes, with an "excl. tax" label; tax added at checkout |
| 3 | Email verification before purchase | Not required in MVP |
| 4 | Saved address book | No; address snapshot on order only (P2). Table `user_addresses` exists in schema v4 for P2 (§13.3) |
| 5 | Per-variant images | No; product-level only (P2). Column `product_images.variant_id` exists in schema v4, always `NULL` in MVP (§6) |
| 6 | Who can cancel a paid, unfulfilled order | Customer, store vendor, platform admin |
| 8 | Frontend host | Vercel |

### 17.2 Still open — must verify before Stripe work starts

| # | Item | Action |
|---|---|---|
| 7 | Stripe platform account country and Connect availability in test mode | Stripe may not support businesses based in the developer's country. Create the platform account under a supported country (e.g. US) and use **test mode only** (never activate live). Confirm that Connect destination charges work in test mode before building. |
| 9 | Accounts v2 event format | Verify how capability changes are delivered for Accounts v2 (v2 "thin" events via event destinations vs classic webhooks). Schema v4 already supports both (`payment_events.endpoint`, `payload_format`, §12.2); confirm the handler design. |

### 17.3 Open from the v3 schema-sync pass — confirm with ahmed

Defaults below are already written into this spec so work is not blocked.

| # | Item | Default in v3 | Sections |
|---|---|---|---|
| 10 | Newsletter scope (**still open**: collect + CSV export / vendor-sent campaigns / drop from MVP) | **Collection + vendor CSV export only.** CommerceHub never sends to subscribers. Kept until ahmed decides. | §5.4, §16.4 |
| 11 | Newsletter opt-in | Single opt-in with explicit consent checkbox (double opt-in needs a new column, §13.4) | §5.4, §13.4 |
| 12 | Newsletter priority | P1, ships with the landing page builder | §5.4, §18.2 |
| 13 | `store_status_history` priority | P0 | §2.2.1 |
| 14 | `admin_alerts` priority, and whether admins also get an email | P0; email is P2 | §4.5 |
| 15 | Store logo limits | 2 MB, WebP at 128 and 512 px, no crop; P0 | §6.1.1 |
| 16 | Source of truth for the data model | `CommerceHub-schema-v5.sql` (schema v4 + late-payment fix; ERD-v4.csv is not in the project files) | Header, §13 |
| 17 | Admin access to newsletter lists | Counts only, not the email lists | §5.4 |
| 18 | Rate-limit numbers (resubmission, newsletter, sandbox) | 3/24 h, 5/min + 20/h per IP, 3/h per IP | §2.2.1, §5.4, §3.4 |

---

## 18. Scope & Priorities

### 18.1 P0 — the project is not complete without these

- Auth (BFF) and multi-role accounts.
- Store registration, admin approval/rejection/resubmission with store status history, store logo, and Stripe Connect onboarding.
- Admin alerts inbox (refund failures, auto-refunds, failed webhooks). *(v3 guess)*
- Vendor catalog: products, variants, images (processed WebP), stock.
- Platform home: Hero, store directory, global search with store names.
- Storefront landing page (published sections) and the fixed product page, with tag-based revalidation.
- Cart: guest `localStorage` → merge on login → per-store database cart, grouped cart page.
- Server-authoritative checkout: totals, tax, shipping, commission; one pending order per store.
- Inventory reservation, commit and release, plus movements.
- Stripe Checkout with destination charges and verified, idempotent webhooks; unpaid-order endings; auto-refund path.
- Order state machine and status history (with reasons).
- Vendor and admin order management; store suspension behaviour.
- Tenant isolation (composite FKs and policies) with IDOR tests.
- Demo accounts, read-only demo admin, nightly reset.

### 18.2 P1

- Landing page builder UI (section editing, reorder, draft/publish, theme).
- Coupons.
- Cancellation after payment with refund (reverse transfer + application fee refund).
- Featured product nomination and moderation.
- Customer order history.
- Vendor and platform stats.
- Emails (Resend).
- Store newsletter signup: Newsletter CTA section, subscribe/unsubscribe, vendor list and CSV export. *(v3 guess)*

### 18.3 P2 — cut first if time is short

- Ephemeral per-visitor sandbox store (24h).
- Sales trend charts.
- Per-variant images.
- Saved address book.
- Advanced filters.
- Email notification to admins for new alerts.

Tables for P2 features (`user_addresses`, `sandbox_sessions`, `product_images.variant_id`) are created by the first migration so later features need no schema change, but they have no endpoints until built.

### 18.4 Explicitly out of scope

- A unified cross-store cart and order splitting.
- Store staff or multiple users per store.
- Custom domains and subdomains per store.
- Free-form drag and drop, custom CSS or HTML in the page builder.
- Per-store tax and shipping rules.
- Multi-jurisdiction tax and Stripe Tax.
- Internal payouts or balance system (handled by Stripe).
- Returns after shipping, partial refunds.
- Delayed payment methods (ACH, bank debits).
- Reviews, ratings, customer–vendor messaging.
- Multiple warehouses, ERP, accounting.
- Subscriptions, multiple payment providers, multiple currencies.
- Native mobile apps, recommendation engine, shipping-provider integrations.
- Microservices or multi-region infrastructure.

---

## 19. Security Baseline (Project-specific)

- **Totals and prices are always computed server-side.** The frontend sends only variant IDs and quantities.
- Every vendor operation is scoped to the authenticated user's store. Cross-store access returns `404`.
- Suspended stores are read-only for the vendor (except fulfillment updates) via `EnsureStoreWritable`.
- Admin operations are behind Policies. Demo users are blocked by middleware.
- Verified Stripe webhooks are the only source of payment truth.
- Webhook processing is idempotent; checkout sessions and refunds use idempotency keys.
- Stripe API calls are never made inside DB transactions; failures use compensating actions.
- Rate limits apply to: auth, `/cart/preview`, `/variants/availability`, checkout, store registration and resubmission, search, newsletter subscribe, and (P2) sandbox creation.
- Image uploads go through the API only: content-based MIME validation, 5 MB max (2 MB for logos), re-encoded to WebP, EXIF stripped, random keys. Only public assets are stored in the public bucket.
- Newsletter: explicit consent checkbox, identical `202` response for every subscribe outcome (no email enumeration), signed unsubscribe URLs, subscriber lists visible only to the owning vendor.
- Admin alert messages and context never contain tokens, secrets or card data.
- `payment_events.livemode` is constrained to `false`: live Stripe events are rejected at the database.
- The revalidation endpoint requires `REVALIDATE_SECRET`.
- The BFF rejects path traversal segments and cross-origin mutations.
- Landing page section props are validated against per-type schemas. Arbitrary HTML is never rendered.
- Redirects after login accept only relative paths (prevents open redirects).
- No secrets in the repo or client bundle; Stripe restricted keys.
- Logs must never contain tokens, secrets or payment data.

---

## 20. Testing Strategy

### 20.1 Unit tests

- Totals: tax, shipping threshold, commission, rounding, percentage-discount rounding and cap.
- Coupon eligibility.
- Order state machine (including `cancelled` only from `confirmed`).
- Store status transitions (`rejected → pending`, suspend/reactivate).
- Merge rules.
- `cart_hash` stability (order-independent).
- Section schema validation.
- Policies.

### 20.2 Integration tests (Pest)

- Checkout creation and rollback on failure; compensating release when the Stripe call fails.
- One pending order per store: same cart returns the same session; changed cart expires the old one; concurrent requests produce one order.
- Reservation, commit, release and restock (exactly once).
- Unpaid endings: session expired, async failed, customer abandon (including the "already paid" race), store suspended.
- Webhook signature verification and duplicate-event handling.
- Amount mismatch and not-payable orders → auto-refund path.
- Late payment with coupon reuse: expire an order with coupon X, place and pay a second order with X, then deliver `checkout.session.completed` for the first order. Expect the first order `expired/refund_pending`, the refund job queued, and the second order untouched. *(v5)*
- State machine: `cancelled → confirmed`, `expired → confirmed` and an illegal status history row are rejected by the DB guard. *(v5)*
- Cancellation with refund.
- Coupon once-per-customer behaviour, including release on every `expired` path and no release after payment.
- Cart cleared only on commit.
- Revalidation job dispatched (and debounced) on product/store changes.
- Image upload validation (wrong type, oversize, spoofed extension).
- **IDOR tests:** vendor A tries to read or modify vendor B's products, orders and coupons, and must get `404`.
- Demo admin mutations return `403 DEMO_READ_ONLY`.
- Store status: every transition writes exactly one `store_status_history` row; an illegal transition is rejected; resubmission rate limit is enforced. *(v3)*
- Admin alerts: auto-refund and `refund_failed` raise one alert; a duplicate webhook does not raise a second open alert; resolve sets `resolved_at`/`resolved_by`. *(v3)*
- Newsletter: subscribe returns `202` for new, duplicate and re-subscribe; consent is required; a store that cannot sell returns `404`; an unsigned or tampered unsubscribe URL is rejected; vendor A cannot list or export vendor B's subscribers (`404`). *(v3)*
- Logo upload: same validation tests as product images; replacing a logo deletes the old objects only after commit. *(v3)*
- A live-mode Stripe event is rejected (`livemode` CHECK). *(v3)*

### 20.3 Concurrency proof

- A standalone script (an Artisan command or k6) fires about 20 concurrent checkouts against stock of 5.
- It asserts that exactly 5 succeed, and that `reserved ≤ on_hand` holds throughout.
- A second run fires concurrent checkouts **from the same user and store** and asserts exactly one pending order exists.
- The results are documented in the case study.

### 20.4 End-to-end tests (Playwright)

- Guest browses → adds to cart from two stores → is redirected to login → cart is merged and grouped → checkout one store with test card → order is confirmed → only that store's cart is cleared.
- Global search shows the store name on each product.
- Vendor: registers a store → admin rejects → vendor edits and resubmits → admin approves → vendor adds a product → product appears on the storefront.
- Vendor edits the landing page → publishes → the public page updates.
- Paid order is cancelled → refunded → stock is restored.
- Admin suspends a store → storefront shows "unavailable" → checkout is blocked.
- Demo admin clicks an action → sees the demo message.
- Unavailable or invalid checkout is rejected.

---

## 21. Timeline

- **Original blueprint estimate** (single store): 14–18 working days.
- **Revised estimate** (multi-store): **22–28 working days**.
- The main additions are Stripe Connect, the landing page builder, the vendor dashboard, and tenant isolation with its tests. The v2 decisions add little scope but must be built in from the start (they change the schema).
- Cut P2 first, then P1 items in reverse order of demo value.

---

## 22. Definition of Done

- [ ] A visitor completes the guest → login → merge → checkout journey with demo data and a Stripe test card.
- [ ] Global search shows products with their store names.
- [ ] A new vendor registers, is approved, completes Stripe onboarding, and sells.
- [ ] A vendor customizes and publishes a landing page.
- [ ] Totals, tax, shipping and commission are computed only by the backend and verified against Stripe.
- [ ] Inventory cannot oversell under concurrent checkout, and a customer cannot hold two pending orders in one store (proven by the concurrency script).
- [ ] Webhooks are verified and idempotent. Refund and cancellation restore stock exactly once. Every unpaid order ends as `expired` and releases its coupon.
- [ ] Cross-store access is impossible (DB constraints + tests).
- [ ] Demo accounts work, the demo admin is read-only with a clear message, and the nightly reset runs.
- [ ] Critical business rules have automated tests, and CI runs lint, type checks and tests.
- [ ] OpenAPI docs, ADRs, the ERD and schema matching the migrations (v4 or later), setup instructions and a demo guide are available.
- [ ] Deployed: frontend on Vercel, API, database and Redis on the VPS over HTTPS.
- [ ] No real secrets, credentials or payment data are committed.

---

## 23. Next Steps

1. Verify the two Stripe items in §17.2.
2. ~~Update the ERD to v4 with §13.2.~~ Done: `CommerceHub-schema-v4.sql`, then `CommerceHub-schema-v5.sql` (late-payment fix, checked by `verify-late-payment-refund.sql`). Add `CommerceHub-ERD-v4.csv` (or a rendered ERD) to the project files and `docs/`, and fold the §13.4 notes into the next revision when convenient.
3. Confirm the v3 defaults in §17.3.
4. **API contract:** four groups (Public, Customer, Vendor, Admin) plus webhooks and the revalidation callback. For each endpoint: request, response, errors, authorization, pagination. Also a unified error format, including codes such as `DEMO_READ_ONLY`, `INSUFFICIENT_STOCK`, `STORE_UNAVAILABLE`, `ORDER_ALREADY_PAID`, `PAYMENT_PROVIDER_UNAVAILABLE`. Include the newsletter and admin-alert endpoints (§5.4, §4.5).
5. Write ADRs for the main decisions: BFF auth, the reservation model, the composite-FK tenancy, destination charges, the section-based page builder, one-pending-order checkout, unpaid order lifecycle (`expired` vs `cancelled`), public image storage, tag-based ISR revalidation.
6. Phase 0 setup: monorepo, Docker, CI, design tokens.

---

## 24. Changelog

### 24.1 v3 — schema-v4 sync pass + v5 late-payment fix (2026-12-09)

| # | Drift | Change | Sections |
|---|---|---|---|
| 1 | Spec pointed at `ERD-v3.csv` and said "must be updated to v4" | `CommerceHub-schema-v4.sql` is the source of truth; 19 domain tables with priority per table | Header, §13, §23 |
| 2 | `store_status_history` unspecified | Specified (single `ChangeStoreStatus` action, DB-checked transitions, used for resubmit rate limit) | §2.2.1 |
| 3 | `admin_alerts` unspecified | Specified (types, dedupe, after-commit, resolve flow) | §4.5 |
| 4 | `store_newsletter_subscribers` and the Newsletter CTA had no spec | Collection-only newsletter: endpoints, consent, signed unsubscribe, rate limits, vendor export, privacy | §5.2, §5.4, §16.4, §19 |
| 5 | `user_addresses` contradicted "no address book" | Kept as P2 table, no endpoints in MVP; orders still snapshot | §13.3, §17.1 |
| 6 | `sandbox_sessions`, `is_sandbox` flags unspecified | Data model and flow for the P2 sandbox, incl. shared Stripe test account | §3.4 |
| 7 | `product_images.variant_id` contradicted "product-level only" | Kept for P2, always `NULL` in MVP | §6 |
| 8 | Spec said logo is in `stores.theme` | Logo is `stores.logo_object_key`, with upload rules | §5.2, §6.1.1 |
| 9 | §2.4 still "Assumption — confirm" though §17.1 resolved it | Marked Decided v2 | §2.4 |
| 10 | Undocumented columns (`demo_role`, Stripe sync fields, variant `status`/`position`, `payment_events` routing/outcome/livemode) | Documented | §3.1, §6, §12.1, §12.2 |
| 11 | §10.5 moved a late-paid `expired` order to `cancelled`, which could collide with a reused coupon (`23505`) and leave a paid customer unrefunded | Late payment keeps `status = expired` and refunds on `payment_status`; `expired` and `cancelled` are terminal; `pending_payment → cancelled` only for `AMOUNT_MISMATCH`; DB trigger and history CHECK enforce the machine (schema v5) | §10.1, §10.5, §11, §13.2, §20.2 |

### 24.2 v2 — gap-resolution pass (2026-12-09)

| # | Gap | Decision | Sections |
|---|---|---|---|
| 1 | Unpaid order endings undefined; coupon slot could stay locked | Every unpaid ending → `expired`; `cancelled` only after payment; abandon expires the Stripe session first | §10.1, §10.2, §11 |
| 2 | Double checkout created duplicate reservations; cart clearing undefined | One pending order per user per store (partial unique index + `cart_hash`); reuse or replace; Stripe call outside transaction; cart cleared on commit | §7.4, §10.3, §13.2 |
| 3 | `/checkout` did not identify the store | `/checkout/{store-slug}`; cart page and cart APIs grouped by store | §7.1, §14.4 |
| 4 | Delayed payment methods break reservation TTL | Payment Method Configuration with immediate methods only; `expires_at` 31 min | §9.4, §12.1 |
| 5 | Amount mismatch left a paid customer in limbo | Unified auto-refund path (release + refund + admin alert) | §10.5, §12.1 |
| 6 | "Private R2" conflicted with public ISR pages | Public bucket for public images; uploads via API with processing; custom loader | §6.1, §16.3, §19 |
| 7 | ISR revalidation only on publish | Tag-based revalidation from Laravel jobs; stock fetched client-side | §14.5 |
| 8 | Rejected/suspended store behaviour undefined | Resubmit flow; suspension rules for orders, carts and dashboard | §2.2, §2.3 |
| — | Technical notes | Discount rounding; BFF path validation + register handler; demo reset procedure; gross commission label | §8.2, §15.2, §3.2, §4.4 |
