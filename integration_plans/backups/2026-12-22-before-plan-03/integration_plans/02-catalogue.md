# Plan 02: connect the public catalogue to the API

**Status: Done. Phases 0–8 complete; frontend in PR #28 (stacked on #27), backend 907/907 tests passing.**
Written 2026-12-21 from a read-only analysis of the code. Nothing in it has been run.

Scope: home, `/stores`, store page, product page, search and live stock. Built from an OpenCode read-only analysis; I spot-checked the main claims against the code. After you approve, it becomes `integration_plans/02-catalogue.md` in the same format as plan 01. Each phase goes to OpenCode (`deepseek-v4.1-flash-free`), and I review it before the next one starts.

**Out of scope, stays on sample data:** the cart, checkout, the landing page builder, the vendor product form and admin featured products. The cart is plan 03.

## Decisions for you
- D1. A new `CatalogueSeeder` creates the sample stores, products and variants (`copper-kettle`, `northwind-knits`…) with the same slugs, so links and icons keep working. Today only `demo-store` exists.
- D2. The backend adds the missing card fields: store `theme` and `product_count`, product `default_variant_id`, `has_options` and image `width`/`height`, and `name_ar` on the product page's category. `icon` and the store's `category` stay frontend-only for now.
- D3. Variant `attributes` stays an object in the API. The frontend turns it into `{name,value}[]` and builds `title` from it.
- D4. The home page's `windows` and `street_open` come from `/api/home`: the backend sends each store's first products.
- D5. Real variant ids would break the sample cart. Until plan 03, "Add to cart" on real products shows that the cart isn't connected yet. The alternative is to wait and do plan 02 and plan 03 together.
- D6. Every non-sellable store (pending, rejected, suspended) shows the "store unavailable" page, which is what the API already does.
- D7. `next.config.ts` allows the image host. This is a config change.

## Phase 0: preparation
- Back up the backend paths (tar), create the branch `feat/catalogue-api`, run `StorefrontReadTest`, `SearchTest` and `AvailabilityTest` as a baseline, and stop if they fail.

## Phase 1: backend resources and contracts
- Update `contracts/public.md` first, then `StoreCardResource`, `ProductCardResource`, `ProductPageResource` and `HomeController` (D2, D4).
- Add tests for each new field. Pint, then the `tests/Feature/Catalog` tests.

## Phase 2: backend seeder
- `CatalogueSeeder` (D1) using `firstOrCreate` by slug, with variants and stock, plus `CatalogueSeederTest`. It must never use `migrate:fresh`.

## Phase 3: frontend shared code
- `lib/website/catalogMappers.ts`: ids as strings, `urls` to `url`, attributes to array and title, kept under 300 lines.
- `CATALOGUE_TAG` in `cacheTags.ts`.
- New `/bff/search` and `/bff/variants/availability` handlers, because browser code never calls Laravel. These are L1 and I review them line by line.

## Phase 4: home and `/stores`
- `getHomeData` and `getStores` become `"use cache"` with `cacheTag`. When the API is down they return an empty result and don't throw.
- Page sizes follow the API (24, and 20 for search), read from `meta`.

## Phase 5: store page and product page
- `getStore`, `getStoreProducts` and `getProduct` become cached per slug. `STORE_UNAVAILABLE` maps to the unavailable page (D6).
- The store page's category grid moves to the real product categories.
- `useProductPurchase` reads stock through `/bff/variants/availability`.

## Phase 6: search
- `searchCatalog` uses the API on the server, and the home page's live search uses `/bff/search`.

## Phase 7: docs
- `INTEGRATION.md` (status and mismatches), `api-gaps.md`, `STRUCTURE.md` and `CLAUDE.md`.

## Phase 8: checks
- `clean-code-guard` and `test-guard` on every phase.
- You run lint, `check:lines`, `check:translations` and `tsc`.
- Browser checklist in `/en` and `/ar`, including with the API stopped.
