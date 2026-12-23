# CommerceHub integration: remaining phases

Each phase becomes its own file in `integration_plans/`, written and approved just before it runs. Plans 01 and 02 are finished, 03 and 04 are merged, 05 is in its final checks. Based on the docs, checked against the code on 2026-12-22; the status of 02 to 05 on 2026-12-23.

## Before phase 03
- **Done: plan 02 is on `main`** in both repositories since 2026-12-22 (backend PR #9, frontend PR #29).

## A. Buying
- **`03-cart-integration-plan.md`**: guest cart, signed-in cart, merge after sign-in, header count, "Add to cart". Merged into `main` in both repositories on 2026-12-22 (backend PR #10, frontend PR #30). The browser checks aren't recorded as finished. Deploy the backend first.
- **`04-checkout-integration-plan.md`**: quote, address, Stripe payment, result page. In Laravel: failed and expired payments, abandoning an order, releasing old reservations, refunding late or wrong payments, the return address. Phases 1 to 7 are done, tested against Stripe's test mode on 2026-12-23. Merged into `main` in both repositories on 2026-12-23 (backend PR #11, frontend PR #31). Deploy the backend first. Deploy steps: `INTEGRATION.md`.

## B. Selling
- **`05-vendor-store-integration-plan.md`**: open a store, settings, logo, resubmit, history. Adds file uploads and the `/api/revalidate` route, so store edits show at once. Laravel first: web address check, store deletion, color and typeface. Phases 0 to 6 are done and Phase 7 (full checks) is running, on `feat/vendor-store-api` in both repositories; nothing is committed. Deploy the backend first. Deploy steps: `INTEGRATION.md`.
- **`06-admin-stores-integration-plan.md`**: store list and details, approve, reject, suspend, reactivate. Laravel first: everything except approve and reject.
  - From plan 05: suspending must save a reason. The seller sees the reason of the latest suspension (`status_reason`).
- **`07-vendor-products-integration-plan.md`**: product list and form, options, photos, stock changes, stock history. Laravel is mostly ready; decide how photos upload before the product is saved.
  - From plan 05: Laravel takes product photos up to 5 MB, but the local PHP upload limit is 2 MB (`backend/docker/php/commercehub.ini` doesn't set `upload_max_filesize`; `post_max_size` is 8M) and Vercel's request limit is about 4.5 MB.

## C. Orders and money
- **`08-orders-integration-plan.md`**: order lists and details for customer, vendor and admin, delivery steps, cancelling with a full refund. Laravel first: all of it, using the refund code from 04.
- **`09-balance-payouts-integration-plan.md`**: vendor balance, ledger and payouts; admin payouts. The vendor side is ready; Laravel needs the admin side.

## D. Marketing (Laravel first for all four)
- **`10-landing-page-theme-integration-plan.md`**: page builder draft and publish, store colour and font, real sections on the store page.
  - From plan 05: Laravel's part of color and typeface is done (`theme` on `POST /api/stores` and `PATCH /api/vendor/store`). The Store theme page is still to connect.
- **`11-coupons-integration-plan.md`**: vendor coupons, and coupon codes at checkout.
- **`12-featured-products-integration-plan.md`**: vendor nominates, admin decides, home page shows the result.
- **`13-newsletter-integration-plan.md`**: sign-up, unsubscribe, subscriber list, CSV export.

## E. Finish
- **`14-dashboards-integration-plan.md`**: vendor and admin overviews and stats, admin alerts, users list. Laravel first.
- **`15-account-demo-emails-integration-plan.md`**: saved addresses and language, demo account limits, hidden personal data, daily demo reset, order and store emails.
- **`16-final-check-integration-plan.md`**: remove leftover sample data, fix the open search and "API down" problems from plan 02, test that stores and customers can't see each other's data, run every main journey in `/en` and `/ar`.

## How every phase runs
- Same steps as plan 02: decisions for you, baseline tests, contract, Laravel with tests, shared frontend code, pages, docs, checks, one PR per repository.
- Claude Sonnet 5.6 subagents implement, at `xhigh` effort for complex tasks and `high` for smaller ones; Opus 5.6 at `high` is only a last option, for very complex ones. At most 3 run at a time. The main session plans, briefs and reviews each step, and writes no code. `clean-code-guard` and `test-guard` run on every step.
- Each PR reaches `main` before the next phase starts, so work doesn't get stranded again.
- **Order that matters:** 03 → 04 → 08 → 09, and 04 → 11. Phases 10, 12 and 13 can swap places.

## Questions for you
1. Is this order right? If you want a demo sooner, 15's demo limits can move up to follow 09.
2. Should saved addresses and language be in this release? The address table exists, but neither has an endpoint or a contract, so dropping them makes 15 smaller.
