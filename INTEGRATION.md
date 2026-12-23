# Connecting the frontend to the backend

Checked against the code on 2026-12-21, the cart parts on 2026-12-22, checkout and the payment result on 2026-12-23, opening a store and Store settings on 2026-12-23 (plan 05, not merged yet). Paths starting with `app/` are in `frontend/`.

## Request flow

```
Browser ── /bff/... ──► Next.js route handler ─┐
                                               ├─ callLaravel() ──► Laravel /api/...
Server Component ── helper (get*.ts) ──────────┘
```

A request to Laravel carries JSON (`body`) or a form with a file (`form`), never both. `callLaravel()` sends `X-BFF-Secret`, `Accept-Language`, `Authorization: Bearer <token>` when a token is given, and `X-Client-IP` on Vercel only. The token stays on the server: it is in the `httpOnly` cookie `ch_session` and never in an answer to the browser.

| `callLaravel()` answer | Meaning |
|---|---|
| `{ kind: "ok", data }` | The answer matched the Zod schema |
| `{ kind: "refused", status, error, retryAfter }` | 4xx with Laravel's `code`, `message`, `errors`, `details` |
| `{ kind: "unavailable" }` | Unreachable, timeout (8 s by default), 5xx, wrong secret, or an answer that doesn't match the schema |

## API conventions

- One item: `{ "data": {...} }`. List: `{ "data": [...], "links", "meta" }`.
- Error: `{ "code", "message", "errors" }`, sometimes with `details`. `errors` holds field messages for `VALIDATION_FAILED`, otherwise `null`. All codes: `backend/app/Support/ErrorCode.php`.
- Another store's or customer's record answers `404`, never `403`.
- Ids are integers, money is integer cents, dates are ISO-8601.

| Status | Values |
|---|---|
| Order | `pending_payment`, `confirmed`, `expired`, `cancelled` |
| Payment | `unpaid`, `paid`, `failed`, `refund_pending`, `refunded`, `refund_failed` |
| Delivery | `unfulfilled`, `processing`, `shipped`, `delivered` |
| Store | `pending`, `active`, `suspended`, `rejected` |

## Settings that must agree

| Backend (`backend/.env`) | Frontend (`frontend/.env`) |
|---|---|
| `BFF_SHARED_SECRET` | `BFF_SHARED_SECRET`, same value. The frontend needs one even locally |
| `FRONTEND_URL` | `APP_ORIGIN`, same address |
| `APP_URL` | `API_INTERNAL_URL`, without `/api` |
| `REVALIDATE_SECRET` | `REVALIDATE_SECRET`, same long random value |
| `NEXT_REVALIDATE_URL` | The site's `/api/revalidate` address, as the queue worker reaches it |

Other backend settings integration needs: `STRIPE_KEY`, `STRIPE_WEBHOOK_SECRET` and `STRIPE_PMC_ID` for checkout, `IMAGES_DISK` (with the `R2_*` keys in production) for images.

## How to connect a page

1. Find the helper. Most helpers have a `SWAP POINT` comment that names the endpoint: `grep -rn "SWAP POINT" app`. The comments come from the plan, so check the path in `backend/routes/api.php`; some differ.
2. Read the endpoint in the contracts and its `Resource` and `Request` classes.
3. Check `api-gaps.md` and the mismatches below. If data is missing, settle that first.
4. **Read:** replace the helper's body with `callLaravel()` and a `zod/mini` schema. Keep its name and return shape. `null` means not found, a thrown error means "didn't load". Private pages call a `require*` function from `currentUser.ts` first, inside `<Suspense>`.
5. **Change:** add a handler in `app/bff/`. Copy the order in `app/bff/me/route.ts` (`PATCH`): `refuseForeignRequest`, cookie, `readBffBody`, `callLaravel`, `bffFailure`. The browser helper calls it with `sendToBff()` and returns an `ActionResult`.
6. Map error codes to translated texts in both languages. Don't show Laravel's `message`.
7. Update the tables below.

## Endpoint status

### Connected

| Browser calls | Laravel |
|---|---|
| `POST /bff/auth/login`, `register`, `logout` | `POST /api/auth/login`, `register`, `logout` |
| `POST /bff/auth/forgot-password`, `reset-password` | `POST /api/auth/forgot-password`, `reset-password` |
| `POST /bff/auth/email/code`, `email/confirm` | `POST /api/auth/email/code`, `email/confirm` |
| `GET`, `PATCH /bff/me` | `GET`, `PATCH /api/me` (`store.status_reason` too) |
| `POST /bff/stores` | `POST /api/stores` |
| `GET /bff/store-slugs/{slug}` | `GET /api/store-slugs/{slug}` |
| `PATCH`, `DELETE /bff/vendor/store` | `PATCH`, `DELETE /api/vendor/store` |
| `POST`, `DELETE /bff/vendor/store/logo` | `POST`, `DELETE /api/vendor/store/logo` |
| `POST /bff/vendor/store/resubmit` | `POST /api/vendor/store/resubmit` |
| Server Component (Create store, Store settings) | `GET /api/vendor/store` |
| Server Component (Store settings) | `GET /api/vendor/store/history` |
| Server Component | `GET /api/categories` |
| Server Component (admin page) | `GET /api/admin/categories` |
| `POST /bff/admin/categories`, `PATCH`, `DELETE /bff/admin/categories/{categoryId}` | `POST /api/admin/categories`, `PATCH`, `DELETE /api/admin/categories/{category}` |
| Server Component | `GET /api/home`, `GET /api/stores`, `GET /api/stores/{slug}`, `GET /api/stores/{slug}/products`, `GET /api/stores/{slug}/products/{productSlug}`, `GET /api/search` |
| `GET /bff/search` | `GET /api/search` |
| `GET /bff/variants/availability` | `GET /api/variants/availability` |
| `GET /bff/cart` | `GET /api/cart` |
| `POST /bff/cart/preview`, `merge` | `POST /api/cart/preview` (guest), `POST /api/cart/merge` |
| `PUT`, `DELETE /bff/cart/items/{variantId}` | `PUT`, `DELETE /api/cart/items/{variantId}` |
| `GET /bff/checkout/{storeSlug}/quote` | `GET /api/checkout/{storeSlug}/quote` |
| `POST /bff/checkout/{storeSlug}` | `POST /api/checkout/{storeSlug}` |
| `GET /bff/orders/{number}/status` | `GET /api/orders/{number}/status` |
| `POST /bff/orders/{number}/abandon` | `POST /api/orders/{number}/abandon` |
| Server Component (payment result page) | `GET /api/orders/{number}` |

Catalogue reads are cached with `"use cache"` and `cacheTag(CATALOGUE_TAG)` via `app/helpers/website/catalogCache.ts` (hours on success, about 5 minutes on failure). Cart requests are never cached: the `/bff/cart` handlers answer with `Cache-Control: no-store`. The seller dashboard pages other than Store settings, the landing page builder and the store page's landing sections (bridged to real categories by slug in `catalogFallback.sectionCategoryId`), the vendor product form and admin featured products stay on sample data. One request goes the other way: Laravel calls `POST /api/revalidate` (see "Cache refresh").

### The cart

The cart is on `main` in both repositories since 2026-12-22 (backend PR #10, frontend PR #30).

- **Guest:** the lines are in `localStorage` under `commercehub.cart.v2` (`{ variant_id, quantity }`, 50 at most). `preview` prices them while bags are on screen.
- **Signed in:** Laravel holds the cart. "Add to cart" sends one line to `merge`; quantity changes and removals use `PUT` and `DELETE`.
- **After sign-in:** the browser merges the guest lines with a `merge_id`, so a retry isn't added twice (table `cart_merges`, pruned after 30 days by the scheduler). An unfinished merge is in `commercehub.cart-merge.v1`, the merge notice in `commercehub.cart-merge-notice.v1`.
- **Sign-out:** empties this browser only. The saved cart stays.

| Page or part | Cart data |
|---|---|
| "Add to cart", header count, cart page, home bags, "Still in your cart" | The real cart |
| Checkout | Real items, Laravel's totals, address and payment (see below). The coupon field is hidden until plan 11 |
| Payment result | The real order. After a confirmed order, "Still in your cart" shows the real cart |
| The `?mock=` states of checkout | Sample bags only, and "Pay" is off |
| Orders and "Buy again" | Sample orders. "Buy again" says it isn't connected (plan 08) |

### Checkout and the payment result

Checkout (plan 04) is on `main` in both repositories since 2026-12-23 (backend PR #11, frontend PR #31). It isn't known to be deployed: deploy the backend first (see "Deploy checkout").

- **Totals:** the quote is asked for the saved bag, and again when the bag changes; only the newest answer counts. With too little stock it isn't asked. "Pay" is off until the bag on screen has its quote.
- **Pay:** Laravel makes the order, or returns the unpaid one of the same bag and total (with at least 5 minutes left), and the browser opens its Stripe page. The frontend accepts `checkout_url` only as `https` on `checkout.stripe.com`.
- **Return:** the result page reads the order on the server. While the payment is being confirmed, the browser asks for the status every 4 seconds, 8 times, then offers "Check again". A changed status reloads the page data.
- **Unpaid order:** "Continue payment" opens the same Stripe page. "Cancel this order" calls abandon.
- **Access:** signed out → sign in and come back. Another shopper's order, or a wrong number → page not found. No usable answer from Laravel → "didn't load, try again".
- **Demo logins:** an order shows the city, the country and a hidden name, not the street, postal code or phone.
- **`?mock=`:** of checkout and the payment result, only checkout still has these states.

### Opening a store and Store settings

Plan 05, in backend PR #12 and frontend PR #32, not merged yet.

- **Create store:** the server reads the person's store. No store → the form; rejected → "Fix and resend" with the saved values and the admin's reason; any other status → Store settings. The web address is checked while typing; the answer is a hint, and `POST /stores` decides.
- **Send:** the store with its color and typeface, then the logo. If only the logo fails, the store is sent and Store settings says to add the logo again. After no usable answer, a 429 or `STORE_ALREADY_EXISTS`, the page asks `/bff/me` before it shows an error.
- **Resend:** texts and look, then the logo, then `resubmit`. A step that fails stops the rest. After 3 resends in 24 hours the answer is `429 RESUBMIT_LIMIT_REACHED` with `Retry-After`.
- **Store settings:** the real store and its history. Saving sends the name and description, then the logo, and only what changed. Color and typeface are not edited here (plan 10).
- **Delete:** the seller types the store's address. The button is off for a store with orders, payouts or balance entries and for a demo account, and the panel is hidden on a suspended store. Laravel also refuses the demo store.
- **Which store:** `PATCH vendor/store`, logo upload and removal, and `resubmit` carry `store_id`, the store the page shows. `/bff` requires it (`400` without it); Laravel takes it as optional, so the backend can be deployed first. Another store's id answers `409 STORE_CHANGED` and nothing changes; Store settings or "Fix and resend" then loads again and says it was out of date. `DELETE` carries the store's address (`slug`) instead: the wrong one answers `422` on `slug`, with the same reload.
- **Logo on public pages:** the logo is on the name band of the storefront (`StoreBandLogo`) and on the store pictures of the home page, `/stores` and "Store unavailable" (`StorePhoto`). On those pictures a store's own photo would come first. Laravel keeps none, so `catalogFallback.ts` supplies a stand-in (`hero_image.is_stand_in`), which gives way to the logo and shows for a store without one. A store whose address matches a sample store, as every seeded catalogue store does, keeps that sample photo instead of its logo.
- **Dashboard frame:** the store's name, status and reason come from `Me.store`. The other dashboard pages show sample data, say so in a line at the top, and keep their `?mock=` states. Create store, Store settings and the status banner have none.

### File uploads through `/bff`

- `callLaravel()` and `sendToBff()` take `form` (`FormData`) in place of `body`; `fetch` writes the `Content-Type`.
- `POST /bff/vendor/store/logo` takes one file in the field `logo` and the store's id in `store_id`. It counts the bytes it reads and stops past 2 MB (plus 16 KB for the form), answering `422` on `logo` without calling Laravel. A request that isn't exactly one `logo` and one `store_id` gets `400`.
- Laravel takes JPEG, PNG or WebP, up to 2 MB and 12 megapixels, and keeps a 128 and a 512 size. The local container's PHP limits are `upload_max_filesize` 2M and `post_max_size` 8M.
- Time limits: 20 s for the call to Laravel, 30 s for the route (`maxDuration`), 35 s in the browser.

### Cache refresh

- The `/bff` store handlers clear `CATALOGUE_TAG` right after a successful open, change, logo upload or removal, or delete. A resend clears nothing: a store waiting for review isn't public.
- For every other change, such as an approval, Laravel's queued `RevalidateStorefront` job posts `{ "tags": [...] }` to `NEXT_REVALIDATE_URL` with `Authorization: Bearer <REVALIDATE_SECRET>`. It sends nothing when the URL is blank, and tries 3 times before it logs the failure.
- `app/api/revalidate` accepts 1 to 50 tags of the forms `store:{id}`, `product:{id}`, `featured` and `store-directory`, then clears the **whole** catalogue cache (plan 05, D6). A wrong secret, or none set in the frontend, gets `401`; another body gets `400`.

**Local, on Linux:** with a firewall such as ufw, containers can't reach the site on port 3000. The refresh then times out, and an approval can take hours to show locally. This rule allows it with Docker's default addresses:

```sh
sudo ufw allow from 172.16.0.0/12 to 172.17.0.1 port 3000 proto tcp
```

### Built in Laravel, not connected

| Area | Endpoints (under `/api`) |
|---|---|
| Vendor money | `GET vendor/balance`, `vendor/ledger`, `vendor/payouts` |
| Vendor products | `GET`, `POST vendor/products`, `GET`, `PATCH`, `DELETE vendor/products/{product}`, plus its `images` and `variants`; `POST vendor/variants/{variantId}/stock-adjustments`, `GET vendor/inventory/movements` |
| Admin | `POST admin/stores/{store}/approve`, `reject` |

### Planned in the contracts, not built in Laravel

- **Customer:** order list, cancel.
- **Vendor:** orders, coupons, landing page, newsletter subscribers, stats, featured nomination.
- **Admin:** store list and details, suspend and reactivate, orders, payouts, alerts, users, stats, featured products.
- **Public:** newsletter signup and unsubscribe.

`backend/specs/001-commercehub-platform/tasks.md` has the plan for these, but its checkboxes lag behind: some cart, checkout and account email tasks are unchecked although their code exists. Trust `routes/api.php`.

## Known mismatches

| Topic | Frontend expects | Backend has |
|---|---|---|
| Error details | Fixed: `callLaravel()` exposes `details` (`catalogRefusal.ts` reads `details.store`), and `sendToBff()` passes it on to the browser | Checkout reads `details.variant_ids` (`INSUFFICIENT_STOCK`) and `details.order_number` (`ORDER_ALREADY_PAID`) |
| Uploads | Fixed for the store logo (see "File uploads through `/bff`"). Product photos aren't connected | Product images need `multipart/form-data` and allow 5 MB, more than the local PHP upload limit of 2 MB (plan 07) |
| Ids | Strings in `catalogTypes.ts` and `cartTypes.ts` | Integers |
| Images | `ImageResource.url`, one address | `urls` with `400`, `800`, `1600`; logos `128`, `512` |
| Variant title | The product page joins the `attributes` values in the order they arrive; the cart shows `variant_label` | `variant_label` sorts by option name, so a variant with two options can read differently on the two pages |
| Product card | Store `category` and `icon` (frontend-only fallbacks in `catalogFallback.ts`) | Not sent; backend now sends `store.theme`, `default_variant_id`, `has_options` and image `width`/`height` |
| Store card | `category`, `status`, `hero_image` (frontend-only fallbacks in `catalogFallback.ts`) | Not sent; backend now sends `theme` and `product_count` |
| Store categories | `GET /stores/{slug}/categories` | Not built; the store page calls `GET /stores/{slug}/products` once per category, and `/stores` category filter fetches every store's products |
| Search filters | `store` and `sort` params on `GET /api/search` | Only `q` and `page` are accepted; `/search` applies `?store=` and `?sort=` to the current API page only (exact for 20 or fewer matches) |
| API down on store/product pages | Error state | `getStore` and `getProduct` return `null` on failure, showing "not found" for ~5 minutes (`cacheCatalogueFailure()`); the home page and `/stores` show no stores for as long. Open owner decision |
| Category names | `categoryName.ts` uses `name_ar` for Arabic and `name` for English when the API sends `name_ar`; sample categories are translated by slug | `name` and `name_ar` |
| Adding an item that can't be bought | "Add to cart" (signed in) and the merge after sign-in use `POST cart/merge` | Known behavior: when the added item is sold out, no longer sold or from a closed store, the merge also deletes its saved line |
| Subtotal at checkout | Lines and subtotal count only the units in stock, as `GET cart` does | The checkout quote prices the whole saved quantity. With too little stock the page asks for no quote and shows no totals (plan 04, D5) |
| Closed stores | Fixed: every `404 STORE_UNAVAILABLE` (`details.store`) shows "Store unavailable" (D6); plain `404` shows not found | `FindPublicStore` answers `STORE_UNAVAILABLE` for every store that can't sell |
| Checkout coupon | A coupon field, hidden outside the `?mock=coupon` states | Not accepted; the discount is always 0 |
| Payment return | `/{locale}/checkout/{storeSlug}/return?order={number}` | Fixed: Laravel sends this address, built from `FRONTEND_URL` and `Accept-Language`, plus `canceled=1` when the shopper leaves Stripe |
| Cache refresh | Fixed (plan 05): `/api/revalidate` clears the whole catalogue cache, so one seller's edit makes the next visit to each public page load fresh | `RevalidateStorefront` posts tags to `NEXT_REVALIDATE_URL`, which has no default (see "Cache refresh") |
| Store look | Fixed (plan 05): the pages read `font`, or `face` on sample stores, and `storeColors()` fills in missing colors | A vendor saves `theme: { primary_color, font }`; only sample stores hold other colors and `face` |
| Language | The account page offers a saved language | `PATCH /api/me` has no language field |

`docs/APIs/api_v1.json` is an older export without the cart, checkout and email code endpoints. Use `/docs/api` on the running API.

## Suggested order

Done: the public catalogue, the cart with the merge after sign-in, checkout and the payment result, then opening a store and Store settings. Next:

1. Admin store review (plan 06). The review page also needs the store list endpoint.
2. Vendor products and balance.
3. The rest, as Laravel gets the endpoints.

## Deploy order for the cart

1. **Backend first,** with its migrations (`cart_merges`) and the scheduler running.
2. **Then the frontend.** It needs fields that only the new Laravel sends: `store.theme`, `product_slug`, `compare_at_price_cents` and `adjustments[].product_name`. Without them the cart shows as failed.

## Deploy checkout

1. **Backend first,** then run the migrations (`php artisan migrate --force`). Checkout adds none; the cart's `cart_merges` is needed if it isn't deployed yet.
2. **Backend settings:** `FRONTEND_URL`, `BFF_SHARED_SECRET`, `STRIPE_KEY` (a restricted key with write access to Checkout Sessions and Refunds only), `STRIPE_WEBHOOK_SECRET`, `STRIPE_PMC_ID`. Checkout fails without `FRONTEND_URL` or `STRIPE_PMC_ID`. `CHECKOUT_RETURN_URL` is no longer read: remove it.
3. **Stripe webhook:** an endpoint at the API's `/api/webhooks/stripe` with exactly these events: `checkout.session.completed`, `checkout.session.async_payment_succeeded`, `checkout.session.async_payment_failed`, `checkout.session.expired`, `refund.created`, `refund.updated`, `refund.failed`.
4. **Payment methods:** the configuration behind `STRIPE_PMC_ID` has only cards, Apple Pay, Google Pay and Link.
5. **Queue worker and scheduler must run.** The worker handles Stripe events and refunds; restart it on each deploy (`php artisan queue:restart`). The scheduler runs `orders:expire-stale` and `payments:reconcile`.
6. **Then the frontend,** with `API_INTERNAL_URL`, `APP_ORIGIN` and `BFF_SHARED_SECRET`. The host must let `POST /bff/checkout/{storeSlug}` run for more than 35 seconds (the route sets `maxDuration = 45`).

**Local testing:** run `stripe listen --forward-to localhost:8000/api/webhooks/stripe`, put the signing secret it prints in `STRIPE_WEBHOOK_SECRET`, then `make restart`.

### Known limits

- `payments:reconcile` gives up after 3 days. An order that is then still "Refund in progress" without a refund id needs a person.
- A partial or unrelated refund made by hand in Stripe is only logged as an error.
- Refund emails come with plan 15.
- Until plan 14, admin alerts are database rows and an error line in the log.
- An order that is ended while its Stripe page is being created can still be paid, and is then refunded. Plan 06 should close this.
- A reused unpaid order keeps its saved Stripe page, so the return address stays in the language the order was started in, even after the shopper switches. No language is sent to Stripe, so Stripe picks its page's language itself.
- Seen in test mode: Stripe's Link can offer bank payments and Klarna on the payment page, although the configuration has only cards, Apple Pay, Google Pay and Link.

## Deploy the store pages

1. **Backend first.** Plan 05 adds no migrations.
2. **Backend settings:** `REVALIDATE_SECRET` and `NEXT_REVALIDATE_URL` (`https://<site>/api/revalidate`).
3. **Restart the queue worker** (`php artisan queue:restart`), so it runs the new code and reads the new settings. It sends the cache refresh and deletes a deleted store's images.
4. **Then the frontend,** with the same `REVALIDATE_SECRET`. Create store and Store settings need the fields that only the new Laravel sends (`status_reason`, `has_history`, `product_count`, `resubmit_available_at`); signing in works without them.
5. The host must let `POST /bff/vendor/store/logo` run for 30 seconds.

**Local:** put the same `REVALIDATE_SECRET` in `backend/.env` and `frontend/.env`, then `make restart`.
