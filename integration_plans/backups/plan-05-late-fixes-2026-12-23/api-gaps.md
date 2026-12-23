# Contract: What the API Doesn't Send Yet

Collected from the "Good to know" parts of the build notes and the backend's contracts. None of it blocks
this feature, because the screens use sample data. Each must be settled before its page is connected.

| Screen | Missing | Notes |
|---|---|---|
| W2 | Nothing now. `product_grid` and the field names are already in the backend plan | 16 |
| V11 | When the draft was saved, whether it differs from the published page, and the names of chosen products and categories that shoppers can't see | 19 |
| W3 | The closed store's color and typeface | 15 |
| C2 | The reason a coupon is refused. `COUPON_INVALID` covers five cases | 20 |
| C3 | No gap in the API: "View this order" is hidden until order details (C5) is connected | Plan 08 |
| C4 | Product names, number of items, photos, the store's look | 18 |
| C6 | Counts and photos for "Your orders", the saved language | 17 |
| A1 | The reset link setting is 60 minutes, the page says 30. A link can't be checked before sending | 17 |
| V2, V10 | A store photo. Laravel has no column, endpoint or public field, so both pages hide it | Plan 05, D1 |
| V10 | `product_count` of the seller's store counts products of every status, so the directory preview can show more than shoppers see | Plan 05 |
| V10 | A demo flag on the store. The page uses `me.is_demo`, so it offers "Delete store" for a demo store owned by another account, and Laravel refuses it | Plan 05 |
| V3 | `GET /vendor/stats` has one `from` and `to` for everything. The revenue and best sellers need 30 days, the orders by status need all orders | 04 |
| V5 | Uploading photos before the form is saved. `POST /vendor/products/{id}/images` needs a product that exists, and adds the photo at once: cancelling the form would leave it there, and replacing one of 8 photos is refused as a 9th | 06 |
| D2 | Up to three product photos for each waiting store | 11 |
| D3 | The total paid out | 11 |
| D8 | All balances in one request, and the three totals | 13 |
| D9 | The joined date and the three counts | 13 |
| D10 | Finding any product by name with its featured state | 14 |
| V13, V14 | One coupon by id, the result of deleting, counts, the last order, the example cart's two receipts | 20 |
| V15 | The two newest sign-ups on every page of the list, for "Latest sign-up" and the file preview | 21 |
| V15, W6, D11 | See "still missing" and "Needed from the API" in the notes | 21, 22 |
| Home, /stores, W1, W2 | Store `category`, store hero image, store status and product `icon` (frontend-only fallbacks in `catalogFallback.ts`; the cart, checkout and payment result show the stand-in icon too) | Plan 02 |
| W2, /stores | `GET /stores/{slug}/categories`: the store page asks for each category's products (one API call per category), and `/stores` category filter fetches every store's products | Plan 02 |
| /search | `store` and `sort` params on `GET /api/search`: `/search` applies `?store=` and `?sort=` to the current API page only (exact for 20 or fewer matches) | Plan 02 |
| W1, W2 | When the API is down, store and product pages show "not found" for about 5 minutes (open owner decision) | Plan 02 |

Closed by plan 05: the web address check (`GET /api/store-slugs/{slug}`), deleting a store, color and typeface on
Create store, why a store was suspended (`status_reason`), the refresh of public pages (`/api/revalidate`), and
darkening a chosen color on the site (`mapTheme()` derives the colors with `storeColors()`).

Hand this list, and emails E1 to E4 with build notes 23 and 24, to the backend plan (T076).
