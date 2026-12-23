# Plan 06: connect the admin's store pages

**Status: waits for your approval.** Written 2026-12-23 from the docs and a read-only check of the code (plan 05's code, now on `main` in both repositories), then discussed in two rounds with a review agent (Opus 5.6, high effort).

**Goal:** a platform admin sees every real store, reviews the waiting ones, approves or rejects them, and suspends or reactivates a store without harming customers who already paid (PRD US-STORE-02 and 04, and the store part of US-DEMO-02).

**Out of scope:** orders, delivery and cancelling (plan 08), payouts (09), featured products (12), alerts, users and the Overview's numbers (14), approval and rejection emails and the nightly demo reset (15).

## What the check found
- **Plan 05 is merged** since 2026-12-23 (backend PR #12, frontend PR #32). `INTEGRATION.md`, `INTEGRATION-PHASES.md` and plan 05 still say it waits.
- **Ready in Laravel, with tests:** approve and reject, with a refusal when the seller changed the store meanwhile.
- **Missing in Laravel:** the store list, store details, suspend and reactivate.
- **A suspension without a reason is accepted today,** and one exists: the local sample store Rusty Spoke.
- **Nothing ends unpaid orders when a store is suspended.** Their Stripe pages stay payable for up to 31 minutes.
- **A known gap from plan 04:** an order that is ended while its Stripe page is being created can still be paid, and is then refunded. Suspending makes this more likely.
- **The demo admin can really change things.** The contract says read-only, but the check isn't built. Today this matters only locally, because the demo accounts can't be created anywhere else.
- **There is no way to make a real admin.** The only local admin is the demo admin, and no command or seeder makes another.
- **The admin answer is too small for the pages.** It has no logo, colors, counts, last change, history, paid out or product photos.
- **Sample ids look like real ids.** Other admin pages link to sample stores 1 to 12. Number 8 is "Loom & Ladder" there, but the real Demo Store in the local database.
- **All 8 local stores were approved by the system,** and the page has no name for that.
- **The suspend dialog promises too much:** cancelling paid orders comes with plan 08.

## Already decided, so not asked again
- **Hidden people:** the demo admin sees hidden names and emails of real people, and the search doesn't find them. Sample people stay visible (PRD OQ-23).
- **A payment that arrives before the page is closed counts.** The order stays confirmed and the seller delivers it.
- **A suspension needs a reason, and sends no email** (PRD OQ-25, OQ-33).

## Decisions for you
- **D1. The demo admin becomes read-only now,** not in plan 15. It covers categories too, and replaces plan 01's D2. You then need a real admin account, so I add the command `admin:grant {email}`, which production needs as well.
- **D2. Admin pages that aren't connected** get the line "Sample data. This page isn't connected yet.", as in the seller dashboard. Their store links open the store list, searched by web address; an invented store then finds nothing. The sample number on "Alerts" in the menu is hidden until plan 14.
- **D3. Overview:** only "Stores waiting" becomes real, because it uses the same data. The rest says it is sample data.
- **D4. No stand-in photo on admin pages.** You judge what the seller sent, so a store without a logo shows an icon. Shoppers still see the stand-in.
- **D5. Store details keeps its numbers but loses three links,** to Orders, Payouts and Users, because those pages show sample data. They come back with plans 08, 09 and 14.

## Phase 0: preparation
- Back up the shared docs, because they aren't committed yet. Correct plan 05's status in them.
- `git fetch`, then create `feat/admin-stores-api` from `origin/main` in both repositories.
- Baseline: the Stores, Orders, Payments, Checkout, Catalog and Identity tests. Stop if any fail.

## Phase 1: Laravel, who may change what
In Phases 1 to 3 the contract comes first (`admin.md`, `data-model.md`), then the tests, then the code.
- **`BlockDemoMutations`** on the whole admin group: every request that isn't a read answers `403 DEMO_READ_ONLY` for a demo account.
- **`admin:grant {email}`** makes an existing account an admin. It shows the id, name and email and asks before saving. It refuses unknown and demo accounts, and an unconfirmed email, because anyone can register any address.
- **`PersonalDataMask`** also hides a person's name and email, judged by the viewer's `demo_role` and the person's `is_demo`.
- **`CatalogueSeeder`** marks the sample owners as `is_demo`, also those that already exist, and changes nothing else on a second run.
- `DemoAccountsSeeder` keeps refusing to run outside local and testing, because the other demo limits come with plan 15. Only its comment changes.

## Phase 2: Laravel, the store list and details
**`GET /api/admin/stores?status=&q=&sort=&page=&per_page=`**
- Without `status` it lists every store, A to Z. The contract says "pending" is the default, but the page needs "All". `status=pending` is oldest sent first.
- `sort`: `name`, `name-desc`, `change`, `change-desc`. `q` searches name, web address and owner name, with `%` and `_` as plain text.
- Each store: name, address, description, logo, initials, theme, status, `submitted_at`, owner name, `sent_again`, `last_change`. No email.
- `sent_again` means the history has an earlier rejection.
- `meta.counts`: how many stores of each status match the search. It uses the same search rule as the list, so a count can't reveal a hidden name.
- The number of queries doesn't grow with the number of stores.

**`GET /api/admin/stores/{id}`**
- Adds the owner with email and `is_hidden`, `updated_at`, `ever_approved`, and the counts of products, orders and active newsletter subscribers.
- `history`, newest first: from, to, reason (can be null), time, and who: the kind (`vendor`, `admin`, `system`) and a name, which is null when that account is gone. Names of real sellers and admins are hidden from the demo admin too.
- `balance`: available and pending from `StoreBalance`, plus paid out, the sum of the payouts.
- `window_photos`: the first photo of up to three active products.
- Approve, reject, suspend and reactivate answer with the same shape, so the page updates without a second request.

## Phase 3: Laravel, suspend and reactivate
**The two endpoints**
- `POST /api/admin/stores/{id}/suspend` with `{ reason }`, required, at most 1,000 characters, and `POST .../reactivate` without a body. Both use `StorePolicy::review`.
- `ChangeStoreStatus` refuses a suspension without a reason for every caller. `CatalogueSeeder`, `RevalidationWiringTest`, `DemoAccountsSeederTest` and `ChangeStoreStatusTest` suspend without one and get a reason.

**Ending unpaid orders**
- After the commit, one queued job per unpaid order closes its Stripe page, then ends the order with `STORE_SUSPENDED` and frees its stock. It uses `CloseUnpaidOrder`, as abandoning does, and 5 tries with the waits of `RefundOrder`.
- It leaves an order alone that was paid, cancelled or ended meanwhile: `CheckoutSessionCompleted` and `ILLEGAL_TRANSITION` end the job without another try. Only a Stripe failure is tried again.
- It always finishes, even if the store was reactivated in between, so no order keeps a closed page.
- Closing a page makes Stripe send its own "expired" event, which can arrive first. `CheckoutSessionExpired` therefore uses the reason `STORE_SUSPENDED` when the store is suspended. It reads the store without a lock. After a quick reactivation the reason can still be `SESSION_EXPIRED`, which is accepted.
- **If a job is lost,** the page closes by itself after 31 minutes, and the webhook or `orders:expire-stale` ends the order as today. No extra safety net.

**Closing the gap from plan 04**
- **`StartCheckout`** saves the new Stripe page's id under a lock on the order, **always**, because a late payment is only refunded when the id is known. If the order ended meanwhile, it doesn't give out the page's address, so nobody can pay there. It answers `STORE_UNAVAILABLE`, or the existing `429` with `Retry-After: 5` when the store is still open. It reads the store again to choose, and `CheckoutInProgress` gets an optional `$previous`.
- **`CloseUnpaidOrder`** locks the order. If it is no longer pending, everything works as today: an ended order stays as it is, a paid or cancelled one is refused.
- If it is still pending, it ends the order only when the page it closed, or "no page", is still what the order has. If a page appeared in between, it lets go of the lock, closes that page and tries once more. An order gets only one page, so once is enough.

**Rules for the implementer**
- No Stripe call inside a database transaction.
- Never lock an order while holding the store: a payment locks the order first and then needs the store, so the reverse order could deadlock. Find the unpaid orders after the commit.

**Tests**
- T149 (without users), T150 and T151 from `tasks.md`. Delivery and cancelling wait for plan 08.
- The order ends before the page's id is saved; the id appears after `CloseUnpaidOrder` read none; a payment on a page saved late is still refunded.
- Paid just before the job; Stripe down, then up; the "expired" event before the job; reactivated before the job.
- `checkout:prove-concurrency` before and after, plain and with `--same-user`. It only shows that nothing else broke: it never suspends a store.

**This is the riskiest phase, because it changes checkout.** I review it line by line.

## Phase 4: the frontend's server side
- `zod/mini` schemas for the list and details, and one mapper onto `AdminStoreRow` and `AdminStoreDetails`. Colors go through `mapTheme()`.
- `getAdminStores`, `getAdminStoreQueue` and `getAdminStore` read Laravel. A failed read shows its error panel, never "No stores". `404` gives "Page not found", and so does an id that isn't a safe whole number, without asking Laravel.
- A page past the end shows the last page. The search is cut at 100 characters.
- `POST /bff/admin/stores/[storeId]/approve`, `reject`, `suspend` and `reactivate`, with the same checks as the other handlers, never cached.
- Approve, suspend and reactivate clear `CATALOGUE_TAG` at once. A rejection changes no public page.

## Phase 5: the pages
- **Stores and Store details** show real data. Their `?mock=` states go away. The other admin pages keep theirs.
- **Answers to a decision:**
  - `ILLEGAL_TRANSITION` → "This store's status changed", `STORE_CHANGED` → "read it again". Both reload the store.
  - `404` → the seller deleted the store meanwhile. The page says so and goes back to the list.
  - `DEMO_READ_ONLY` → the demo message.
  - Anything else keeps the dialog and its text.
- After a decision the page data is refreshed, so the list and the Overview are right when you go back.
- **History** says "CommerceHub" for the system and "A former admin" for an account that is gone. A status without a reason shows no empty box.
- **Suspend dialog:** without the sentence about cancelling paid orders, until plan 08.
- **D2 to D5.** The five links of D2: `AdminOverviewTopStore`, `AlertCard`, `AdminOrderStorePanel`, `AdminPayoutStoreLink`, `AdminUserStoreCell`.
- New texts in both languages. No file over 300 lines.
- Delete the samples, mock states and `SWAP POINT` comments this plan settles. `adminStoreRecords` stays, because payouts, users, orders and the Overview still use it.

## Phase 6: docs
- `INTEGRATION.md` (tables, suspension, the closed gap, how to make an admin, deploy steps), `INTEGRATION-PHASES.md`, `STRUCTURE.md`, `CLAUDE.md`, `AGENTS.md`, `api-gaps.md` (D2, D3).
- `tasks.md`: tick only what is fully done. T149, T154, T162, T223 and T224 stay open, with a note on what is left.
- Notes for later plans: 08 brings back the cancel sentence and the orders link; 09 the payouts link; 14 the users link and the menu number; 08, 09, 12 and 14 remove the sample line from their pages; 15 already has `BlockDemoMutations` and part of the mask.
- **Deploy order:** backend first, restart the queue worker, `admin:grant` for your account, then the frontend. No migrations. Run `CatalogueSeeder` again wherever the sample catalogue was seeded, also locally.

## Phase 7: checks
- Full backend suite, Pint, both guards on the whole diff, `tsc`, lint, `check:lines` and `check:translations`.
- Browser, in `/en` and `/ar`, at computer and phone width:
  - **List:** each status, an Arabic search, a search with `%`, both sorts, more than 20 stores, a page past the end
  - **Review:** approve; reject without a reason, with 1,001 characters, then properly; the seller resends and "What you asked for" shows
  - **Two people at once:** the seller edits while you read; two admins decide; the seller deletes the waiting store
  - **Suspend** a store with a paid order, an unpaid order with an open Stripe page, and a cart: the page closes, the stock is free, the cart stays, checkout says the store is unavailable, the seller sees the reason and can't edit
  - pay at the same moment as the suspension, in Stripe's test mode
  - **Reactivate:** the store is back on the home page and in search
  - **Rusty Spoke,** suspended without a reason
  - **Demo admin:** every decision ends in the demo message, categories too; real people are hidden
  - a customer and a seller can't open the pages or call the handlers; a POST from another site is refused
  - API stopped; queue stopped, then started
- One pull request per repository. Both reach `main` before the next plan starts, backend first.

## How it runs
- Your rule of 2026-12-23: Sonnet 5.6 subagents implement, at `xhigh` effort for complex tasks and `high` for smaller ones. Opus 5.6 at `high` is only a last option, for very complex ones. At most 3 run at a time, never two on the same files. I plan, brief and review, and write no code.
- Phases 1 to 3 run one after another in `backend/`. Phase 4 can start once the contract of Phases 2 and 3 is written.
- Every phase ends with `clean-code-guard` and `test-guard`. You allowed me to run commands, so my side runs the frontend checks.
- Backend commits and pull requests carry no AI attribution.
