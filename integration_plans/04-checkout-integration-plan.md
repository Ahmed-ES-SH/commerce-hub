# Plan 04: connect checkout and the payment result

**Status: built on feat/checkout-api in both repositories. Phases 1 to 7 are done, tested against Stripe's test mode on 2026-12-23; waiting for the pull requests and your merge (backend first).** Written 2026-12-22 from the docs and a read-only check of the code (backend `feat/cart-api`, frontend `main`), then reviewed by two agents (Opus 5.6, high effort): the first checked the money paths, the second performance, security and clean code.

**Goal:** a signed-in shopper sees the real total, enters an address, pays on Stripe's test page and comes back to a page that shows what really happened. Unpaid orders end cleanly, and a payment that arrives too late is refunded (PRD US-CHK-01 to 05).

**Out of scope:** order list, order details page and cancelling a paid order (plan 08), coupons (11), the admin alerts page (14), order emails and saved addresses (15), ending orders when a store is suspended (06).

## What the check found
- **The cart's backend was never pushed.** Frontend `main` has the cart (PR #30), but backend `feat/cart-api` exists only on this computer. The merged cart can't work without it. It merges into `main` without conflicts.
- **Ready in Laravel:** quote, start checkout, order status, webhook intake, confirming a paid order. All have tests.
- **Missing in Laravel:** handlers for expired and failed payments, the abandon route, the job that releases old orders, and every refund. `createRefund()` exists, but only a test calls it.
- **A price change can charge the old total.** A pending order is reused when items and quantities match; the price isn't compared (SC-008).
- **Today's code can't save the refund states.** The database refuses `expired` + `paid`, even for a moment, and `TransitionOrder` can't go from `unpaid` to `refund_pending`.
- **The 30-minute payment page is exactly Stripe's minimum,** and the time is calculated before the request. Stripe may see slightly less and refuse.
- **No way back from Stripe:** no `cancel_url` is sent, and the return address is a page that doesn't exist.
- **Quote and "pay" share one limit** of 10 requests a minute.
- **The result page needs items, totals, address and hold time.** No endpoint sends them.
- **A failed payment event never runs again,** even if Stripe resends it.
- **The result page reloads everything on every check.** If the connection drops during one, Next.js loads the whole page again, and someone who just paid can see a browser error.
- **Everyone shares the demo customer's login,** and order numbers count up. An order page would show one visitor's address to the next.
- **Settings:** the Stripe keys and `BFF_SHARED_SECRET` are empty and `FRONTEND_URL` is missing in `backend/.env`. The Stripe CLI isn't installed.

## Decisions for you
- **D1. Order details now:** build `GET /api/orders/{number}` in this plan, because the result page needs it. Plan 08 reuses it.
- **D2. Return address:** Laravel builds `/{locale}/checkout/{store}/return?order={number}` from `FRONTEND_URL` and the page's language. `CHECKOUT_RETURN_URL` is deleted. Leaving Stripe adds `canceled=1`, which the page already understands.
- **D3. Payment page time:** 31 minutes instead of the 30 in the PRD, to stay above Stripe's minimum.
- **D4. Payment methods:** cards, Apple Pay, Google Pay and Link, as the spec says. All are immediate. You choose them in a payment method configuration in Stripe (`STRIPE_PMC_ID`).
- **D5. A bag with too little stock** shows the stock message and no shipping, tax or total. Laravel's quote prices the whole saved quantity, which the shopper can't buy.
- **D6. "Continue payment"** reopens the same Stripe page, so the address isn't typed twice. That order keeps the total it was made with.
- **D7. Only the buyer sees the result page.** Signed out → sign in and come back. Someone else's order → page not found. The "limited" view is deleted.
- **D8. A refund that fails after it succeeded** moves the order from "Refunded" to "Refund failed" and raises an alert. Today's rules don't allow that step, so the shopper would keep reading that the money is back.
- **D9. A refund request that keeps failing** raises an alert and stays "Refund in progress", because Stripe may have made it. It is tried again every 15 minutes, for 3 days.
- **D10. `?mock=` samples** stay on checkout and are removed from the result page, which then shows only real orders. You lose the quick preview of the refund states.
- **D11. "View this order"** is hidden until plan 08. Links to an order go to its result page.
- **D12. Price changed between our page and "Pay":** the shopper sees the new total on Stripe's page before paying. Stopping on our page first isn't worth a new field, error code and texts.
- **D13. Alerts until plan 14** are database rows plus an error line in the log, because the admin alerts page isn't connected. The alternative is an email to you.
- **D14. Demo customer:** an order shows only the city, the country and a hidden name (`O••• K•••`). Items, totals and payment stay visible. This extends the demo privacy rule (FR-049), which names only the demo admin and vendor. Reviewers don't see the street they typed.

## Phase 0: preparation
- With your approval, push backend `feat/cart-api` and open its PR. You merge it, then finish plan 03's browser checks.
- You: create a Stripe test account, install the Stripe CLI, and set `STRIPE_KEY`, `STRIPE_WEBHOOK_SECRET`, `STRIPE_PMC_ID`, `FRONTEND_URL`, the frontend's `APP_ORIGIN` and `API_INTERNAL_URL`, and the same `BFF_SHARED_SECRET` on both sides. The restricted key needs write access to Checkout Sessions and Refunds only. I never read or write the keys.
- Back up the shared docs and create `feat/checkout-api` from `main` in both repositories.
- Baseline: the Checkout, Orders, Payments, Inventory and Ledger tests. Stop if any fail.

## Phase 1: Laravel, starting a checkout and reading an order
In Phases 1 and 2 the contract comes first, then the tests, then the code.

**Contracts:** `customer.md`, `integrations.md` (events, commands, keys), the limits in `README.md`, the refund step and the demo rule in `data-model.md`, and every place that says 30 minutes (D3).

**Starting a checkout**
- Reuse a pending order only when the new total is also the same.
- `CheckoutPages`, a small object made before the order, builds the success and cancel addresses (D2). It fails if `FRONTEND_URL` is missing, and `STRIPE_PMC_ID` is checked at the same point. Otherwise stock is reserved and then the request fails.
- Set test values for both in `phpunit.xml` and for `checkout:prove-concurrency`, or CI breaks.
- The language comes from `EmailLocale`. Keep its name and widen its comment. Make `FrontendUrl`'s error text general.
- Stripe calls stop after 10 seconds (5 to connect; today 80 and 30), so a slow Stripe can't hold all of Laravel's workers.

**Limits**
- The quote gets its own limit, 60 a minute. "Pay" and abandon share 10 a minute.
- "Already being prepared" sends `Retry-After: 5`.
- `ORDER_ALREADY_PAID` sends the order number, which is always the shopper's own.

**Reading an order:** `GET /api/orders/{number}`
- The contract's fields plus product photo, store theme, `reserved_until` and, while it can still be paid, `checkout_url`.
- Another shopper's order answers `404`. D14 lives in `PersonalDataMask`, which plans 08 and 15 extend.
- Items, variants, products, photos and store load together, with a test for the number of queries.

## Phase 2: Laravel, how an order ends
Three steps. Each ends with its tests, Pint and my line-by-line review.

**2a. Unpaid orders**
- `CloseUnpaidOrder` (order, reason, who) replaces `AbandonPendingOrder`: close the Stripe page, then expire the order. Checkout, abandon, the command and later plan 06 all use it. An order that is no longer pending makes no Stripe call.
- Closing a Stripe page uses a new key for each attempt, because Stripe repeats a saved error for at least 24 hours. Checkout and refund keys stay fixed.
- Handlers for `checkout.session.expired` and `checkout.session.async_payment_failed`. The second writes `expired` and `failed` in one update. Stock is released once.
- `POST /api/orders/{number}/abandon`. If the shopper has paid, it answers `ORDER_ALREADY_PAID`.
- `orders:expire-stale` runs every 5 minutes for orders 5 minutes past their time: oldest first, 100 at most, never two at once, with a lock that ends after 15 minutes. One failure doesn't stop the rest. If Stripe's page was completed but the order still waits, it leaves the order alone and raises an alert.

**2b. Late or wrong payments**
- An expired order stays expired and is refunded. A wrong amount cancels the order, releases the stock and is refunded.
- `TransitionOrder` gets one named method for this, `refundUnacceptedPayment()`: one update, both payment steps checked by the normal rules, both history rows. Nothing else can skip a step.
- Both cases save the payment's Stripe id and raise one alert. The store gets no credit.
- Refund only when Stripe says `paid`, and only an order that is `expired` with payment `unpaid` or `failed`, or `pending_payment` with a wrong amount. A second "paid" event for a confirmed or refunded order is ignored. The contract says "not `pending_payment`", which would refund good orders, so fix that line.
- Handlers check the state first and ignore what doesn't fit. Expected repeats are logged as info, so real errors stand out. An event from a different session than the order's own is ignored; if it was paid, it raises an alert.

**2c. Refunds and recovery**
- `RefundOrder`, a queued job with the key `refund-order-{id}`, is sent after the database commit. It first checks that the order still needs a refund.
- `refund.created`, `refund.updated` and `refund.failed` set the result. `canceled` counts as failed, and "Refund failed" is final.
- Refund events find their order by metadata, then payment id. A refund made by hand counts only if the order waits for its refund and the amount is the full total. Any other one is ignored and logged as an error.
- `payments:reconcile` runs every 15 minutes, never two at once, and calls two actions. An error in one doesn't stop the other. Both look at the last 3 days and skip the newest 10 minutes.
  - `RetryUnfinishedPaymentEvents` runs unfinished and failed events again, whatever the order's state.
  - `ResendMissingRefunds` sends the job again for orders in `refund_pending` without a refund id.
- A late failure can't overwrite an event that another try has already finished.

**Tests:** each event twice and out of order, payment against expiry at the same moment, a crash before the refund job, no Stripe call inside a transaction. Use the file names in `tasks.md` (T131 to T135, T138). Change the test that expects a wrong amount to leave the order waiting. Then the full suite.

## Phase 3: `/bff` handlers
- `GET /bff/checkout/[storeSlug]/quote`, `POST /bff/checkout/[storeSlug]`, `GET /bff/orders/[number]/status`, `POST /bff/orders/[number]/abandon`. Never cached. Both POST routes refuse requests from other sites.
- **Addresses are checked on the server:** the order number must match `CH-` and 6 to 16 digits, also on the result page, and the store name in the path is encoded.
- **`checkout_url` is accepted only if it is `https` on `checkout.stripe.com`.** One schema does this for "Pay" and for the order details.
- "Pay" waits up to 35 seconds. If it takes longer, the shopper can try again and gets the same order. Check your host's time limit for this route.
- `sendToBff()` passes on `details`.

## Phase 4: checkout page
- The quote is asked when the cart is loaded and saved, and again when the bag changes. Only the newest answer counts. With too little stock it isn't asked at all (D5).
- "Pay" is off until this bag's quote is there, and always off in a `?mock=` state. If the quote fails: "try again".
- After "Pay", fields lock with "Opening the payment page…", then Stripe opens. It unlocks after the Back button, and when Next.js brings the hidden page back.
- The address form gets Laravel's length limits, and Laravel's field errors appear under the fields. The address is never stored in the browser.
- Texts in both languages for: not enough stock (the cart reloads and names the item), empty bag, closed store, already paid (link to the result page), too many tries.
- "Unavailable" and "offline" both say "We couldn't open the payment page. Nothing was charged", which is true for Stripe and Laravel failures.
- Delete `paymentNotConnected`. The estimate code stays for the samples only.

## Phase 5: payment result page
- The server reads the real order once, into a small type of its own.
- While the order waits for payment, the browser asks only for its status every 4 seconds, 8 times, then says "Still confirming" with "Check again". A changed status reloads the page data once. A failed check changes nothing on screen.
- If the first load fails, or Laravel can't say who is signed in: "didn't load, try again", never "not found" or sign-in.
- "Continue payment" (D6) and "Cancel this order", which calls abandon. If the payment won, the page says so, and "See order" checks again until the order is confirmed.
- When confirmed, the cart reloads and "Still in your cart" shows the shopper's real bags.
- Delete `PaymentResultLimited` and its texts, `mockCancelPaymentOrder`, the page's `?mock=` states, `sampleBagsWithout`, `routes.paymentResultCanceled`, and the `SWAP POINT` comments this plan settles.

## Phase 6: docs
- `INTEGRATION.md`, `INTEGRATION-PHASES.md` (its plan 02 and 03 lines are out of date), `STRUCTURE.md`, `CLAUDE.md`, `api-gaps.md`, `.env.example`, the finished tasks in `tasks.md`, and this status.
- Deploy steps: backend first, the list of Stripe events to send, queue and scheduler running.

## Phase 7: checks
- Full backend suite, `checkout:prove-concurrency`, and both guards on the whole diff.
- Browser with Stripe test payments, in `/en` and `/ar`:
  - pay; declined card; leave Stripe, then continue or cancel; Back button; double click and two tabs
  - change the price or the bag while an order waits; someone else takes the last unit
  - stop the webhook while paying, then start it again; let an order expire
  - **late payment:** open Stripe's page, expire the order with a command that leaves the page open, then pay. Expect one refund and one alert
  - the same with Stripe's test card for a refund that fails later
  - API stopped on both pages, and the network cut while the result page is checking
  - demo customer: an order shows no street, postal code, phone or full name
  - someone else's order number, a wrong order number, and a POST from another site
- A new Stripe account may hold refunds as "pending" until it has a balance, so add test funds first.
- Don't run `migrate:fresh` between Stripe tests: order ids start again, and Stripe refuses reused keys for at least 24 hours.
- One pull request per repository. You merge both before plan 05, backend first.

## How it runs
- As in plan 03: Claude subagents implement (Opus 5.6 medium for complex work, Sonnet 5.6 high for small tasks, two at most). I review every phase before the next one; Phases 1 to 3 line by line, because they handle money. Phase 2 is reviewed three times: 2a, 2b and 2c.
- Every phase ends with `clean-code-guard` and `test-guard`. After each frontend phase, you run `tsc`, lint, `check:lines` and `check:translations`.
- Backend commits and pull requests carry no AI attribution.
