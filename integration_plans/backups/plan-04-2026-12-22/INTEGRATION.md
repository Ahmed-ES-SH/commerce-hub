# Connecting the frontend to the backend

Checked against the code on 2026-12-21, the cart parts on 2026-12-22. Paths starting with `app/` are in `frontend/`.

## Request flow

```
Browser ── /bff/... ──► Next.js route handler ─┐
                                               ├─ callLaravel() ──► Laravel /api/...
Server Component ── helper (get*.ts) ──────────┘
```

`callLaravel()` sends `X-BFF-Secret`, `Accept-Language`, `Authorization: Bearer <token>` when a token is given, and `X-Client-IP` on Vercel only. The token stays on the server: it is in the `httpOnly` cookie `ch_session` and never in an answer to the browser.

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

| Backend (`backend/.env`) | Frontend (`frontend/.env.local`) |
|---|---|
| `BFF_SHARED_SECRET` | `BFF_SHARED_SECRET`, same value. The frontend needs one even locally |
| `FRONTEND_URL` | `APP_ORIGIN`, same address |
| `APP_URL` | `API_INTERNAL_URL`, without `/api` |

Other backend settings integration needs: `STRIPE_KEY` and `STRIPE_WEBHOOK_SECRET` for checkout, `CHECKOUT_RETURN_URL`, `NEXT_REVALIDATE_URL`, `REVALIDATE_SECRET`.

**Found on 2026-12-20:** `BFF_SHARED_SECRET` is empty and `FRONTEND_URL` is missing in `backend/.env`, and no frontend env file sets the three variables above. Sign-in can't work on this machine until they are set. The Stripe settings are empty too. Remove this note when fixed.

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
| `GET`, `PATCH /bff/me` | `GET`, `PATCH /api/me` |
| Server Component | `GET /api/categories` |
| Server Component (admin page) | `GET /api/admin/categories` |
| `POST /bff/admin/categories`, `PATCH`, `DELETE /bff/admin/categories/{categoryId}` | `POST /api/admin/categories`, `PATCH`, `DELETE /api/admin/categories/{category}` |
| Server Component | `GET /api/home`, `GET /api/stores`, `GET /api/stores/{slug}`, `GET /api/stores/{slug}/products`, `GET /api/stores/{slug}/products/{productSlug}`, `GET /api/search` |
| `GET /bff/search` | `GET /api/search` |
| `GET /bff/variants/availability` | `GET /api/variants/availability` |
| `GET /bff/cart` | `GET /api/cart` |
| `POST /bff/cart/preview`, `merge` | `POST /api/cart/preview` (guest), `POST /api/cart/merge` |
| `PUT`, `DELETE /bff/cart/items/{variantId}` | `PUT`, `DELETE /api/cart/items/{variantId}` |

Catalogue reads are cached with `"use cache"` and `cacheTag(CATALOGUE_TAG)` via `app/helpers/website/catalogCache.ts` (hours on success, about 5 minutes on failure). Cart requests are never cached: the `/bff/cart` handlers answer with `Cache-Control: no-store`. The landing page builder and the store page's landing sections (bridged to real categories by slug in `catalogFallback.sectionCategoryId`), the vendor product form and admin featured products stay on sample data.

### The cart

The cart is on the `feat/cart-api` branch of both repositories, not merged or deployed yet.

- **Guest:** the lines are in `localStorage` under `commercehub.cart.v2` (`{ variant_id, quantity }`, 50 at most). `preview` prices them while bags are on screen.
- **Signed in:** Laravel holds the cart. "Add to cart" sends one line to `merge`; quantity changes and removals use `PUT` and `DELETE`.
- **After sign-in:** the browser merges the guest lines with a `merge_id`, so a retry isn't added twice (table `cart_merges`, pruned after 30 days by the scheduler). An unfinished merge is in `commercehub.cart-merge.v1`, the merge notice in `commercehub.cart-merge-notice.v1`.
- **Sign-out:** empties this browser only. The saved cart stays.

| Page or part | Cart data |
|---|---|
| "Add to cart", header count, cart page, home bags, "Still in your cart" | The real cart |
| Checkout | Real items and subtotal. Shipping, tax and total are an estimate made in the browser. Address and payment are plan 04, and paying is off. The coupon field is hidden until plan 11 |
| Payment result, and the `?mock=` states of checkout | Sample bags only |
| Orders and "Buy again" | Sample orders. "Buy again" says it isn't connected (plan 08) |

### Built in Laravel, not connected

| Area | Endpoints (under `/api`) |
|---|---|
| Checkout | `GET checkout/{storeSlug}/quote`, `POST checkout/{storeSlug}`, `GET orders/{number}/status` |
| Open a store | `POST stores` |
| Vendor store | `GET`, `PATCH vendor/store`, `POST`, `DELETE vendor/store/logo`, `POST vendor/store/resubmit`, `GET vendor/store/history` |
| Vendor money | `GET vendor/balance`, `vendor/ledger`, `vendor/payouts` |
| Vendor products | `GET`, `POST vendor/products`, `GET`, `PATCH`, `DELETE vendor/products/{product}`, plus its `images` and `variants`; `POST vendor/variants/{variantId}/stock-adjustments`, `GET vendor/inventory/movements` |
| Admin | `POST admin/stores/{store}/approve`, `reject` |

### Planned in the contracts, not built in Laravel

- **Customer:** order list, order details, abandon, cancel.
- **Vendor:** orders, coupons, landing page, newsletter subscribers, stats, featured nomination, store deletion, store theme.
- **Admin:** store list and details, suspend and reactivate, orders, payouts, alerts, users, stats, featured products.
- **Public:** newsletter signup and unsubscribe.

`backend/specs/001-commercehub-platform/tasks.md` has the plan for these, but its checkboxes lag behind: cart, checkout and account email tasks are unchecked although their code exists. Trust `routes/api.php`.

## Known mismatches

| Topic | Frontend expects | Backend has |
|---|---|---|
| Error details | Fixed for `STORE_UNAVAILABLE`: `callLaravel()` exposes `details`, and `catalogRefusal.ts` reads `details.store` | `INSUFFICIENT_STOCK` also uses `details.variant_ids`. `sendToBff()` drops `details`: the cart needs only the code, checkout (plan 04) will need the ids |
| Uploads | `callLaravel()` sends JSON only | Logo and product images need `multipart/form-data` |
| Ids | Strings in `catalogTypes.ts` and `cartTypes.ts` | Integers |
| Images | `ImageResource.url`, one address | `urls` with `400`, `800`, `1600`; logos `128`, `512` |
| Variant title | The product page joins the `attributes` values in the order they arrive; the cart shows `variant_label` | `variant_label` sorts by option name, so a variant with two options can read differently on the two pages |
| Product card | Store `category` and `icon` (frontend-only fallbacks in `catalogFallback.ts`) | Not sent; backend now sends `store.theme`, `default_variant_id`, `has_options` and image `width`/`height` |
| Store card | `category`, `status`, `hero_image` (frontend-only fallbacks in `catalogFallback.ts`) | Not sent; backend now sends `theme` and `product_count` |
| Store categories | `GET /stores/{slug}/categories` | Not built; the store page calls `GET /stores/{slug}/products` once per category, and `/stores` category filter fetches every store's products |
| Search filters | `store` and `sort` params on `GET /api/search` | Only `q` and `page` are accepted; `/search` applies `?store=` and `?sort=` to the current API page only (exact for 20 or fewer matches) |
| API down on store/product pages | Error state | `getStore` and `getProduct` return `null` on failure, showing "not found" for ~5 minutes (`cacheCatalogueFailure()`). Open owner decision |
| Category names | `categoryName.ts` uses `name_ar` for Arabic and `name` for English when the API sends `name_ar`; sample categories are translated by slug | `name` and `name_ar` |
| Adding an item that can't be bought | "Add to cart" (signed in) and the merge after sign-in use `POST cart/merge` | Known behavior: when the added item is sold out, no longer sold or from a closed store, the merge also deletes its saved line |
| Subtotal at checkout | Lines and subtotal count only the units in stock, as `GET cart` does | The checkout quote prices the whole saved quantity, so its subtotal can be higher (plan 04) |
| Closed stores | Fixed: every `404 STORE_UNAVAILABLE` (`details.store`) shows "Store unavailable" (D6); plain `404` shows not found | `FindPublicStore` answers `STORE_UNAVAILABLE` for every store that can't sell |
| Checkout coupon | A coupon field, hidden outside the `?mock=coupon` states | Not accepted; the discount is always 0 |
| Payment return | `/{locale}/checkout/{storeSlug}/return?order={number}` | `CHECKOUT_RETURN_URL` defaults to `/orders/{number}/return`, a page that doesn't exist. Only `{number}` is replaced |
| Cache refresh | No `/api/revalidate` route; `CATALOGUE_TAG` pages stay cached for hours and vendor edits can take hours to show (open owner decision) | `RevalidateStorefront` posts to `NEXT_REVALIDATE_URL`, by default `/api/revalidate`, with `{ "tags": [...] }` |
| Language | The account page offers a saved language | `PATCH /api/me` has no language field |

`docs/APIs/api_v1.json` is an older export without the cart, checkout and email code endpoints. Use `/docs/api` on the running API.

## Suggested order

Done: the public catalogue, then the cart with the merge after sign-in (on `feat/cart-api`). Next:

1. Checkout and the payment result, after the return address is fixed.
2. Open a store, vendor store, products and balance.
3. Admin store review. The review page also needs the store list endpoint.
4. The rest, as Laravel gets the endpoints.

## Deploy order for the cart

1. **Backend first,** with its migrations (`cart_merges`) and the scheduler running.
2. **Then the frontend.** It needs fields that only the new Laravel sends: `store.theme`, `product_slug`, `compare_at_price_cents` and `adjustments[].product_name`. Without them the cart shows as failed.
