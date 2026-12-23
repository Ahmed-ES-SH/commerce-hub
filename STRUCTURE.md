# CommerceHub: project structure

Where code lives. For how the two projects talk to each other, see `INTEGRATION.md`.

```
CommerceHub/
  backend/          Laravel API
  frontend/         Next.js app (its own git repository)
  docs/             PRD, project spec v3, schema v6 (SQL), APIs/api_v1.json, design drafts
  compose.yaml      api, queue, scheduler, postgres, redis, mailpit
  Makefile          shortcuts for docker compose
  PRODUCT.md        product summary
```

## Backend: `backend/`

```
app/
  Domain/<Area>/    business logic. Actions/ change data, Queries/ read it.
                    Also Models/, Enums/, Data/, Policies/, Jobs/, Exceptions/, Support/ where needed
  Http/
    Controllers/Api/{Public,Customer,Vendor,Admin,Webhooks}/
    Requests/       validation, grouped by area
    Resources/      JSON shapes
    Middleware/     TrustBffClient, EnsureVendor, EnsureStoreWritable, EnsureSameStore, EnsurePlatformAdmin
  Support/          ErrorCode, ApiException, ApiErrorResponse, Money, FrontendUrl, ImageProcessor,
                    Jobs/ (storefront refresh, file deletion)
  Mail/             email code, password reset
config/commerce.php tax, shipping, fee, cart limits, image sizes, rate limits
routes/api.php      every API route
database/           migrations, factories, seeders
tests/              Feature/<Area>, Unit/<Area>, Database/
specs/001-commercehub-platform/   spec, plan, data-model, tasks, contracts/
```

Domain areas: Alerts, Cart, Catalog, Checkout, Coupons, Demo, Identity, Inventory, Ledger, Newsletter, Orders, Payments, StorePages, Stores.

A request goes: route → middleware → Form Request → controller → Action or Query → Resource. Alerts, Coupons, Demo, Newsletter and StorePages have no endpoints yet.

### Route groups

| Group | Prefix | Middleware (`routes/api.php`) |
|---|---|---|
| Public | `/api` | `bff` |
| Customer | `/api` | `bff`, `auth:sanctum`, `throttle:authenticated` |
| Vendor | `/api/vendor` | customer group + `vendor`, `store.writable` |
| Admin | `/api/admin` | customer group + `admin` |
| Webhooks | `/api/webhooks/stripe` | none; the Stripe signature is checked |

Vendor routes never take a store id. `EnsureVendor` binds the signed-in user's store.

## Frontend: `frontend/`

```
proxy.ts            adds /en or /ar to addresses without a language
app/
  [locale]/         routes only: (website) (auth) (userDashboard) (vendorDashboard) (adminDashboard)
  api/revalidate/   called by Laravel's queue, not by the browser: clears the cached public pages
  bff/              route handlers the browser calls: me, auth/*, admin/categories, cart, checkout, orders, search, variants/availability,
                    stores, store-slugs, vendor/store
  components/       <area>/<page>/, plus global/ and ui/ (shadcn/ui)
  hooks/  helpers/  lib/     each split into global/, website/, dashboard/
  translations/     en/ and ar/, one JSON file per namespace
  globals.css       design tokens (explained in DESIGN.md)
specs/001-remaining-screens/contracts/   routes, ui-data, api-gaps
screens/            page status, build notes, decisions, HTML designs
```

Import with the `@/` alias, for example `@/app/lib/global/routes`. Links come from `app/lib/global/routes.ts`; `SITE-PATHS.md` lists all pages.

### Files that integration work touches

| File under `frontend/app/` | Role |
|---|---|
| `lib/global/laravelApi.ts` | `callLaravel()`, the only way to call the API (exposes error `details`) |
| `lib/global/serverEnv.ts` | Reads the server-only settings |
| `lib/global/sessionCookie.ts` | The `ch_session` cookie |
| `lib/global/me.ts` | `meSchema`, the signed-in person |
| `lib/global/sessionStore.ts` | Who is signed in, for browser components |
| `lib/global/shopperCart/` | The shopper's cart in the browser: guest lines in `localStorage`, the saved cart through `/bff/cart`, the merge after sign-in |
| `lib/global/cartTypes.ts` | The cart as `/bff/cart` sends it |
| `hooks/global/useShopperCart.tsx`, `useShopperCartBags.tsx` | The cart for components; the second is for those that show items or prices |
| `hooks/global/useAddToCart.tsx` | Adds an item and says in a toast what happened |
| `lib/global/catalogTypes.ts`, `orderTypes.ts` | Types the pages expect |
| `lib/global/cacheTags.ts` | `CATEGORIES_TAG` and `CATALOGUE_TAG` for cached reads |
| `bff/search/route.ts`, `bff/variants/availability/route.ts` | Public `/bff` proxies for home live search and live stock |
| `bff/cart/` | `route.ts` (read), `preview/` (guest), `merge/` and `items/[variantId]/` |
| `lib/website/cartSchemas.ts`, `helpers/website/cartMappers.ts`, `answerWithCart.ts` | Check Laravel's cart, map it onto `cartTypes.ts`, answer the `/bff/cart` handlers |
| `bff/checkout/[storeSlug]/`, `bff/orders/[number]/` | Quote (`quote/`) and pay; order `status/` and `abandon/` |
| `lib/website/checkoutSchemas.ts`, `checkoutTypes.ts`, `helpers/website/checkoutMappers.ts`, `checkoutApiPath.ts`, `answerWithOrderState.ts` | Check Laravel's checkout answers and map them, answer the checkout and order handlers |
| `lib/website/checkoutRequests.ts`, `checkoutAnswerSchema.ts`, `checkoutUrl.ts`, `orderNumber.ts` | Browser requests to those handlers and the check of their answers, the allowed payment address, the order number pattern |
| `hooks/website/useCheckoutPage.tsx`, `useCheckoutQuote.tsx`, `useCheckoutPayment.tsx`, `helpers/website/checkoutBag.ts`, `checkoutFailures.ts`, `checkoutProblem.ts`, `getCheckoutData.ts`, `sampleTotals.ts` | The checkout page: its bag, quote, payment and messages, and the totals of its `?mock=` states |
| `helpers/website/getPaymentResult.ts`, `paymentResultMapper.ts`, `paymentOutcome.ts`, `lib/website/paymentOrderSchema.ts`, `paymentResultTypes.ts` | The server's one read of the order, and the states the payment result page shows |
| `hooks/website/usePaymentResult.tsx`, `usePaymentPolling.tsx`, `useOrderCheck.tsx`, `useUnpaidOrderActions.tsx`, `useTimeIsOver.tsx`, `useBagsAfterPurchase.tsx` | The payment result page in the browser: status checks, continue or cancel, the cart after a purchase |
| `hooks/global/usePageRestored.tsx` | Runs a callback when the browser restores the page (Back button) |
| `helpers/website/sampleBags.ts` | Sample bags of checkout's `?mock=` states |
| `lib/website/catalogSchemas.ts` | `zod/mini` schemas for catalogue API responses |
| `lib/website/searchConstants.ts` | `SEARCH_MIN_LENGTH`, shared by `/search`, home search and `/bff/search` |
| `helpers/website/catalogCache.ts` | `cacheCatalogue()` (hours) and `cacheCatalogueFailure()` (~5 minutes) |
| `helpers/website/catalogMappers.ts` | Maps API shapes onto `catalogTypes.ts` |
| `helpers/website/catalogFallback.ts` | Frontend-only stand-ins for missing fields and `sectionCategoryId` |
| `helpers/website/catalogRefusal.ts` | Turns `404 STORE_UNAVAILABLE` (`details.store`) into store unavailable; plain `404` into not found |
| `helpers/website/fetchSearch.ts` | Browser helper for home live search (`/bff/search`) |
| `helpers/global/currentUser.ts` | `requireSignedIn`, `requireStoreOwner`, `requirePlatformAdmin` |
| `helpers/global/bffResponse.ts` | Shared code of `/bff` handlers: origin check, body, errors |
| `helpers/global/sendToBff.ts` | Browser → `/bff` requests |
| `helpers/global/apiPathSegment.ts` | A visitor's value as one segment of a Laravel path |
| `api/revalidate/route.ts` | Laravel's cache refresh: checks `REVALIDATE_SECRET` and the tags, clears `CATALOGUE_TAG` |
| `bff/stores/`, `bff/store-slugs/[slug]/`, `bff/vendor/store/` | Open a store, check a web address; change and delete the store, its `logo/`, `resubmit/` |
| `helpers/dashboard/answerWithStore.ts`, `readLogoUpload.ts` | Server side of those handlers: send the change, clear the catalogue cache, read the logo within its limit |
| `helpers/dashboard/getSellerStore.ts` | The seller's store and its history, read on the server |
| `lib/dashboard/vendorStoreSchemas.ts`, `storeLogo.ts` | `zod/mini` schemas of the store answers; the logo's limits |
| `helpers/dashboard/storeRequests.ts`, `sendNewStore.ts`, `resendStore.ts`, `updateVendorStore.ts`, `deleteVendorStore.ts`, `reloadStalePage.ts` | Browser requests for the store, the steps of open, resend, save and delete, and the reload of an out-of-date page |
| `helpers/dashboard/savedStore.ts`, `sendProblem.ts`, `storeSlug.ts` | What the server holds of the store and what a form changes, why a send failed, the address rules |
| `hooks/dashboard/useCreateStoreForm.tsx`, `useCreateStoreAddressCheck.tsx`, `useCreateStoreSend.tsx` | Create store in the browser |
| `hooks/dashboard/useVendorSettingsForm.tsx`, `useSavedSettings.tsx`, `useVendorStoreDelete.tsx` | Store settings in the browser |
| `hooks/dashboard/useStoreImage.tsx`, `useStoreLink.tsx`, `hooks/global/useIsAhead.tsx` | The logo picker, the whole shopfront address, whether a moment is still to come |
| `components/global/StoreBandLogo.tsx` | A store's logo on its name band (storefront, and the dashboard's previews of it) |
| `components/vendorDashboard/shared/VendorStoreWatch.tsx` | Draws the dashboard frame again when the session hears the store changed |
| `components/vendorDashboard/shared/VendorSampleNote.tsx`, `helpers/dashboard/getSampleStore.ts` | The "Sample data" line and the sample store of dashboard pages that aren't connected |
| `helpers/website/get*.ts`, `helpers/dashboard/get*.ts` | One read per page. Public catalogue, categories and the seller's store call the API; most others return sample data |
| `lib/global/mockData/`, `lib/dashboard/mockData/` | Sample data |
