# Plan 03: connect the cart to the API

**Status: merged into `main` in both repositories on 2026-12-22 (backend PR #10, frontend PR #30); browser checks not recorded as finished.** Written 2026-12-22 from the docs and a read-only check of the code (`feat/catalogue-api` in both repositories), then reviewed by a second agent.

**Goal:** guests and signed-in shoppers have a real cart, the two merge after sign-in, the header count is right, and "Add to cart" works again (PRD US-CART-01 to 03).

**Out of scope:** real checkout, payment and its result (plan 04), orders and "Buy again" (plan 08), coupons (plan 11).

## What the check found
- The cart endpoints exist and have tests, but **Laravel isn't fully ready**. The answer has no store `theme`, `product_slug` or `compare_at_price_cents`, and `adjustments` have no product name, so "Bud vase: removed" can't be written.
- `subtotal_cents` counts sold-out units. The design says they aren't included.
- `GET /api/cart` changes nothing: a saved quantity can be above the stock, and a product no longer sold is reported again on every visit.
- Signing out calls `cart.clear()`. That must empty this browser only, never the saved cart.
- Checkout, the payment result, the home page bags, "Still in your cart" and "Buy again" share the same sample cart code.
- After a sample payment, `useRemoveBoughtItems` takes the lines out of the cart. With a real cart, it would delete real items.

## Decisions for you
- **D1. Guest storage:** a new key, `commercehub.cart.v2`, holds only `{ variant_id, quantity }` lines, at most 50. The old key is deleted, because its sample ids could match other real products later.
- **D2. Merge in the browser, after sign-in.** One rule: signed in and guest lines exist → merge. It covers sign-in, registration, other tabs and retries.
- **D3. No double merge:** if Laravel's answer is lost, a retry would add the quantities twice. The browser sends a `merge_id`, and Laravel skips one it has already done. Without this, the worst case is a doubled quantity, up to 10.
- **D4. Adding while signed in** uses `POST /cart/merge` with one line, because it adds to the saved quantity safely. The quantity buttons use `PUT`.
- **D5. Less stock than the saved quantity:** the cart page saves the lower quantity and says so, as in the design. The catch: another shopper's unpaid order (about 30 minutes) can lower it, and it doesn't go back up. The alternative is to show a warning and let the shopper change it.
- **D6. Laravel additions:** the missing fields, and a cart subtotal without sold-out units. The checkout quote's totals don't change.
- **D7. Checkout until plan 04** shows the real bag, but paying is off everywhere ("Payment isn't connected yet") and the coupon field is hidden.
- **D8. `?mock=` samples** are removed from the cart page. Checkout and the payment result keep them, always with the sample bag and never with the shopper's cart.
- **D9. "Buy again"** says it isn't connected until plan 08, because sample orders hold sample ids.

## Phase 0: preparation
- Open the two plan 02 pull requests (`feat/catalogue-api` → `main`); you merge them. Neither has conflicts today, but the frontend's `main` has newer home page work, so check types and lint after the merge.
- Create `feat/cart-api` from `main` in both repositories. Back up the shared docs, because they aren't in git yet.
- Baseline: the backend Cart and Checkout tests. Stop if any fail.

## Phase 1: Laravel
- Contracts first (`public.md`, and `customer.md` because the checkout quote uses the same line format). Then the resources, the subtotal and `merge_id`.
- Name a product in `adjustments` only while it is active, otherwise send `null` and the page says "An item". The guest preview is public, so it must not reveal unpublished products.
- `merge_id` is optional and checked after the shopper's row is locked.
- Tests: each new field, the hidden name, the subtotal, and the same `merge_id` sent twice. Then Pint.

## Phase 2: `/bff` handlers
- `PUT` in `callLaravel()` and `sendToBff()`, and lists in `sendToBff()` bodies.
- `GET /bff/cart`, `POST /bff/cart/preview`, `POST /bff/cart/merge`, `PUT` and `DELETE /bff/cart/items/[variantId]`, with the same checks as `bff/me`. Never cached.
- `cartSchemas.ts` and `cartMappers.ts`, reusing the catalogue's theme and image mapping.

## Phase 3: separate the sample pages
- Apply D7 to D9 before the real cart exists. Checkout and the payment result get their own sample bag.
- Delete `useRemoveBoughtItems`, `startedOrders` and `replaceCart`. Laravel already clears bought items after payment.

## Phase 4: the cart store
- Build it beside the old one, so the app still compiles. It feeds the header, home, cart, checkout and account pages.
- **Merge:** inside a browser lock, read storage again, send, then subtract only the lines that were sent. An item added meanwhile stays.
- **Merge messages** stay in storage with the user's id until "Got it" or sign-out, so a reload or another tab doesn't lose them.
- **Changes** go out one at a time, and quick clicks are combined. An add that gets no answer reloads the cart and is never repeated automatically.
- **Until we know who is signed in,** "Add" goes to guest storage and the merge picks it up.
- **Signing out** empties guest storage and memory, so nothing passes to the next person. A different person signing in reloads the cart.
- The guest count comes from storage. The preview runs only where bags are shown, because it is limited to 60 a minute.

## Phase 5: pages
- **5a. Buttons, header and cart page:** remove the "cart isn't connected" stubs. The message after "Add" follows the answer: added, limited to N, or sold out.
- The cart page gets a "didn't load, try again" state, the merge notice (also when the cart ends up empty), and texts for the 10-item limit, a closed store, an item no longer sold and a full guest cart.
- For D5, send the saved quantity and let Laravel lower it, once per line per visit. Delete a line that is no longer sold after telling the shopper.
- **5b. Other pages:** home bags, "Still in your cart", and checkout with the merge notice. Checkout waits for the merge, so it never flashes "empty bag". Then delete the old cart code.

## Phase 6: docs
- `INTEGRATION.md`, `INTEGRATION-PHASES.md` (it says Laravel is ready), `STRUCTURE.md`, `CLAUDE.md`, `api-gaps.md` and this status.

## Phase 7: checks
- Full backend suite, and both guards on the whole diff.
- Browser, in `/en` and `/ar`:
  - guest: add, change, remove, reload
  - sign in and register with a guest cart, from the cart and from "Check out"
  - two tabs, adding during a merge, sign out, then another account
  - sold out, low stock, closed store, item no longer sold, API stopped
- One pull request per repository. You merge both before plan 04.

## How it runs
- Claude subagents implement (Opus 5.6 medium for complex work, Sonnet 5.6 high for small tasks, two at most), as you decided when the plan started. I review every phase before the next one; Phases 2 and 4 line by line.
- Every phase ends with `clean-code-guard` and `test-guard`. After each frontend phase, you run `tsc`, lint, `check:lines` and `check:translations`. The frontend has no automated tests, so the browser list matters.
