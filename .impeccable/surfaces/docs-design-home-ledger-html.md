---
version: 1
slug: "docs-design-home-ledger-html"
primary_target: "docs/design/home-ledger.html"
related_targets: []
---

# Surface: platform home page, Ledger direction

Scope: `docs/design/home-ledger.html`, a static example of the CommerceHub platform home page, one of three candidate looks. Mode: Persuade. Audience: shoppers first. Reviewer material stays in the footer. Sections match `docs/design/home-page-example.html`: hero with search, featured, stores, categories, how checkout works, sell band, footer, cart sheet. Content is synthetic demo data. Target: WCAG 2.1 AA.

## Direction contract

THESIS: The marketplace as a clear statement: every product is a line with its store, price and tax status, so trust is legible. Refuses the category default of a lifestyle hero over a row of identical product cards.

OWN-WORLD: White paper (#FFFFFF), navy ink (#15233B), one blue (#1E40AF), slate (#56627A), rule grey (#D5DBE5), statement tint (#F3F6FB). Public Sans throughout with tabular numerals. Hairline rules and right-aligned figures. The store directory and categories are ruled rows, not cards. 8px radius on controls only.

STORY: Shoppers see that one account buys from many stores, that each store checks out separately, and what they'll pay before tax. They search, add to cart and open the cart. Sellers see a real payout line: sale, 5% fee, balance, 7-day hold.

FIRST VIEWPORT: On the left, a large navy headline and a working search, with quick terms under it. On the right, a "Your cart, by store" statement panel: lines grouped per store, a per-store subtotal and a per-store checkout button. It is the live cart, and it updates when products are added below. Search is the primary action.

FORM: Pinned by the user. seed: none (pinned): "Platform look: Ledger (calm, navy, Public Sans)", with "Component library: shadcn/ui (Radix + Tailwind)". The user's answer also pins the first surface: "Same sections (Recommended): Hero + search, featured, stores, categories, how checkout works, sell band, footer, cart sheet. Only the look changes."

FINISH: unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance

Signature interaction: adding a product writes a new line into the hero statement, which highlights briefly, and the store subtotal updates.
