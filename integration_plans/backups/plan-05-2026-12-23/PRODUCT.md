# Product

<!-- impeccable:product-schema 1 -->

## Platform

web

## Users

- **Shoppers** (primary for the platform home page): anyone with a platform account. They search across many independent stores, need to see which store sells each product, and check out one store at a time.
- **Vendors**: one store per user, no staff. They run a storefront with their own primary color, font and logo, manage products and stock, fulfil orders, and track their balance: pending (in the 7-day hold), available, and the ledger of sales, refunds and payouts.
- **Platform admin**: reviews new stores, moderates featured products, works an inbox of payment problems, and records vendor payouts.
- **Portfolio reviewers**: recruiters and engineers trying all three roles through demo accounts. Served by the footer, the login page and the docs, not by the home page hero.

## Product Purpose

CommerceHub is a multi-store marketplace on the Shopify model, built as portfolio project 1 of 3. It must work as a real, demo-able product and prove engineering skills: transactional consistency, database-level tenant isolation, a vendor payout ledger, idempotent webhooks, secure cross-domain auth and a schema-validated page builder (see `docs/CommerceHub-PRD.md`).

## Positioning

One account buys from many independent stores, but every cart and order belongs to exactly one store: no unified cross-store checkout and no order splitting. Each store keeps its own identity (color, font, logo, landing page) on a shared platform.

## Operating Context

- The guest cart holds only variant IDs and quantities. Prices come from the server, grouped by store.
- Prices display "excl. tax" until checkout.
- Stripe runs in test mode only. Payments go to one platform account, and each store's share is held 7 days in a ledger before an admin records the payout.
- Demo data resets nightly. Demo accounts are listed on the login page.

## Capabilities and Constraints

- Stack: Next.js (App Router) + TypeScript + Tailwind CSS 4, with a Laravel API. The UI component library is shadcn/ui (decided 2026-12-10).
- Two languages: Arabic and English (decided 2026-12-10, replacing English only). Arabic pages are right-to-left; every URL carries its locale (`/ar/...`, `/en/...`). All interface text exists in both languages. Store and product content (names, descriptions, landing pages) has one version, in the language the vendor writes, and appears as written in both locales. Category names, set by admins, exist in both languages. Emails go out in the user's last-used language. USD only.
- Path-based store URLs: `/s/{store-slug}`.
- Vendor balance screen: pending and available balance plus ledger entries. Admin payouts screen: record a payout (never above the available balance) and list payouts. Payouts are records only; no money moves through the UI (spec FR-010, confirmed 2026-12-10). A refund after a payout can make the available balance negative; the vendor sees it as an amount owed, later sales net it off, and no payout is possible until it is positive (PRD OQ-15, confirmed 2026-12-10).
- Newsletter is P1 and ships with the page builder (confirmed 2026-12-10, closes OQ-1 and OQ-3): the Newsletter CTA landing section collects emails with consent, and vendors list and export their own subscribers as CSV. The platform never sends newsletters.
- Search results include only active products from stores that can sell, and every product card shows its store name.
- The home page shows featured products (admin-approved nominations) and a directory of sellable stores, with a logo or the store's initials.
- Platform look: **Stall sign** (cobalt + marigold, Bricolage Grotesque), chosen 2026-12-10 over Ledger and Quiet shelf. Reference build: `docs/design/home-page-example.html`. The visual system is recorded in `frontend/DESIGN.md`.
- Light theme only for now. No dark theme is planned.

## Brand Commitments

- Name: CommerceHub.
- Each store's primary color is its own (`#RRGGBB`). The platform look must not fight arbitrary store colors.

## Evidence on Hand

- No real stores, products, logos or customers exist yet. All store and product content in design examples is synthetic demo data and must not be presented as real.
- No testimonials, metrics or press.

## Product Principles

1. Always show which store sells a product.
2. Never surprise with money: totals are computed on the server, tax status is labeled, and each store checks out separately.
3. Stores carry the identity, and the platform carries the trust.
4. Every blocked action explains itself.

## Accessibility & Inclusion

WCAG 2.1 AA for core flows, including contrast checked against each store's theme color. Responsive down to 360 px.
