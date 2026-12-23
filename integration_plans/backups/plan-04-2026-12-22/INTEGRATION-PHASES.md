# CommerceHub integration: remaining phases

Each phase becomes its own file in `integration_plans/`, written and approved just before it runs. Plans 01 and 02 are finished. Based on the docs, checked against the code on 2026-12-22.

## Before phase 03
- **Get plan 02 onto `main`.** Its commits are missing there in both repositories: frontend PR #28 went into `feat/categories-api`, and backend PR #8 was closed unmerged. Two new PRs from `feat/catalogue-api` to `main` are open since 2026-12-22 and wait for your merge: backend PR #9 and frontend PR #29.

## A. Buying
- **`03-cart-integration-plan.md`**: guest cart, signed-in cart, merge after sign-in, header count, "Add to cart". Implemented on `feat/cart-api` in both repositories, not merged or deployed: waiting for your browser checks and merge. Deploy the backend first. Checkout shows the real bag; its shipping, tax and total are still estimates and paying is off until 04.
- **`04-checkout-integration-plan.md`**: quote, address, Stripe payment, result page. Laravel first: failed and expired payments, abandoning an order, releasing old reservations, refunding late or wrong payments. Today a payment that arrives after an order expired isn't refunded. Also fix the return address. Needs your Stripe test keys.

## B. Selling
- **`05-vendor-store-integration-plan.md`**: open a store, settings, logo, resubmit, history. Adds file uploads and the `/api/revalidate` route, so store edits show at once. Laravel first: web address check and store deletion.
- **`06-admin-stores-integration-plan.md`**: store list and details, approve, reject, suspend, reactivate. Laravel first: everything except approve and reject.
- **`07-vendor-products-integration-plan.md`**: product list and form, options, photos, stock changes, stock history. Laravel is mostly ready; decide how photos upload before the product is saved.

## C. Orders and money
- **`08-orders-integration-plan.md`**: order lists and details for customer, vendor and admin, delivery steps, cancelling with a full refund. Laravel first: all of it, using the refund code from 04.
- **`09-balance-payouts-integration-plan.md`**: vendor balance, ledger and payouts; admin payouts. The vendor side is ready; Laravel needs the admin side.

## D. Marketing (Laravel first for all four)
- **`10-landing-page-theme-integration-plan.md`**: page builder draft and publish, store colour and font, real sections on the store page.
- **`11-coupons-integration-plan.md`**: vendor coupons, and coupon codes at checkout.
- **`12-featured-products-integration-plan.md`**: vendor nominates, admin decides, home page shows the result.
- **`13-newsletter-integration-plan.md`**: sign-up, unsubscribe, subscriber list, CSV export.

## E. Finish
- **`14-dashboards-integration-plan.md`**: vendor and admin overviews and stats, admin alerts, users list. Laravel first.
- **`15-account-demo-emails-integration-plan.md`**: saved addresses and language, demo account limits, hidden personal data, daily demo reset, order and store emails.
- **`16-final-check-integration-plan.md`**: remove leftover sample data, fix the open search and "API down" problems from plan 02, test that stores and customers can't see each other's data, run every main journey in `/en` and `/ar`.

## How every phase runs
- Same steps as plan 02: decisions for you, baseline tests, contract, Laravel with tests, shared frontend code, pages, docs, checks, one PR per repository.
- OpenCode implements and I review each step. `clean-code-guard` and `test-guard` run on every step.
- Each PR reaches `main` before the next phase starts, so work doesn't get stranded again.
- **Order that matters:** 03 → 04 → 08 → 09, and 04 → 11. Phases 10, 12 and 13 can swap places.

## Questions for you
1. Should I open the two PRs for plan 02?
2. Is this order right? If you want a demo sooner, 15's demo limits can move up to follow 09.
3. Should saved addresses and language be in this release? The address table exists, but neither has an endpoint or a contract, so dropping them makes 15 smaller.
