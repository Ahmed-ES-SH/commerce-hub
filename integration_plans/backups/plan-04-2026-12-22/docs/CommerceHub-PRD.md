# CommerceHub — Product Requirements Document (PRD)

> **Status:** Draft v4 for review · **Date:** 2026-12-12 · **Owner:** ahmed
> **Phase:** Design (no application code yet; Laravel skeleton only)
> **Source documents:** `CommerceHub-Project-Spec-v3.md` (the spec), `backend/specs/001-commercehub-platform/spec.md` (the feature spec) and `CommerceHub-schema-v6.sql` (source of truth for the data model). Old versions are in `docs/archive/`.
> **How this relates to the spec:** this PRD says *what* CommerceHub must do and *why*, and how we will know it works. The spec says *how*. Where the spec already defines a rule, this PRD links to the section (for example "spec §10.3") instead of repeating it. If the two ever disagree, the spec and schema v6 win until this PRD is updated.
> **Payments model (owner decision 2026-12-09, closes OQ-10):** CommerceHub is a portfolio project, so it does **not** use Stripe Connect. Every payment goes to one platform Stripe account in test mode. Each store's share (order total minus the platform fee) is kept in an append-only vendor ledger, becomes available after a 7-day hold, and is paid out by an admin as a recorded payout. Draft v2 of this PRD describes that model throughout. Spec v3 §12 (Connect onboarding, destination charges, transfer reversal) is superseded by `backend/specs/001-commercehub-platform/spec.md` FR-010 and schema v6.
> **Languages (owner decision 2026-12-10):** the interface ships in **Arabic and English**, with Arabic right-to-left and the locale in every URL (`/ar/...`, `/en/...`). The spec and schema v6 assume English only; where they disagree on language, this PRD wins until they are updated. OQ-16 to OQ-19 were closed the same day. Two of those decisions need schema changes not yet in schema v6: `users.locale` (`ar`/`en`, OQ-17) and `categories.name_ar` / `name_en` replacing `categories.name` (OQ-18). OQ-20 is still open.
> **Screen decisions (2026-12-12):** designing the screens raised questions that the spec and this PRD left open. They are answered in OQ-21 to OQ-35 and written into the stories below. Where spec v3 says something else (for example §4.4, §5.2 or §10.4), this PRD wins until the spec is updated. No schema change is needed.

---

## Contents

1. Summary
2. Problem and goals
3. Personas
4. Scope by priority
5. User journeys
6. User stories and acceptance criteria
7. Functional requirements by module
8. Non-functional requirements
9. Success metrics
10. Dependencies
11. Risks and mitigations
12. Open questions
13. Glossary
14. Document history

---

## 1. Summary

CommerceHub is a **multi-store e-commerce platform on the Shopify model**. Any registered user can open one store with its own storefront, a customizable landing page and a vendor dashboard. Customers have one platform account and can buy from any store, but **every cart and every order belongs to exactly one store**: there is no unified cross-store cart and no order splitting (spec §1.1, §1.2). A platform admin approves stores, manages categories, moderates featured products and watches payment problems. The whole interface is available in **Arabic (right-to-left) and English**, and a visitor can switch between them on any page.

Payments go to **one platform Stripe account in test mode** through Stripe Checkout. The platform keeps a 5% commission. Each store's share (order total minus the fee) is credited to an append-only **vendor ledger**, becomes available after a 7-day hold, and is paid out by an admin as a recorded payout. There is no Stripe Connect and no money is sent to vendors by the platform (FR-010, schema v6).

CommerceHub is **portfolio project 1 of 3**. It has to work as a real, demo-able product, and it has to prove specific engineering skills: transactional consistency, database-level tenant isolation, a vendor payout ledger, a schema-validated page builder, secure cross-domain auth and idempotent webhooks (spec §1.3).

---

## 2. Problem and goals

### 2.1 Problem

**For the product:** small sellers want their own branded store without running their own e-commerce stack, and shoppers want one account to buy from many independent stores. A platform has to give each seller real isolation (their data, their money, their page) while running checkout, payments and moderation centrally.

**For the portfolio:** typical e-commerce demos stop at "CRUD plus a Stripe button". They do not show what breaks in production: overselling under concurrency, duplicate webhooks, payments that arrive after an order expired, one tenant reading another tenant's data, or a cached page showing a stale price. A reviewer cannot tell from such a demo whether the developer can handle money and multi-tenant data safely.

### 2.2 Product goals

| # | Goal | How it shows |
|---|---|---|
| G1 | A seller can open a store, get approved, sell and see what they have earned | Vendor journey works end to end (§5.2) |
| G2 | A customer can shop across stores with one account and pay safely | Guest → login → merge → checkout journey (§5.1) |
| G3 | The platform keeps control | Store review, suspension, featured moderation, alerts inbox |
| G4 | Every store has its own branded landing page | Section-based builder with draft/publish (spec §5.2) |
| G5 | A visitor can try every role in minutes | Shared demo accounts, read-only demo admin, nightly reset (spec §3) |
| G6 | Arabic and English speakers get the same product | Every screen, email and error in both languages; Arabic pages mirror right-to-left (§6.14) |

### 2.3 Engineering goals (what the project must prove)

| # | Goal | Proof required |
|---|---|---|
| E1 | Transactional consistency | No oversell under concurrent checkout; stock moves exactly once per order (spec §9, §20.3) |
| E2 | Tenant isolation at the database level | Composite FKs on `(store_id, id)` plus policies; IDOR tests return `404` (spec §13.1, §20.2) |
| E3 | Vendor payout ledger | Append-only `vendor_ledger_entries`: one sale credit and at most one refund debit per order (unique index); a payout never exceeds the available balance; for every store, pending + available = sale credits − refund debits − payouts (FR-010, SC-013) |
| E4 | Idempotent, verified webhooks | `payment_events.stripe_event_id UNIQUE`, state-machine handlers, duplicate events are no-ops (spec §12.2) |
| E5 | Secure auth across two domains | BFF with httpOnly cookie; token never reaches browser JS (spec §15) |
| E6 | Schema-validated page builder | Zod and Laravel rules per section type; no raw HTML (spec §5.2) |
| E7 | Tested, documented, deployable | Pest, Playwright, concurrency script, OpenAPI, ADRs, CI, deployed (spec §20, §22) |
| E8 | Bilingual, bidirectional UI | Translation parity check in CI; layouts use logical (start/end) properties only; Playwright journeys run in both `/en` and `/ar` |

### 2.4 Non-goals

Everything in spec §18.4 is out of scope. The ones most likely to be asked about: a unified cross-store cart, store staff accounts, custom domains or subdomains, per-store tax and shipping, partial refunds and returns, delayed payment methods (ACH), reviews and messaging, multiple currencies, languages other than Arabic and English, live-mode payments, Stripe Connect or any money actually moved to vendors by the platform (payouts are recorded, not sent), and sending newsletters (OQ-1, closed).

---

## 3. Personas

### 3.1 Customer — "Mona, the shopper"

- **Who:** anyone with a platform account. Every authenticated user is a customer (spec §2.1).
- **Wants:** find products across stores, see which store sells each one, check out quickly, trust that the price she sees is the price she pays, and cancel if she changes her mind before shipping.
- **Frustrations to avoid:** losing her cart when she logs in, being charged for an order that then "disappears", unclear totals when a coupon drops her below free shipping.
- **Key constraints:** no guest checkout (spec §7.1); she can hold one pending order per store (spec §10.3).
- **Language:** Mona may shop in Arabic or English, and may switch mid-session. Stores she buys from may write their product text in either language.

### 3.2 Store owner / vendor — "Karim, the small seller"

- **Who:** a user who owns a row in `stores`. One store per user, no staff (spec §2.1).
- **Wants:** open a store without talking to anyone, look professional (logo, colors, landing page), manage products with variants and stock, see orders and update fulfillment, run coupons, and see what he has earned, what is still on hold and what has been paid out.
- **Frustrations to avoid:** a rejection with no reason, overselling stock he does not have, losing work on his landing page before it is ready, other sellers seeing his data.
- **Key constraints:** the store sells only when `status = active` (`Store::canSell()`, schema v6). His balance (pending, available and the ledger) lives in the vendor dashboard. Payouts are recorded by the admin; the money itself is paid outside the platform.
- **Language:** Karim uses the dashboard in Arabic or English. His store name, products and landing page are written once, in the language he chooses; there is no second-language version (OQ-16, closed). His store slug stays in Latin letters (schema check), even when the store name is Arabic.

### 3.3 Platform admin — "Sara, the operator"

- **Who:** a user with `users.is_platform_admin = true`.
- **Wants:** a review queue for new stores, a way to suspend bad actors without hurting customers who already paid, control over what is featured on the home page, a clear inbox for money problems (failed refunds, auto-refunds, failed webhooks), a way to record vendor payouts that can never overpay a store, and simple platform stats.
- **Frustrations to avoid:** finding out about a failed refund from an angry customer; a webhook retry storm filling the inbox with duplicates.

### 3.4 Secondary persona — "The reviewer" (recruiter or engineer evaluating the portfolio)

- **Wants:** to try the product as all three roles in a few minutes without signing up or breaking anything, then read how the hard parts were solved.
- **Served by:** demo accounts with credentials on the login page, the read-only demo admin, the nightly reset, the case study and ADRs (spec §3, §22). This persona drives several requirements (demo mode, documentation) that a real store owner would never see.

---

## 4. Scope by priority

Priorities follow spec §18. Items marked *(guess)* are defaults from spec §17.3 that ahmed has not confirmed yet (see §12).

### 4.1 P0 / MVP — the project is not complete without these

| Area | Included | Spec |
|---|---|---|
| Auth | BFF login/register/logout, httpOnly cookie, multi-role accounts | §2.1, §15 |
| Store lifecycle | Self-registration, admin approve/reject (with reason), vendor resubmit, suspend/reactivate, store status history *(guess)* | §2.2, §2.2.1, §2.3 |
| Store identity | Store logo *(guess)* | §6.1.1 |
| Vendor balance | Append-only ledger (sale credit, refund debit, payout debit), 7-day hold, vendor balance page, admin payouts page | FR-010, schema v6 |
| Admin alerts | Inbox for refund failures, auto-refunds and failed webhooks *(guess)* | §4.5 |
| Catalog | Products, variants, processed WebP images, stock, global categories | §4.3, §6, §6.1 |
| Platform home | Hero, store directory, global search with store names | §4.1 |
| Storefront | Published landing page render, fixed product page, tag-based ISR | §5.1, §5.2, §14.5 |
| Cart | Guest `localStorage` cart, merge on login, per-store DB cart, grouped cart page | §7 |
| Checkout | Server-authoritative totals, tax, shipping, commission; one pending order per store | §8, §10.3 |
| Inventory | Reserve, commit, release with movements, exactly once | §9 |
| Payments | Stripe Checkout on the platform account, verified idempotent webhooks, unpaid-order endings, auto-refund path | §10.2, §10.5, §12.2 |
| Orders | Three-axis state machine with history and reasons; vendor and admin order management | §10.1 |
| Suspension | Suspended store behaviour for storefront, carts, pending and paid orders | §2.3 |
| Isolation | Composite FKs, policies, IDOR tests | §13.1, §19 |
| Demo | Three demo accounts, read-only demo admin, nightly reset | §3.1–§3.3 |
| Languages | Arabic and English interface, locale in the URL, language switcher, right-to-left Arabic layout, localized error messages, Western digits and USD in both | PRD §6.14 |

### 4.2 P1 — important, built after P0

| Area | Included | Spec |
|---|---|---|
| Landing page builder | Section editing (eight section types), reorder, draft/publish, theme | §5.2, OQ-27 |
| Coupons | Per-store fixed/percentage coupons, once per customer | §11 |
| Cancellation | Cancel paid, unfulfilled order with full refund and a ledger refund debit | §10.4, FR-010 |
| Account | Password reset by email, optional email confirmation, account settings (name, email, password), deleting an unused store | OQ-24, OQ-26 |
| Featured products | Vendor nomination, admin moderation and direct featuring | §4.2 |
| Order history | Customer order list and detail | §18.2 |
| Stats | Vendor store stats; platform stats with gross commission | §4.4, §5.3 |
| Emails | Order confirmation, cancellation/refund, store approval/rejection via Resend, in the recipient's language (OQ-17) | §16.4 |
| Newsletter signup | Newsletter CTA section, subscribe/unsubscribe, vendor list and CSV export (scope and priority confirmed 2026-12-10) | §5.4 |

> Note: the auto-refund path (P0) reuses the refund job built for cancellation (P1). In practice the refund job and refund webhook handling must ship with P0; only the customer/vendor/admin **cancel buttons** are P1.

### 4.3 P2 — cut first if time is short

Ephemeral sandbox store (spec §3.4), sales trend charts, per-variant images, saved address book (spec §13.3), advanced filters, email to admins on new alerts. Their tables and columns already exist in schema v6 and stay unused until built (spec §18.3).

### 4.4 Release plan

Spec §21 estimates **22–28 working days**. Suggested order:

1. **Phase 0 — Foundation:** repo layout, Docker, CI, migrations from schema v6, design tokens (spec §23 #6), locale routing, Arabic and English fonts and the translation files. Arabic support is built in from the start, not added at the end: every later phase ships its screens in both languages.
2. **Phase 1 — P0 core:** auth/BFF → stores and admin review → catalog and images → storefront and search → cart → checkout, inventory, Stripe, webhooks → vendor ledger and payouts → order management → demo mode.
3. **Phase 2 — P1:** refund job hardening and cancellation → builder UI → coupons → featured → emails → stats → newsletter.
4. **Phase 3 — P2** if time remains.

Cut rule (spec §21): drop P2 first, then P1 items in reverse order of demo value.

---

## 5. User journeys

These are the end-to-end flows that must work in the deployed demo. Each maps to a Playwright test in spec §20.4.

### 5.1 Customer: browse to paid order

1. Mona lands on the platform home, searches "hoodie", and sees results from several stores, each card showing the store name.
2. She adds a hoodie from Store A and a book from Store B as a guest. The header badge shows 2 items.
3. On `/cart` she sees two groups, each with its own subtotal and checkout button. She clicks checkout on Store A.
4. She is sent to login, logs in, and her guest cart is merged into her account cart. Any adjustment (for example a reduced quantity) is explained.
5. On `/checkout/store-a` she enters a shipping address, applies a coupon and sees the server-computed total.
6. She pays on Stripe Checkout with the test card and returns to a page that waits for the webhook to confirm the order.
7. The order is confirmed, she gets a confirmation email, and only Store A's items leave her cart. Store B's group is still there.

### 5.2 Vendor: from sign-up to first sale

1. Karim registers and creates a store. It is `pending` and his dashboard shows a "pending review" banner.
2. The admin rejects it with a reason. Karim sees the reason, edits the store and resubmits.
3. The admin approves it and the store can sell at once. His balance panel shows zero pending and zero available.
4. He uploads a logo, adds a product with variants and images, and sets stock.
5. He builds a landing page from sections, previews the draft and publishes. The public page updates.
6. A customer buys; Karim sees the order and moves it to processing, shipped, delivered.
7. The sale appears in his balance as pending (order total minus the 5% fee) and becomes available 7 days later. When the admin records a payout, it shows in his ledger and his available balance drops by that amount.

### 5.3 Admin: keeping the platform healthy

1. Sara reviews the queue of pending stores, oldest submission first, and approves or rejects with a reason.
2. She approves vendor nominations for the home page's featured products.
3. She sees an open alert: an auto-refund for a payment that arrived after the order expired. She checks the order timeline and marks the alert resolved with a note.
4. She suspends a store. Its storefront shows "Store unavailable", pending orders expire, and paid orders can still be fulfilled by the seller, or cancelled by the customer or an admin.
5. She records a payout for a store, up to its available balance. A larger amount is refused.

### 5.4 Arabic shopper: the same journey, right-to-left

1. A visitor whose browser prefers Arabic opens the platform and lands on `/ar`. The page is right-to-left, set in the Arabic fonts, and every label is in Arabic.
2. She searches in Arabic and in English; results show store names as the stores wrote them, Latin or Arabic, without scrambled punctuation.
3. Cart, login, merge, checkout and order history work exactly as in §5.1, all in Arabic, with prices in Western digits and USD.
4. She switches to English from the header; she stays on the same page in `/en`, and her choice is remembered on her next visit.
5. Her order confirmation email arrives in Arabic (OQ-17).

### 5.5 Reviewer: try every role

1. The login page lists three demo accounts.
2. As demo admin, every button is visible; any action shows "not allowed in the demo environment" and a banner explains demo mode.
3. As demo vendor and demo customer, everything works except changing email/password and deleting the store.
4. Next morning everything is back to seed state.

---

## 6. User stories and acceptance criteria

Format: **ID — As a … I want … so that …**, then acceptance criteria (AC). Priority in brackets. IDs are stable so tests and tickets can reference them.

### 6.1 Accounts and auth

**US-AUTH-01 [P0] — As a visitor, I want to register and log in so that I can buy and open a store.**
- AC1: Register and login set an httpOnly, `secure`, `sameSite=lax` session cookie; the API token is never present in any response body readable by browser JS (spec §15.2).
- AC2: Logout deletes the token server-side; the old cookie no longer authenticates.
- AC3: Tokens expire after 7 days.
- AC4: Auth endpoints are rate-limited per client IP (forwarded via the BFF, spec §15.2).
- AC5: Email verification is not required to purchase (spec §2.4).
- AC6: After registration the platform emails a 6-digit code that works for 15 minutes. Confirming the address is optional and blocks nothing: buying and selling work without it (OQ-26).

**US-AUTH-02 [P0] — As a user, I want one account to act as customer, vendor and (if granted) admin, so that I do not juggle logins.**
- AC1: Every authenticated user can shop; owning a store unlocks `/vendor`; `is_platform_admin` unlocks `/admin`.
- AC2: A user without the role gets `403` from the API and is redirected away in the UI.

**US-AUTH-03 [P0] — As a user returning from login, I want to land where I was going, safely.**
- AC1: `redirect` accepts only relative paths starting with `/` and not `//`; anything else falls back to `/` (spec §7.1).

**US-AUTH-04 [P1] — As a user who forgot my password, I want to set a new one from an email link.**
- AC1: Asking for a link always gives the same answer, so nobody can learn whether an email has an account.
- AC2: The link works once and for 30 minutes. An expired or used link offers a new one.
- AC3: Setting a new password signs out every device.
- AC4: Demo accounts get no link, and their password cannot be changed this way.

**US-AUTH-05 [P1] — As a user, I want to change my name, email and password.**
- AC1: A new email or password needs the current password. Changing only the name does not.
- AC2: A new email works for signing in at once, counts as not confirmed, and gets a new code (US-AUTH-01 AC6). Nothing is blocked until it is confirmed.
- AC3: A password change signs out every other device. The one in use stays signed in.

### 6.2 Store lifecycle

**US-STORE-01 [P0] — As a user, I want to create a store so that I can start selling.**
- AC1: A user can own at most one store; a second attempt fails with a validation error.
- AC2: A new store is `pending`, has `submitted_at` set, and a `store_status_history` row `NULL → pending` with actor `vendor`.
- AC3: Store slug is unique and URL-safe (schema check).
- AC4: Store creation is rate-limited.
- AC5: The store name has at most 20 characters, and the description is required (OQ-25).
- AC6: The web address (slug) cannot be changed after creation.

**US-STORE-02 [P0] — As an admin, I want a review queue so that I can approve or reject new stores.**
- AC1: The queue lists `pending` stores ordered by `submitted_at`.
- AC2: Approve sets `active`; reject sets `rejected` and requires a reason. Both set `reviewed_at`/`reviewed_by` and write exactly one history row in the same transaction (spec §2.2.1).
- AC3: An illegal transition (for example `rejected → active`) is rejected by both the app and the DB check.
- AC4: The vendor receives an approval or rejection email [P1 emails].
- AC5: If the vendor changed the store after the admin opened it, approving or rejecting is refused, and the admin reads the new version first (OQ-25).

**US-STORE-03 [P0] — As a rejected vendor, I want to see why and resubmit after fixing it.**
- AC1: The dashboard banner shows the latest `rejection_reason` with an "edit & resubmit" action.
- AC2: Resubmitting moves `rejected → pending` and resets `submitted_at`.
- AC3: Resubmission is limited (default guess: 3 per 24 h, counted from history rows); over the limit returns `429`.
- AC4: A vendor can edit the store while it is pending or rejected, and can add products and a logo. Editing an active store needs no new review.

**US-STORE-04 [P0] — As an admin, I want to suspend and reactivate a store without harming customers who already paid.**
- AC1: Suspension behaves exactly as spec §2.3: storefront shows "Store unavailable"; products leave search, featured and directory; pending orders expire with reason `STORE_SUSPENDED` after their Stripe session is expired; carts are kept but checkout is blocked.
- AC2: The suspended vendor's dashboard is read-only except fulfillment updates on existing orders (`EnsureStoreWritable`).
- AC3: Customer and admin can still cancel paid, unfulfilled orders of a suspended store. The suspended vendor cannot.
- AC4: Suspension and reactivation trigger storefront revalidation.
- AC5: Suspending requires a reason, and the vendor's dashboard shows it. No email is sent for a suspension or reactivation.
- AC6: A suspended store can still be paid out; only the available balance decides (US-STORE-07 AC1).
- AC7: Shoppers read that the store is "unavailable", never that it is suspended.

**US-STORE-05 [P0] — As a vendor, I want to see my balance so that I know what I have earned and what has been paid out.**
- AC1: Every payment goes to the platform's single Stripe account; a store needs no payment setup to sell, and CommerceHub never collects bank details.
- AC2: When a verified payment confirms an order, exactly one `sale_credit` (order total minus platform fee) is written, available 7 days later; a duplicate webhook writes nothing.
- AC3: Cancelling a credited order writes exactly one `refund_debit` that reverses the credit, in the same transaction as the cancellation (OQ-21). The result of the customer's refund does not change it. It is available at the later of the cancellation time and the credit's `available_at`: a cancellation inside the hold reduces pending, one after the hold reduces available. If the credit was already paid out, the available balance goes negative and later credits net it off (OQ-15).
- AC4: The balance page shows pending (not yet available) and available balance, and the ledger entries with their order or payout. A new store shows zero and zero. A negative available balance is shown as an amount owed, with the refunds that caused it.
- AC5: The store appears in search, directory and checkout only when `Store::canSell()` (`status = active`) is true.
- AC6: Another store's ledger returns `404`.

**US-STORE-06 [P0, guess] — As a vendor, I want to upload a logo so that my store looks like mine.**
- AC1: Upload goes through the API; content-based MIME check; max 2 MB (guess); EXIF stripped; WebP at 128 and 512 px (guess); no crop (spec §6.1.1).
- AC2: Replacing a logo deletes the old objects only after the DB commit.
- AC3: With no logo, the UI shows the store's initials.
- AC4: A logo change triggers storefront revalidation.

**US-STORE-07 [P0] — As an admin, I want to record payouts so that each store's balance shows what it has been paid.**
- AC1: A payout amount must be greater than 0 and at most the store's available balance when it is recorded; otherwise it fails with a validation error, also under concurrent requests. A store with a zero or negative available balance cannot be paid out.
- AC2: Recording writes one `vendor_payouts` row (amount, reference, note, admin, time) and one `payout_debit` ledger entry in the same transaction.
- AC3: Admins can list payouts per store.
- AC4: The demo admin cannot record payouts (`403 DEMO_READ_ONLY`).
- AC5: The vendor can read the payout's reference and note, so the form calls the field "Note for the store". The same reference can be used for several payouts.

**US-STORE-08 [P1] — As a vendor, I want to delete a store I never used.**
- AC1: A store can be deleted only when it has no orders, payouts or ledger entries; otherwise the API refuses and nothing changes.
- AC2: Deleting also removes its products, images, landing page, coupons and subscribers. The web address is free again, and the user can create a new store.
- AC3: The demo vendor (US-DEMO-03 AC2) and a suspended vendor cannot delete their store.

### 6.3 Catalog

**US-CAT-01 [P0] — As a vendor, I want to create products with variants so that I can sell items with options like size and color.**
- AC1: Every product has at least one variant; a simple product has one variant with an empty `options_signature`.
- AC2: Duplicate option combinations on the same product are rejected; SKU is unique per store.
- AC3: Compare-at price, if set, must be greater than price; prices are integer cents ≥ 0.
- AC4: Each product belongs to one global category; vendors cannot create categories.
- AC5: A product has at most 3 kinds of options (for example size and color) and 50 variants (OQ-28).
- AC6: A product can go on sale without a photo; the form recommends one.

**US-CAT-02 [P0] — As a vendor, I want to upload product images safely.**
- AC1: Max 5 MB, MIME verified from content, EXIF stripped, re-encoded to WebP at 400/800/1600 px, random UUID key (spec §6.1).
- AC2: A wrong type, oversize file or spoofed extension is rejected with a validation error.
- AC3: The API does not accept `variant_id` on images in the MVP.
- AC4: A product has at most 8 images.

**US-CAT-03 [P0] — As a vendor, I want to adjust stock and archive products without breaking past orders.**
- AC1: Every stock adjustment writes an `adjustment` inventory movement.
- AC2: A product or variant referenced by orders can be archived but not deleted.
- AC3: Archived variants disappear from the product page and are dropped from carts on the next preview/merge.

**US-CAT-04 [P0] — As an admin, I want to manage global categories (max 2 levels).**
- AC1: A category can have a parent; a third level is rejected by the DB.
- AC2: Every category has an Arabic and an English name, both required; the platform shows the one for the visitor's language (OQ-18).
- AC3: An unused category can be deleted. A used one can only be hidden. A new category goes to the end of its level (OQ-29).

### 6.4 Discovery and storefront

**US-DISC-01 [P0] — As a shopper, I want to search all stores at once and see who sells each product.**
- AC1: Results include only `active` products from stores where `canSell()` is true.
- AC2: Every product card shows the store name.
- AC3: Search is dynamic (not ISR) and rate-limited.

**US-DISC-02 [P0] — As a shopper, I want to browse the store directory and featured products on the home page.**
- AC1: The directory lists sellable stores with logo (or initials) and description.
- AC2: Featured shows `featured_status = approved` products ordered by `featured_at`.

**US-DISC-03 [P0] — As a shopper, I want a fast store page and product page that never shows a wrong price at checkout.**
- AC1: Landing and product pages are ISR with the tags in spec §14.5.
- AC2: Stock availability is fetched client-side, never baked into the cached page.
- AC3: A price change by the vendor revalidates the affected pages; even if a page is briefly stale, checkout charges the current server price.
- AC4: Prices show an "excl. tax" label.

### 6.5 Landing page builder

**US-PAGE-01 [P0 render / P1 builder] — As a vendor, I want to build my landing page from ready-made sections so that it looks branded without coding.**
- AC1: Available sections: Hero, Featured Products, All Products, Categories Grid, Banner, Text + Image, FAQ, Newsletter CTA. Text + Image works without a photo (OQ-27).
- AC2: I can add, remove, reorder and edit sections; edits save to the draft only.
- AC3: Publishing copies the draft to `published_sections` and revalidates **only my store's** pages.
- AC4: Section props that fail the per-type schema are rejected by the API (not only by the form).
- AC5: There is no way to enter custom HTML or CSS; text is always rendered escaped.
- AC6: All Products shows everything the store sells. A tile of the Categories Grid filters it on the same page.
- AC7: Photos in sections are photos of the store's own products; there is no separate upload.
- AC8: The draft saves itself shortly after a change.
- AC9: A new store starts with a Hero and an All Products section, so its page is never empty.

**US-PAGE-02 [P1] — As a vendor, I want to set a primary color and font.**
- AC1: Color must be `#RRGGBB`; font must come from the allowed list.
- AC2: Text on the store color must reach a contrast of 4.5:1. A color that allows neither white nor dark text at that contrast is shown slightly darker.

### 6.6 Cart

**US-CART-01 [P0] — As a guest, I want to fill a cart before logging in.**
- AC1: The guest cart in `localStorage` holds only `variant_id` and `quantity`, never prices.
- AC2: Prices and availability come from `POST /api/cart/preview` (public, rate-limited), grouped by store.

**US-CART-02 [P0] — As a shopper, I want my guest cart merged when I log in.**
- AC1: Same variant in both carts → quantities summed, capped at available stock and at 10.
- AC2: Unavailable, archived or unsellable-store items are dropped.
- AC3: The response lists `adjustments` and the UI explains each one.
- AC4: After merge, `localStorage` is cleared and I land on the checkout page I was heading to.

**US-CART-03 [P0] — As a shopper, I want a cart page grouped by store.**
- AC1: Each store group shows its own subtotal and checkout button; the header badge counts items across all stores.
- AC2: A group for a store that cannot sell shows "store unavailable" and its checkout is disabled.

### 6.7 Checkout, payment and orders

**US-CHK-01 [P0] — As a shopper, I want to check out one store's cart and pay with Stripe.**
- AC1: The client sends only the store, address and coupon code; all totals are computed server-side per spec §8.2 (the worked example in spec §8.3 is a unit test).
- AC2: Stock is reserved in the same transaction that creates the order; insufficient stock fails with error code `INSUFFICIENT_STOCK` and nothing is reserved.
- AC3: The Stripe session is created **after** the transaction, with idempotency key `checkout-order-{id}`, a single line item and `expires_at = now + 30 min`.
- AC4: If Stripe fails, stock and coupon are released, the order is `expired`, and the API returns `502 PAYMENT_PROVIDER_UNAVAILABLE`.
- AC5: The UI explains when a coupon drops the order below the free-shipping threshold.

**US-CHK-02 [P0] — As a shopper who double-clicks or uses two tabs, I want exactly one order.**
- AC1: Same cart (same `cart_hash`) with more than 5 min left → the existing `checkout_url` is returned.
- AC2: Changed cart → the old order's Stripe session is expired first, the old order becomes `expired` (`CUSTOMER_ABANDONED`), then a new order is created.
- AC3: Concurrent requests produce one pending order (unique index), proven by the concurrency script.

**US-CHK-03 [P0] — As a shopper, I want my order confirmed only when payment is really received.**
- AC1: The return page polls order status; the return URL never confirms an order.
- AC2: A verified `checkout.session.completed` with the correct amount commits stock, sets `confirmed/paid`, clears that store's cart rows for the ordered variants, and writes history.
- AC3: A duplicate webhook delivery changes nothing.

**US-CHK-04 [P0] — As a shopper, I want an unpaid order to end cleanly so that stock and coupons are not stuck.**
- AC1: Session expired, async payment failed, customer abandon and store suspension all end in `expired` with the reasons in spec §10.2, release stock and release the coupon.
- AC2: Abandoning an order whose session is already paid returns `409 ORDER_ALREADY_PAID` and the payment wins.

**US-CHK-05 [P0] — As a shopper whose payment arrived after my order expired, I want my money back automatically.**
- AC1: The order stays `expired`; payment goes `paid → refund_pending → refunded` (spec §10.5).
- AC2: An amount mismatch on a still-pending order cancels it with reason `AMOUNT_MISMATCH`, releases stock and refunds.
- AC3: Both cases raise one admin alert, even if the webhook is delivered several times.
- AC4: The coupon-reuse case in spec §20.2 passes: the second order is untouched and the first is refunded.

**US-ORD-01 [P0] — As a vendor, I want to manage my store's orders.**
- AC1: I can list, filter by status axes and open orders of my store only; another store's order returns `404`.
- AC2: I can move fulfillment `unfulfilled → processing → shipped → delivered`, only on `confirmed` orders.
- AC3: Every change writes history with actor and timestamp.

**US-ORD-02 [P0] — As an admin, I want to see every store's orders and their full timeline.**
- AC1: Read access to all orders, with status history and the causing webhook event linked.

**US-ORD-03 [P1] — As a customer, vendor or admin, I want to cancel a paid order that has not been fulfilled.**
- AC1: Allowed only when `payment_status = paid` and `fulfillment_status = unfulfilled`.
- AC2: In one transaction: `cancelled`, `refund_pending`, restock exactly once, history with the matching reason (`CUSTOMER_CANCELLED`, `VENDOR_CANCELLED`, `ADMIN_CANCELLED`).
- AC3: A queued job refunds the full amount on the platform account (idempotency key `refund-order-{id}`); the refund webhook sets `refunded` or `refund_failed` (+ admin alert). `refund_failed` is final: the admin repays the customer outside the platform and resolves the alert with a note (OQ-22).
- AC4: The coupon is not restored.
- AC5: The order's ledger gets exactly one `refund_debit`, written in the transaction of AC2 (US-STORE-05 AC3, OQ-21).
- AC6: A suspended vendor cannot cancel (US-STORE-04 AC3).

**US-ORD-04 [P1] — As a customer, I want an order history page.**
- AC1: Lists my orders across all stores, newest first, with store name, number (`CH-000123`), totals and all three statuses.

### 6.8 Coupons

**US-CPN-01 [P1] — As a vendor, I want to create coupons for my store.**
- AC1: Fixed (cents) or percentage (1–10000 bps); code stored upper-case and unique per store; optional min subtotal, date window, usage limit, active flag.
- AC2: A coupon from another store can never apply (composite FK).
- AC3: Dates are chosen in the time zone of the vendor's browser and stored in UTC. The whole end date counts. There is no maximum discount setting; a discount never exceeds the subtotal (OQ-30).

**US-CPN-02 [P1] — As a shopper, I want to use a coupon once.**
- AC1: A second paid or pending use by the same customer is rejected.
- AC2: If my order expires unpaid, I can use the coupon again; `used_count` goes back down.
- AC3: `used_count` never exceeds `usage_limit`, even under concurrency.

### 6.9 Featured products

**US-FEAT-01 [P1] — As a vendor, I want to nominate products for the home page; as an admin, I want to approve, reject or feature directly.**
- AC1: Flow `none → nominated → approved | rejected`; only `approved` appears on the home page.
- AC2: Moderation revalidates the `featured` tag.
- AC3: A store's own "Featured Products" landing section is chosen freely by the vendor and is unrelated to this flow.

### 6.10 Admin alerts

**US-ALERT-01 [P0, guess] — As an admin, I want an inbox of payment problems so that no paid customer is forgotten.**
- AC1: Alert types and triggers as in spec §4.5.
- AC2: At most one open alert per `(type, order_id)`; duplicate webhooks do not add rows.
- AC3: Alerts are raised after commit; messages never contain secrets, tokens or card data.
- AC4: I can resolve an alert with an optional note; resolved alerts stay for audit. The nav shows the open count.
- AC5: The demo admin cannot resolve (`403 DEMO_READ_ONLY`).

### 6.11 Newsletter

**US-NEWS-01 [P1] — As a shopper, I want to subscribe to a store's newsletter from its landing page.**
- AC1: Consent checkbox required; email validated, trimmed and lower-cased.
- AC2: The response is always `202` with the same body (new, duplicate or re-subscribe); a honeypot hit is silently accepted.
- AC3: Unsellable store returns `404 STORE_UNAVAILABLE`. Rate limits as spec §5.4.

**US-NEWS-02 [P1] — As a subscriber, I want to unsubscribe with one click from a link.**
- AC1: Signed URL; GET shows a confirmation, POST unsubscribes; tampered signature is rejected; unknown address still returns success.
- AC2: Unsubscribing also works for a suspended or deleted store. It is rate-limited to 20 per hour per IP (OQ-31).

**US-NEWS-03 [P1] — As a vendor, I want to list and export my subscribers.**
- AC1: Only my store's active subscribers; CSV includes an `unsubscribe_url` column; another store's list returns `404`.

### 6.12 Stats

**US-STAT-01 [P1] — As a vendor, I want basic store stats.**
- AC1: Revenue, orders by status, best sellers, low stock.
- AC2: Revenue counts confirmed orders, so a cancelled order never counts.

**US-STAT-02 [P1] — As an admin, I want platform stats.**
- AC1: Sales volume, top stores, and commission earned, labeled as **gross** (before Stripe processing fees, net of commission returned by refunds).
- AC2: Sales volume is the total of all paid orders with shipping and tax. Sales volume and commission leave out an order as soon as it is cancelled, even if its refund is still pending or failed (OQ-32). The page shows all time.

### 6.13 Demo mode

**US-DEMO-01 [P0] — As a reviewer, I want ready demo accounts.**
- AC1: The login page shows credentials for demo customer, vendor and admin; exactly one account per demo role.
- AC2: The demo store is sellable and checkout works with the Stripe test card `4242 4242 4242 4242`.

**US-DEMO-02 [P0] — As a reviewer using the demo admin, I want to see every action without breaking anything.**
- AC1: All buttons visible; every mutating admin request returns `403 DEMO_READ_ONLY`; the UI shows a toast and a persistent banner.
- AC2: The API hides names, emails and addresses of real people from the demo admin and the demo vendor, also in search and in the subscriber export. People from the seed data stay visible (OQ-23).

**US-DEMO-03 [P0] — As the platform owner, I want demo data reset nightly.**
- AC1: The reset follows spec §3.2 (pause workers, drop stale jobs, restore in one transaction, resume, revalidate).
- AC2: Demo vendor and customer cannot change email/password or delete the store.
- AC3: In production, no email is sent to demo accounts or seeded people.

### 6.14 Languages

**US-I18N-01 [P0] — As a visitor, I want the site in my language so that I can shop comfortably.**
- AC1: Every page exists under `/ar/...` and `/en/...`; `<html>` carries the matching `lang` and `dir` (`rtl` for Arabic).
- AC2: A path without a locale redirects to the visitor's saved choice, then their browser language (`Accept-Language`), then English.
- AC3: Every interface string (labels, buttons, empty states, toasts, banners, validation messages, page titles and descriptions) exists in both languages. A missing key fails CI.

**US-I18N-02 [P0] — As a visitor, I want to switch language on any page without losing my place.**
- AC1: The switcher keeps the same page and query (`/ar/s/kettle` ↔ `/en/s/kettle`) and keeps cart, login and checkout state.
- AC2: The choice is saved in a cookie and, for a logged-in user, in `users.locale`; it wins over the browser language next time.

**US-I18N-03 [P0] — As an Arabic reader, I want a real right-to-left layout, not a flipped English page.**
- AC1: Layout, navigation, forms, tables and directional icons mirror; logos, product images, prices and numbers do not (DESIGN.md, Arabic and Right-to-Left).
- AC2: Arabic text uses the Arabic fonts and line heights, with no letter-spacing.
- AC3: Store names, product names, search terms and other user text display in their own direction inside either language (no scrambled punctuation in mixed text).

**US-I18N-04 [P0] — As a shopper, I want prices and errors I can read in my language.**
- AC1: Prices are USD with Western digits (0–9) in both languages, formatted per locale; "excl. tax" is translated.
- AC2: The API returns stable error codes (FR-API-1); the frontend shows a translated message for every code, including `DEMO_READ_ONLY`, `INSUFFICIENT_STOCK`, `STORE_UNAVAILABLE`, `ORDER_ALREADY_PAID` and `PAYMENT_PROVIDER_UNAVAILABLE`. Laravel validation messages are shown in the request's language (`Accept-Language` forwarded by the BFF).
- AC3: Dates use the locale's format with the Gregorian calendar.

**US-I18N-05 [P0] — As a vendor, I want to run my store in Arabic or English.**
- AC1: The vendor and admin dashboards are fully translated and right-to-left in Arabic.
- AC2: Store names, product text, coupon descriptions and landing page sections accept Arabic, English or a mix, in one version per field, shown as written in both locales and in the right direction (OQ-16).
- AC3: Slugs stay Latin (`^[a-z0-9-]+$`); the UI suggests a Latin slug when the name is Arabic.
- AC4: Global category names show in the visitor's language: admins enter both an Arabic and an English name (OQ-18).

**US-I18N-06 [P1] — As a customer or vendor, I want emails in my language.**
- AC1: Order confirmation, cancellation/refund and store approval/rejection emails are sent in the recipient's language, right-to-left for Arabic.
- AC2: The recipient's language is `users.locale`, updated whenever a logged-in user uses or switches a locale; it defaults to the locale they registered in (OQ-17).
- AC3: A refunded order gets one email, sent when Stripe confirms the refund. If the refund fails, the customer gets one email saying that it is delayed (OQ-33).
- AC4: The password reset and confirmation code emails use the language of the page they were asked for on.

---

## 7. Functional requirements by module

Module names match the Laravel domains in spec §14.3. Each requirement is testable; "see spec" means the spec section is the detailed contract.

| Module | ID | Requirement | Pri | Spec |
|---|---|---|---|---|
| **Identity** | FR-ID-1 | BFF login, register, logout; httpOnly cookie; token never exposed to JS | P0 | §15.2 |
| | FR-ID-2 | Roles derived from data (`stores.owner_id`, `is_platform_admin`), no roles table | P0 | §2.1 |
| | FR-ID-3 | Demo flags and `demo_role`; demo restrictions middleware for vendor/customer; `BlockDemoMutations` for admin | P0 | §3.1, §3.3 |
| | FR-ID-4 | Password reset (30-minute, single-use link), optional email confirmation by code, profile changes with the current password, other sessions ended on a password change | P1 | OQ-26 |
| **Stores** | FR-ST-1 | Create store (one per user), pending on creation | P0 | §2.2 |
| | FR-ST-2 | Single `ChangeStoreStatus` action, the only code path that changes `stores.status`, always with a history row in the same transaction | P0 | §2.2.1 |
| | FR-ST-3 | `Store::canSell()` as the single sellability rule used by search, storefront, cart preview, checkout and newsletter | P0 | §2.2.1 |
| | FR-ST-4 | Suspended store behaviour and `EnsureStoreWritable` | P0 | §2.3 |
| | FR-ST-5 | Logo upload pipeline | P0 *(guess)* | §6.1.1 |
| | FR-ST-6 | Vendor ledger (sale credit, refund debit written at cancellation, payout debit, 7-day hold), vendor balance page, admin payouts that never exceed the available balance | P0 | FR-010, schema v6 |
| | FR-ST-7 | Delete a store without orders, payouts or ledger entries | P1 | OQ-24 |
| **StorePages** | FR-SP-1 | Render published sections via a frontend section registry | P0 | §5.2 |
| | FR-SP-2 | Draft editing, reorder, publish; eight section types; per-type Zod + Laravel validation; `schema_version` | P1 | §5.2 |
| | FR-SP-3 | Theme (color, font) | P1 | §5.2 |
| **Catalog** | FR-CA-1 | Product and variant CRUD; archive instead of delete | P0 | §5.3, §6 |
| | FR-CA-2 | Image upload and processing; custom `next/image` loader | P0 | §6.1 |
| | FR-CA-3 | Global categories, 2 levels, admin-managed | P0 | §4.3 |
| | FR-CA-4 | Global `pg_trgm` search; public availability endpoint | P0 | §4.1, §14.5 |
| | FR-CA-5 | Featured nomination and moderation | P1 | §4.2 |
| **Cart** | FR-CT-1 | Guest cart preview, merge rules, per-store DB cart | P0 | §7 |
| | FR-CT-2 | Cart cleared only on commit, only that store's ordered variants | P0 | §7.4 |
| **Checkout** | FR-CO-1 | Totals per spec §8.2, rounding once per order, snapshots on the order | P0 | §8 |
| | FR-CO-2 | One pending order per customer per store with `cart_hash` reuse/replace | P0 | §10.3 |
| | FR-CO-3 | Stripe call outside DB transactions; compensating release on failure | P0 | §10.3, §12.1 |
| **Inventory** | FR-IN-1 | Reserve/commit/release/restock/adjustment, concurrency-safe, exactly once | P0 | §9 |
| | FR-IN-2 | Stripe session expiry (30 min) is the primary release signal; any local safety net expires the session first | P0 | §9.4 |
| **Orders** | FR-OR-1 | Three-axis state machine enforced in app and DB; history with actor and reason | P0 | §10.1 |
| | FR-OR-2 | Unpaid endings → `expired` | P0 | §10.2 |
| | FR-OR-3 | Fulfillment updates by vendor | P0 | §10.1 |
| | FR-OR-4 | Cancellation after payment with full refund and the ledger refund debit in the same transaction | P1 | §10.4, OQ-21 |
| | FR-OR-5 | Auto-refund path (`AMOUNT_MISMATCH`, `ORDER_NOT_PAYABLE`) | P0 | §10.5 |
| **Payments** | FR-PA-1 | Webhook endpoint(s) with signature verification, idempotent event log, outcome tracking, live-mode rejection | P0 | §12.2 |
| | FR-PA-2 | Refund job (`refund-order-{id}`, full refund on the platform account) and refund webhooks | P0 (job) | §10.4, §10.5 |
| **Coupons** | FR-CP-1 | Per-store coupons, once per customer, release on expiry only | P1 | §11 |
| **Newsletter** | FR-NL-1 | Subscribe, signed unsubscribe, vendor list and CSV export; never sends email | P1 | §5.4 |
| **Alerts** | FR-AL-1 | Deduplicated alert inbox, raised after commit, resolvable | P0 *(guess)* | §4.5 |
| **Reporting** | FR-RE-1 | Vendor stats and platform stats (gross commission label) | P1 | §4.4, §5.3 |
| **Platform (web)** | FR-WEB-1 | Route groups `(platform)`, `s/[store]`, `(account)`, `vendor/`, `admin/`, all under a `[locale]` segment (`/ar`, `/en`) | P0 | §14.4 |
| | FR-WEB-2 | `/api/revalidate` with bearer secret; debounced `RevalidateStorefront` job. Tags are locale-independent, so one revalidation refreshes both `/ar` and `/en` pages | P0 | §14.5 |
| **Languages** | FR-I18N-1 | Locale routing and detection (saved choice → `Accept-Language` → English); language switcher that keeps the page | P0 | PRD §6.14 |
| | FR-I18N-2 | Translation files for Arabic and English with identical keys, checked in CI; no hard-coded interface text | P0 | PRD §6.14 |
| | FR-I18N-3 | Right-to-left layout for Arabic through logical CSS properties; Arabic fonts self-hosted | P0 | DESIGN.md |
| | FR-I18N-4 | Translated messages for every API error code; Laravel validation messages in the request's language | P0 | FR-API-1 |
| | FR-I18N-5 | Search matches Arabic text: `pg_trgm` on normalized text, with alef forms (أ إ آ → ا), taa marbuta (ة → ه), alef maqsura (ى → ي) and diacritics normalized on both the stored text and the query | P0 | §4.1, OQ-19 |
| | FR-I18N-6 | Emails rendered in the recipient's language (`users.locale`) | P1 | §16.4, OQ-17 |
| **Email** | FR-EM-1 | Order confirmation, refund, delayed refund, store approval/rejection, password reset, confirmation code | P1 | §16.4, OQ-33 |
| **Demo** | FR-DM-1 | Nightly reset job | P0 | §3.2 |
| | FR-DM-2 | Real people's details hidden from the demo admin and demo vendor by the API | P0 | OQ-23 |
| **API contract** | FR-API-1 | OpenAPI via Scramble; generated TS types; unified error format with stable codes (`DEMO_READ_ONLY`, `INSUFFICIENT_STOCK`, `STORE_UNAVAILABLE`, `ORDER_ALREADY_PAID`, `PAYMENT_PROVIDER_UNAVAILABLE`, …) | P0 | §14.1, §23 #4 |

---

## 8. Non-functional requirements

### 8.1 Security

Spec §19 is the binding security baseline. The PRD-level requirements are:

| ID | Requirement | Spec |
|---|---|---|
| NFR-SEC-1 | Prices and totals are computed only on the server; the client sends IDs and quantities | §8.2, §19 |
| NFR-SEC-2 | The auth token lives only in an httpOnly cookie on the web origin; the BFF rejects cross-origin mutations and path traversal | §15.2 |
| NFR-SEC-3 | Laravel trusts `X-Client-IP` only with a valid `X-BFF-Secret`; authenticated limits are per user | §15.2 |
| NFR-SEC-4 | Verified webhooks are the only source of payment truth; live-mode events are rejected by a DB CHECK | §12.2 |
| NFR-SEC-5 | Idempotency keys on every Stripe write; no Stripe calls inside DB transactions | §10.3, §12.1 |
| NFR-SEC-6 | Uploads: content-based MIME, size caps, re-encode, EXIF strip, random keys, public bucket for public assets only | §6.1 |
| NFR-SEC-7 | Page builder never renders arbitrary HTML; props validated per type on both ends | §5.2 |
| NFR-SEC-8 | No open redirects; relative paths only | §7.1 |
| NFR-SEC-9 | Rate limits on auth, cart preview, availability, checkout, store registration/resubmission, search, newsletter, sandbox (P2) | §19 |
| NFR-SEC-10 | No secrets in repo or client bundle; Stripe restricted keys; logs never contain tokens, secrets or payment data | §16.3, §19 |
| NFR-SEC-11 | Newsletter: no email enumeration (always `202`), signed unsubscribe, lists visible only to the owning vendor | §5.4 |

### 8.2 Tenant isolation

| ID | Requirement | Spec |
|---|---|---|
| NFR-TEN-1 | Composite FKs on `(store_id, id)` make cross-store order items, variants and coupons impossible at the database level | §13.1 |
| NFR-TEN-2 | Vendor endpoints resolve the store **from the authenticated user, never from request input** | §14.3 |
| NFR-TEN-3 | Cross-store access returns `404` (not `403`) so existence is not leaked | §19 |
| NFR-TEN-4 | IDOR tests cover products, orders, coupons, subscribers, alerts and ledger entries for vendor A vs vendor B | §20.2 |
| NFR-TEN-5 | Publishing or changing one store revalidates only that store's tags | §5.2, §14.5 |

### 8.3 Data integrity and consistency

| ID | Requirement | Spec |
|---|---|---|
| NFR-DATA-1 | No oversell: `reserved ≤ on_hand` holds at all times, including under 20 concurrent checkouts against stock 5 | §9.1, §20.3 |
| NFR-DATA-2 | Reserve, release, commit and restock happen exactly once per order and variant | §9.1 |
| NFR-DATA-3 | Order status machine enforced by enum and DB trigger; illegal transitions fail with `check_violation` | §10.1, §10.5 |
| NFR-DATA-4 | Money stored as integer cents, USD only; total equation enforced by CHECK | §8.1, §8.2 |
| NFR-DATA-5 | Past orders never change when products, prices, addresses or coupons change (snapshots) | §10.1 |
| NFR-DATA-6 | Side effects (alerts, revalidation, refunds, file deletes) run after commit | §4.5, §6.1.1, §14.5 |
| NFR-DATA-7 | The vendor ledger is append-only: one entry per (order, type) and per payout; pending + available = sale credits − refund debits − payouts; no payout exceeds the available balance; the available balance may go negative after a refund (OQ-15) | FR-010, SC-013 |

### 8.4 Performance and caching (ISR)

The spec defines the caching model but not numeric targets. The targets below are **proposed** for review (see OQ-12).

| ID | Requirement | Source |
|---|---|---|
| NFR-PERF-1 | Store landing and product pages are ISR with tags `store:{id}`, `product:{id}`; home uses `featured`, `store-directory`; hourly time-based fallback | spec §14.5 |
| NFR-PERF-2 | Stock is never cached in ISR pages; availability is fetched client-side | spec §14.5 |
| NFR-PERF-3 | Revalidation is triggered by domain events after commit, debounced per store for 10 s | spec §14.5 |
| NFR-PERF-4 | Search and authenticated pages are dynamic | spec §14.5 |
| NFR-PERF-5 | Images served from R2 in pre-generated sizes via a custom loader (no Vercel image optimization) | spec §6.1 |
| NFR-PERF-6 | *Proposed:* a vendor change is visible on the public page within 60 s of commit (10 s debounce + job + revalidate) | PRD |
| NFR-PERF-7 | *Proposed:* p95 API latency under 300 ms for catalog reads and cart preview, under 800 ms for checkout creation excluding the Stripe call, measured on the VPS | PRD |
| NFR-PERF-8 | *Proposed:* Lighthouse performance ≥ 90 on a cached store page and product page (mobile) | PRD |
| NFR-PERF-9 | Lists are paginated; queries use the indexes in schema v6 (no unindexed scans on orders, products, alerts or ledger entries) | schema v6 |

### 8.5 Reliability and operations

| ID | Requirement | Spec |
|---|---|---|
| NFR-OPS-1 | Webhook handlers never enter a retry loop on state mismatch; mismatches are stored as `ignored` | §12.2 |
| NFR-OPS-2 | A failed webhook after final retry raises an admin alert | §4.5 |
| NFR-OPS-3 | Daily `pg_dump`; backup and restore steps in the README | §16.3 |
| NFR-OPS-4 | API only over HTTPS (Caddy + sslip.io); PostgreSQL never exposed publicly | §16.2, §16.3 |
| NFR-OPS-5 | Separate dev and prod config; `.env.example` with placeholders only | §16.3 |
| NFR-OPS-6 | CI runs lint, type checks and tests per app with path filters | §14.1, §22 |

### 8.6 Usability and accessibility

- Every blocked action explains itself: demo toast, suspended banner, merge adjustments, "store unavailable", coupon below free-shipping notice.
- Prices always say "excl. tax" until checkout.
- *Proposed:* WCAG 2.1 AA for core flows (keyboard navigation, labels, contrast checked against the vendor's theme color).
- Arabic copy is written for Arabic readers in plain Modern Standard Arabic, not translated word for word, and is reviewed by a native speaker before launch.
- Text in the other script is marked up so screen readers announce it in the right language (`lang` on whole phrases, `<bdi>` or `dir="auto"` on user text).

### 8.7 Compatibility

- Arabic and English (decided 2026-12-10, replacing English only). Arabic is right-to-left; URLs carry the locale (`/ar`, `/en`). All interface text ships in both languages; vendor-entered content has one version and appears as written in both locales (OQ-16). See §6.14 and FR-I18N-*.
- One currency (USD) and Western digits in both languages.
- Latest two versions of Chrome, Firefox, Safari and Edge; responsive down to 360 px width (*proposed*).
- PostgreSQL 15+ required (schema uses `NULLS NOT DISTINCT` and `ON DELETE SET NULL (col)`).

---

## 9. Success metrics

CommerceHub is a portfolio product in Stripe test mode, so success is measured by correctness and demo quality, not revenue. Each metric has a measurement method.

### 9.1 Launch criteria (must all be true; from spec §22)

| # | Criterion | Measured by |
|---|---|---|
| L1 | Guest → login → merge → checkout works with demo data and a test card | Playwright journey test, green in CI |
| L2 | Search shows store names | Playwright |
| L3 | New vendor registers, is approved and sells; the sale appears in their balance | Playwright |
| L4 | Vendor customizes and publishes a landing page | Playwright |
| L5 | Totals verified against Stripe amount | Integration tests + webhook amount check |
| L6 | No oversell; one pending order per user per store | Concurrency script results in the case study |
| L7 | Webhooks verified and idempotent; stock restored exactly once; every unpaid order ends `expired` and releases its coupon | Pest integration tests |
| L8 | Cross-store access impossible | IDOR tests + DB constraint tests |
| L9 | Demo accounts work, demo admin is read-only, nightly reset runs | Scheduler log + Playwright |
| L10 | Docs available: OpenAPI, ADRs, ERD, setup, demo guide | Repo review |
| L11 | Deployed on Vercel + VPS over HTTPS, no secrets committed | Secret scan in CI |
| L12 | The customer, vendor and admin journeys work in Arabic (right-to-left) and English | Playwright journeys run in both `/en` and `/ar`; translation parity check green in CI |

### 9.2 Quality metrics

| Metric | Target |
|---|---|
| Concurrency script: successful orders when 20 clients race for stock 5 | Exactly 5, every run |
| Concurrency script: pending orders when one user races in one store | Exactly 1, every run |
| Duplicate webhook deliveries that change state | 0 |
| Paid orders left without `confirmed` or a refund in progress | 0 |
| Open `refund_failed` alerts older than 24 h in the demo | 0 |
| Stores whose balance breaks the ledger invariant (NFR-DATA-7) | 0 |
| Business-rule coverage: every rule in spec §20.1–§20.2 has at least one test | 100% of listed rules |
| CI on `main` | Green |
| Interface strings missing from either language | 0 |
| API error codes without a translated message in both languages | 0 |

### 9.3 Demo and portfolio metrics (*proposed*)

| Metric | Target |
|---|---|
| Time for a first-time reviewer to complete a demo purchase | Under 3 minutes |
| Time to reach each role from the login page | Under 30 s each |
| Nightly reset success | 100% of nights over a 2-week observation |
| Uptime of the public demo (VPS + Vercel) | ≥ 99% per month |

---

## 10. Dependencies

| Dependency | Used for | Notes / constraints |
|---|---|---|
| **Stripe (test mode)** | Checkout, refunds and webhooks on one platform account | No Connect and no vendor onboarding (OQ-10). One webhook endpoint with snapshot events (schema v6) |
| **Vercel** | Next.js hosting | `*.vercel.app` with no custom domain drives path-based store URLs and the BFF (spec §5.1, §15.1) |
| **VPS** (Docker Compose) | Laravel API, queue, scheduler, PostgreSQL, Redis, Caddy | Single host, single region |
| **sslip.io + Let's Encrypt (Caddy)** | HTTPS without a domain | Third-party DNS service; see R6 |
| **Cloudflare R2** (public bucket) | Product images and logos | `r2.dev` URLs are rate-limited; accepted and documented in an ADR (spec §6.1) |
| **Resend** (free tier) / Mailpit locally | Transactional email | Free-tier sending limits |
| **PostgreSQL 15+** | Primary database | `pg_trgm` extension required |
| **Redis** | Queues, scheduler, cache | |
| **Laravel** (PHP 8.3+), Intervention Image, Scramble, Pest | Backend | Laravel skeleton already in `backend/` |
| **Next.js** (App Router), TypeScript, Tailwind, TanStack Query, react-hook-form, Zod, `openapi-typescript`, Playwright | Frontend | |
| **GitHub Actions** | CI/CD | API deploy to VPS over SSH |
| **Google Fonts via `next/font`** | Latin and Arabic typefaces (Anybody, Familjen Grotesk, Lalezar, Readex Pro, store faces) | Downloaded at build time and self-hosted; no runtime request to Google |
| **Stripe Checkout locale** | Checkout page language | Whether Stripe's hosted page offers Arabic is not yet checked (OQ-20) |

Internal dependencies (sequence matters):
- Schema v6 → migrations → every backend module.
- Stripe test account and webhook endpoint → checkout, webhooks, vendor ledger.
- API contract and error format (spec §23 #4) → frontend work and typed client.
- Refund job (needed by the P0 auto-refund path) → P1 cancellation feature.
- Error-code catalogue (FR-API-1) → translated error messages (FR-I18N-4).

---

## 11. Risks and mitigations

| # | Risk | Likelihood | Impact | Mitigation |
|---|---|---|---|---|
| R1 | The ledger drifts from payments (a sale credited twice, a refund not debited) | Low | High | Unique index on (order, type); balance invariant test (NFR-DATA-7); duplicate-webhook tests cover ledger writes |
| R2 | A refund after the order's credit was paid out leaves a store with a negative balance | Medium | Medium | Allowed by design (OQ-15): later credits net it off, no payout until the balance is positive, and the vendor sees the amount owed. The platform carries the money until then |
| R3 | Scope creep pushes past 22–28 days | High | Medium | Strict P0/P1/P2 cuts (spec §21); newsletter and stats are the first P1 cuts after P2 |
| R4 | Race conditions in checkout, webhooks or abandon | Medium | High | DB-level guards (partial unique indexes, CHECKs, trigger), Stripe-first expiry, concurrency script in CI or before release |
| R5 | Shared demo accounts collide when several reviewers use them at once | Medium | Low–Medium | Nightly reset; read-only admin; P2 sandbox solves it fully |
| R6 | sslip.io or `r2.dev` outage or rate limit makes the demo look broken | Low | Medium | Documented as accepted; moving to a custom domain is config-only (spec §16.1) |
| R7 | Stale ISR page shows an old price or a suspended store | Medium | Low | Checkout is server-authoritative; tag revalidation after commit; hourly fallback |
| R8 | Late payments, amount mismatches or failed refunds leave a paid customer stranded | Low | High | Unified auto-refund path, DB-enforced state machine, deduplicated alerts, coupon-reuse regression test (spec §10.5, §20.2) |
| R9 | Spec, schema and migrations drift apart again | Medium | Medium | Schema v6 is the source of truth; migrations generated from it; DoD requires schema matching migrations |
| R10 | Newsletter collection raises privacy/consent questions | Low | Low | Explicit consent, signed unsubscribe, no sending, vendor-only access; scope confirmed (OQ-1) |
| R11 | Local repo setup diverges from the spec (see OQ-13) | Medium | Medium | Decide layout and DB engine before Phase 0 migrations |
| R12 | Arabic lags behind English: missing strings, layouts that break right-to-left, untranslated errors | High | Medium | Arabic from Phase 0; CI parity check; lint rule against left/right spacing; every Playwright journey in both locales |
| R13 | Machine-like or wrong Arabic copy makes the product look unfinished | Medium | Medium | Shared vocabulary table in DESIGN.md; native-speaker review before launch |
| R14 | Mixed Arabic and English text (store names, search terms) displays scrambled | Medium | Low | Isolate user text with `<bdi>` / `dir="auto"`; test data with mixed-script store names |
| R15 | Arabic doubles copy and QA work and threatens the 22–28 day estimate | Medium | Medium | Short interface copy; translations written with each feature, not batched; cut rule unchanged (P2 first) |

---

## 12. Open questions

Items 1–9 come from spec §17.3 and are already written into the spec as defaults so work is not blocked. They need ahmed's confirmation. Items 10–15 were found while writing this PRD; items 16–20 come from the Arabic decision. Items 21–35 came up while designing the screens; all are closed.

| # | Question | Current default | Alternatives | Affects |
|---|---|---|---|---|
| OQ-1 | Newsletter scope (spec §17.3 #10) | **Closed 2026-12-10:** collect emails + vendor CSV export; CommerceHub never sends to subscribers | (a) vendor-sent campaigns from CommerceHub (adds bulk email, bounces, deliverability); (b) drop newsletter from the MVP (Newsletter CTA section removed or hidden) | US-NEWS-*, FR-NL-1, spec §5.4, §16.4 |
| OQ-2 | Newsletter opt-in (§17.3 #11) | Single opt-in with consent checkbox | Double opt-in (needs `confirmed_at` column, schema v6) | §5.4, §13.4 |
| OQ-3 | Newsletter priority (§17.3 #12) | **Closed 2026-12-10:** P1, ships with the builder | — | §18.2 |
| OQ-4 | `store_status_history` priority (§17.3 #13) | P0 | P1 | §2.2.1 |
| OQ-5 | `admin_alerts` priority and admin email (§17.3 #14) | P0; email P2 | P1; email P1 | §4.5 |
| OQ-6 | Store logo limits (§17.3 #15) | 2 MB, WebP 128 and 512 px, no crop; P0 | Other limits or P1 | §6.1.1 |
| OQ-7 | Data-model source of truth (§17.3 #16) | `CommerceHub-schema-v6.sql` (ERD-v4.csv is not in the project files) | Recover or regenerate the ERD | §13, §23 #2 |
| OQ-8 | Admin access to newsletter lists (§17.3 #17) | Counts only | Full lists | §5.4 |
| OQ-9 | Rate-limit numbers (§17.3 #18) | Resubmit 3 / 24 h; newsletter 5/min + 20/h per IP; sandbox 3/h per IP | Other values | §2.2.1, §5.4, §3.4 |
| OQ-10 | Stripe prerequisites (§17.2 #7, #9) | **Closed 2026-12-09:** no Stripe Connect. All payments go to one platform test-mode account; vendor balances are a ledger with admin-recorded payouts; schema v6 replaces v5 (see note at the top) | — | §12 |
| OQ-11 | Spec §20.1 still lists "order state machine (including `cancelled` only from `confirmed`)", but since v5 `pending_payment → cancelled` is allowed for `AMOUNT_MISMATCH` (§10.1). Update the test bullet? | Treat §10.1 and schema v5 as correct | — | §20.1 |
| OQ-12 | The spec has no numeric performance or uptime targets. Accept the proposed targets in §8.4 and §9.3? | Proposed in this PRD | Different numbers, or none | §8.4, §9.3 |
| OQ-13 | The local repo (`backend/`, `Frontend/`, root `Makefile`, `compose.yaml`) differs from the spec's monorepo layout (`apps/api`, `apps/web`, `infra/`, spec §14.2), and the `Makefile` has a `mysql` target while the spec requires PostgreSQL. Which layout and DB should Phase 0 use? | Spec: monorepo + PostgreSQL 15+ | Keep current folders and update spec §14.2 | §14.2, Phase 0 |
| OQ-14 | Auto-refund (P0) depends on the refund job, which the spec lists with cancellation under P1. Confirm the refund job and refund webhooks are P0 and only the cancel UI is P1 | As stated in §4.2 note | — | §18.1, §18.2 |
| OQ-15 | A refund debit on an order whose credit was already paid out takes the store's balance below zero. Allowed? | **Closed 2026-12-10:** yes. The available balance may go negative; the refund debit becomes available at the later of the refund time (since OQ-21: the cancellation time) and its credit's `available_at`, later credits net it off, and no payout is possible until the balance is positive again | — | US-STORE-05, US-STORE-07, FR-ST-6, R2 |
| OQ-16 | Can vendors enter store and product content in both languages? | **Closed 2026-12-10:** no. One version per field, in the language the vendor writes, shown as written in both locales | Optional second language per field (adds `_ar`/`_en` columns or a translations table, schema change) | US-I18N-05, builder, schema v6 |
| OQ-17 | Which language are emails sent in? | **Closed 2026-12-10:** the language the user last used, stored as `users.locale` (`ar`/`en`; schema change) | Always English; or both languages in one email | US-I18N-06, FR-I18N-6, §16.4 |
| OQ-18 | Global category names in both languages? | **Closed 2026-12-10:** yes. Admins enter an Arabic and an English name (`name_ar`, `name_en`, both required; schema change) | One name only | US-I18N-05, US-CAT-04, §4.3 |
| OQ-19 | Arabic search quality | **Closed 2026-12-10:** `pg_trgm` on normalized text (alef forms, taa marbuta, alef maqsura, diacritics) | Full-text search with an Arabic dictionary; or no normalization | FR-I18N-5, FR-CA-4 |
| OQ-20 | Does Stripe Checkout offer Arabic? | Pass the locale; if Arabic is not offered, the hosted page shows English and our pages before and after it stay Arabic | — | US-CHK-01, §12.1 |
| OQ-21 | When is the seller's share taken back? | **Closed 2026-12-12:** when a paid order is **cancelled**, in the same transaction, also if the customer's refund fails later. The stock is already back and the seller has earned nothing, so waiting could pay out money that belongs to the customer. This replaces "refund time" in OQ-15 | When the refund succeeds | US-STORE-05, US-ORD-03, FR-010 |
| OQ-22 | What happens to an order whose refund failed, after the admin fixes it? | **Closed 2026-12-12:** it stays `refund_failed`. The resolved alert with its note is the record | A new status for manual refunds (schema change) | US-ORD-03, US-ALERT-01 |
| OQ-23 | Do the demo accounts show real people's details? | **Closed 2026-12-12:** no. The API shows a hidden name as `O••• K•••`, a hidden email as `o•••@•••`, and only the city and country of an address. People from the seed data stay visible | Show everything; or delete real orders nightly | US-DEMO-02, FR-DM-2 |
| OQ-24 | Can a vendor delete their store? | **Closed 2026-12-12:** yes, if it has no orders, payouts or ledger entries. The database already blocks the rest | Never; or close a store with history | US-STORE-08, FR-ST-7 |
| OQ-25 | Store details: limits, changes and reviews | **Closed 2026-12-12:** name up to 20 characters (DESIGN.md), description required, web address fixed, no new review after an edit, approval refused if the store changed meanwhile, reason required for a suspension | A new review after each change | US-STORE-01 to US-STORE-04 |
| OQ-26 | Password reset, email confirmation and account changes | **Closed 2026-12-12:** both are in scope, because their pages exist. Reset link 30 minutes, code 15 minutes, confirming optional, other devices signed out after a password change | Require a confirmed email before buying | US-AUTH-01, US-AUTH-04, US-AUTH-05, FR-ID-4 |
| OQ-27 | Which landing page sections exist? | **Closed 2026-12-12:** the seven of the spec and All Products. Without it, shoppers cannot see everything a store sells. A plain text section is Text + Image without a photo | Only the seven; or a separate text section | US-PAGE-01, FR-SP-2 |
| OQ-28 | Product limits | **Closed 2026-12-12:** 8 photos, 3 kinds of options, 50 variants. A photo is recommended, not required | Other limits | US-CAT-01, US-CAT-02 |
| OQ-29 | Categories: deleting, and where a tile leads | **Closed 2026-12-12:** unused ones can be deleted and used ones hidden. A tile filters the products on the store's page; there is no category page inside a store | A category page per store | US-CAT-04, US-PAGE-01 |
| OQ-30 | How are coupon dates counted? | **Closed 2026-12-12:** in the time zone of the vendor's browser, with the whole end date. No maximum discount | UTC dates; a time zone per store (schema change) | US-CPN-01 |
| OQ-31 | Does unsubscribing work for a suspended or deleted store? | **Closed 2026-12-12:** yes, always | Show the store as unavailable | US-NEWS-02 |
| OQ-32 | What do sales volume and commission count? | **Closed 2026-12-12:** paid orders, without cancelled ones whatever their refund status. Sales volume includes shipping and tax | Leave out only refunded orders | US-STAT-01, US-STAT-02 |
| OQ-33 | How many emails does a cancelled order send? | **Closed 2026-12-12:** one, when the refund is confirmed, or one saying it is delayed when it fails. None for a suspension or reactivation | One at cancellation and one at the refund | US-I18N-06, FR-EM-1 |
| OQ-34 | Payouts: who reads the note, and can a suspended store be paid? | **Closed 2026-12-12:** the vendor reads the note. A suspended store can be paid out | An admin-only note; payouts blocked while suspended | US-STORE-04, US-STORE-07 |
| OQ-35 | The footer link "How it's built" and the admin users list | **Closed 2026-12-12:** the link opens the public case study and stays hidden until that is public. The users list stays, read-only | A page inside the site; no users list | §3.4, spec §4.4 |

---

## 13. Glossary

| Term | Meaning |
|---|---|
| **Store** | One seller's shop; one per user; has a storefront, landing page and vendor dashboard |
| **Sellable store** | `status = active` (`Store::canSell()`, schema v6) |
| **BFF** | Backend-for-frontend: Next.js route handlers that hold the auth cookie and proxy to Laravel |
| **Vendor ledger** | Append-only money movements per store: `sale_credit` (order total minus platform fee), `refund_debit`, `payout_debit` |
| **Pending / available balance** | Ledger total whose `available_at` is still in the future (hold period, 7 days) / already passed |
| **Payout** | An admin's record that money was paid to a vendor outside the platform; never more than the available balance |
| **Reservation** | Stock held for a pending order (`reserved`), committed on payment or released on expiry |
| **Expired order** | Ended without an accepted payment; terminal. A late payment is refunded but the order stays `expired` |
| **Cancelled order** | Cancelled after payment, or a pending order rejected for amount mismatch; terminal |
| **ISR** | Incremental Static Regeneration: cached pages in Next.js refreshed by tag |
| **IDOR** | Insecure direct object reference: accessing another tenant's record by ID |
| **Demo read-only** | Demo admin's mutating requests return `403 DEMO_READ_ONLY` |
| **Locale** | The interface language, `ar` or `en`; the first segment of every page URL |
| **RTL** | Right-to-left; Arabic pages set `dir="rtl"` and mirror their layout |
| **Logical properties** | CSS that says start/end instead of left/right, so one layout serves both directions |

---

## 14. Document history

| Version | Date | Change |
|---|---|---|
| Draft v1 | 2026-12-09 | First PRD, written from spec v3 (late-payment fix merged) and schema v5 |
| Draft v2 | 2026-12-10 | Replaced Stripe Connect with the vendor ledger and recorded payouts throughout (OQ-10, schema v6); added US-STORE-07, NFR-DATA-7; added and closed OQ-15 (negative balance allowed); closed OQ-1 and OQ-3 (newsletter: collect and export only, P1); English only, left-to-right |
| Draft v3 | 2026-12-10 | Arabic and English interface, right-to-left for Arabic, locale in every URL (replaces English only): added G6, E8, the Languages P0 row, journey §5.4, US-I18N-01 to 06, FR-I18N-1 to 6, L12, R12 to R15 and OQ-16 to OQ-20; closed OQ-16 to OQ-19 with their defaults (schema changes: `users.locale`, bilingual category names) |
| Draft v4 | 2026-12-12 | Answered the questions raised by the screen designs: added and closed OQ-21 to OQ-35; added US-AUTH-04, US-AUTH-05, US-STORE-08, FR-ID-4, FR-ST-7 and FR-DM-2; the seller's share is now taken back at cancellation (US-STORE-05 AC3, US-ORD-03 AC5); eighth landing page section, All Products |
