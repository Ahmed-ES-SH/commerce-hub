---
version: 1
slug: "docs-design-home-quiet-shelf-html"
primary_target: "docs/design/home-quiet-shelf.html"
related_targets: []
---

# Surface: platform home page, Quiet shelf direction

Scope: `docs/design/home-quiet-shelf.html`, a static example of the CommerceHub platform home page, one of three candidate looks. Mode: Persuade. Audience: shoppers first. Reviewer material stays in the footer. Sections match `docs/design/home-page-example.html`: hero with search, featured, stores, categories, how checkout works, sell band, footer, cart sheet. Content is synthetic demo data. Target: WCAG 2.1 AA.

## Direction contract

THESIS: The platform is the shelving and the stores are the goods. Color appears only where a store is. Refuses the category default of a branded platform accent that competes with every store.

OWN-WORLD: Warm grey ground (#F3F3F1), shelf board (#E6E6E2), stone text (#6F6F6A), graphite (#2B2B2B) for text and primary actions, white goods (#FFFFFF). The only hues are store theme colors. Figtree throughout. Products sit on drawn shelf boards (a lip with a soft offset shadow beneath). Controls are rounded pills, and goods use a 10px radius.

STORY: Shoppers see independent stores side by side, each in its own color. They pick a store to light up its goods or search everything, then add to a cart grouped by store. Sellers learn their color is the color here.

FIRST VIEWPORT: On the left, a large graphite headline, a working search and a row of store chips. On the right, two shelf boards holding goods tiles, each tinted with its store's color. Search is the primary action, and store chips are the second.

FORM: Pinned by the user. seed: none (pinned): "Platform look: Quiet shelf (neutral greys, store color leads, Figtree)", with "Component library: shadcn/ui (Radix + Tailwind)".

FINISH: unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance

Signature interaction: choosing a store chip lights that store's goods across the hero shelf and the featured shelves, while other goods dim to grey. The sell band lets you try a store color on a mini storefront.
