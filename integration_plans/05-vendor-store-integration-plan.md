# Plan 05: connect opening a store and the store settings

**Status: you approved it on 2026-12-23, with decisions D1 to D8 as written. Phases 0-7 done. Waiting for you to merge: backend PR #12 first, then frontend PR #32** (`feat/vendor-store-api`). Written 2026-12-23 from the docs and a read-only check of the code (`main` in both repositories), then discussed in two rounds with a review agent (Opus 5.6, high effort).

**Goal:** a signed-in person opens a real store, sees where the review stands, fixes and resends a rejected store, changes its name, description and logo, and can delete a store that was never used. Changes show on the public pages within a minute (PRD US-STORE-01, 03, 06, 08 and FR-016).

**Out of scope:** the admin's store pages and suspending (plan 06), products and their photos (07), balance (09), the Store theme page and the landing page (10), the Overview's numbers (14), store emails, demo limits and the nightly demo reset (15).

## What the check found
- **Plan 04 is already merged** (backend PR #11, frontend PR #31). `INTEGRATION.md`, `INTEGRATION-PHASES.md` and `CLAUDE.md` still said it waited; Phase 0 corrected them.
- **Ready in Laravel, with tests:** open a store, read and change it, logo, resend, history.
- **Missing in Laravel:** the web address check, deleting a store, and color and typeface. The Create store page asks for a color and a typeface, but Laravel takes only texts.
- **The store photo has no place in Laravel.** Both pages ask for one, but there is no column, endpoint or PRD story for it.
- **Store settings needs data the API doesn't send:** whether the store has orders, the number of products, and why it was suspended.
- **A lost answer would confuse the seller.** Sending again fails on the address check first, so the page would say their own address is taken.
- **Two people taking the same address at the same moment** gives the second one a 500 error.
- **"Sent too often" has no time.** Laravel sends no `Retry-After`, so the browser would say 60 seconds when the wait can be 24 hours.
- **Public pages don't refresh.** The frontend has no `/api/revalidate` route, and its cache tag (`catalogue`) isn't one that Laravel sends (`store:12`, `featured`, `store-directory`).
- **The refresh job can miss a change.** It keeps its lock while it runs, so an edit saved in those few seconds is dropped and can stay old for about an hour.
- **Uploaded images can't open locally:** nothing serves Laravel's public image folder at `/storage`.
- **The frontend accepts any image type.** Laravel takes only JPEG, PNG and WebP, up to 12 megapixels.
- **Three names for the look:** Laravel's contract says `font`, the sample stores save `face`, and the public pages read `face` and four saved colors. A real store would show neutral colors.
- **The rest of the seller dashboard is sample data.** A new seller would see Copper Kettle's orders and money as their own.

## Decisions for you
- **D1. Store photo:** hide the field on both pages for now. The alternative is a new column, upload, image sizes and public field in this plan. Until then, every new store shows the same stand-in photo on the public pages, as today.
  - *Note, 2026-12-23:* a store with a logo now shows its logo instead of the stand-in photo on cards and lists, because the goal promises that a logo change shows on the public pages. Stores whose address matches a sample store keep that sample photo.
- **D2. Color and typeface:** move Laravel's part from plan 10 into this one, because Create store asks for both. The Store theme page stays in plan 10.
- **D3. After sending,** go to Store settings. The design says the Overview, but it shows sample numbers until plan 14.
- **D4. Sample pages of the dashboard** get a line at the top: "Sample data. This page isn't connected yet." Each later plan removes it from its own pages.
- **D5. Demo logins:** this plan only refuses deleting, as the PRD says. Anyone using the shared demo login can still rename the demo store or change its logo until plan 15 adds the nightly reset. That is safe while the demo accounts exist only on your computer, and their seeder refuses to run anywhere else.
- **D6. Refreshing public pages:** each change clears the whole catalogue cache. It is the simplest rule that also covers a newly approved store whose address was "not found" before. The cost is that one seller's edit makes the next visit to each page load fresh.
- **D7. Store history:** your phase list names it, but the design doesn't show it. I suggest a short list on Store settings with date, status and reason.
- **D8. Resending saves first, then sends.** If the texts or the logo can't be saved, nothing is sent, because only 3 resends are allowed in 24 hours. If the limit is reached, the changes are kept and the page says when to try again.

The `?mock=` states go away on Create store, on Store settings and in the status banner. The sample pages keep theirs.

## Phase 0: preparation
- Correct plan 04's status in the three docs. Back up the shared docs first, because they aren't committed yet.
- Create `feat/vendor-store-api` from `main` in both repositories.
- `REVALIDATE_SECRET`: the same long random value in `backend/.env` and `frontend/.env`, then `make restart` so the queue reads it. You allowed me on 2026-12-23 to read and edit the `.env` files, so I set the value on both sides and restarted the containers. The value isn't written in any doc.
- Baseline: the Stores, Support, Catalog, Identity and Checkout tests. Stop if any fail.

## Phase 1: Laravel, opening and changing a store
The contract comes first (`vendor.md`, `customer.md`, `README.md`, `data-model.md`), then the tests, then the code.

**Opening a store**
- Check "already owns a store" before the address, in the request's `authorize()`. `CreateStore` keeps its own check for two requests at once.
- A lost race on the address answers `422` on `slug`, not 500.

**Web address check:** `GET /api/store-slugs/{slug}` for signed-in people, 60 a minute
- Answers `{ slug, available, suggestion }`. The suggestion is the next free `name-2`, at most 80 characters. A badly written address answers `422`.
- It isn't under `/stores/`, because `GET /stores/{slug}` would catch it. It is only a hint: `POST /stores` still decides.

**Color and typeface**
- `POST /stores` and `PATCH /vendor/store` accept `theme: { primary_color, font }`: `#RRGGBB` and one of the six typefaces.
- The six typefaces become the default when `COMMERCE_FONTS` is missing **or blank**. `.env.example` has it blank, which today would refuse every typeface.
- A new theme replaces the saved colors and typeface, and keeps only the sample stores' `bag`. Otherwise an old text color could be unreadable on the new color.

**Reading a store**
- `VendorStore` gets `status_reason`, `has_history`, `product_count` and `resubmit_available_at`. `Me.store` gets `status_reason`.
- One method on `Store` supplies the reason. It reads the history only for a suspended store.

**Resending too often** sends `Retry-After`, counted from the oldest of the three tries.

**Refresh job:** release the lock when the job starts (`ShouldBeUniqueUntilProcessing`), with a test for an edit saved during a call.

**Local images:** in `config/filesystems.php`, set `serve` to false on `local` and true on `public`. Both can't serve `/storage`: Laravel stops at start. Test that a logo opens and a private file doesn't.

## Phase 2: Laravel, deleting a store
- `DELETE /api/vendor/store` with `{ slug }` (tasks T221 and T222). A wrong address answers `422`, so an old tab can't delete a newer store.
- Lock the store, then check on the locked row: suspended, demo, orders, payouts, ledger entries. Checkout takes a shared lock on the same row, so an order can't slip in between. Any history → `409 STORE_HAS_HISTORY` and nothing changes. An expired order counts too.
- Refused with `DEMO_RESTRICTED` for a demo account and for the demo store.
- After the commit, one job deletes the store's two image folders, and the public pages refresh.
- **This job is the biggest risk in the plan: a wrong folder can't be undone.** It takes a whole-number store id, refuses anything below 1 and tries 3 times. Tests: deleting store 1 leaves store 12's files, and id 0 deletes nothing.
- An upload that crashes halfway can leave an unused file behind. That is harmless and already listed as an optional clean-up job.

## Phase 3: the frontend's server side
- **`POST /api/revalidate`:** compares the secret in constant time and refuses everything when it isn't set. Accepts only the tags in the contract (`store:{id}`, `product:{id}`, `featured`, `store-directory`), then clears `CATALOGUE_TAG` (D6).
- **The store handlers clear it too,** right after a successful change, as the categories do. The seller then doesn't wait for the queue. The route is for changes that come from elsewhere, such as an approval.
- **Uploads:** `callLaravel()` and `sendToBff()` accept a form with a file as well as JSON, never both. Plan 07 reuses this.
- **Handlers:** `POST /bff/stores`, `GET /bff/store-slugs/[slug]`, `PATCH` and `DELETE /bff/vendor/store`, `POST` and `DELETE /bff/vendor/store/logo`, `POST /bff/vendor/store/resubmit`. Same checks as `/bff/me`, never cached.
- The logo handler limits the bytes it really reads, because the size header can be missing. It passes on exactly one file and waits up to 20 seconds, with a matching `maxDuration`.
- A server helper reads the real store and its history. Create store and Store settings use it.
- `themeSchema` and the theme mapper accept `font` as well as `face`, and missing colors come from `storeColors()`.
- `status_reason` is optional in `me.ts`. That schema checks every sign-in, so a required field would break them if the frontend were deployed first.

## Phase 4: Create store
- The server decides what the page shows: the form, "Fix and resend" with the saved values and the admin's reason, or on to Store settings.
- The address check runs while typing, and only the newest answer counts. If it fails, the page says nothing about the address and sending still works.
- **Sending:** open the store, then upload the logo. If only the logo fails, the store is still sent, and Store settings says to add the logo again.
- **Lost answer:** after no usable answer, a 429 or `STORE_ALREADY_EXISTS`, the page asks `/bff/me` before showing an error. If the store has the address just sent, it continues with the logo. If it has another address, it opens Store settings without uploading.
- **Resending:** texts, logo, then resend (D8).
- Texts in both languages for: address taken, too many new stores in an hour, the resend limit with day and time, wrong image type or size, no connection. Today's "3 times in 24 hours" text fits only a resend, and its "tomorrow" can be wrong.
- Delete `submitStore`'s sample, `createStorePageData`, the sample addresses in `storeSlug.ts`, and `sellerHome` with `SAMPLE_STORE_ID`. Three other files use the last two: `accountMenuRows.tsx` and `AccountStorePanel.tsx` link straight to the dashboard, and `getAccountPageData.ts` gets its own sample id.

## Phase 5: Store settings and the dashboard frame
- The page reads the real store and its history. A failed load shows its error panel, never an empty form.
- **Saving:** texts first, then the logo, and only what changed. If the logo fails, the texts stay saved, the picked file stays, and the page says so.
- After a save, the session and the page reload, so the new name shows in the top bar, the account menu and other tabs.
- **Deleting:** the button is off for a store with orders, for the demo store and for demo accounts. Afterwards the seller lands on an empty Create store, and Back doesn't return to the deleted store.
- If the store is already gone (another tab, or a lost answer), Laravel answers a plain `403`. The page then reloads the session and opens Create store.
- **The frame** takes name, status and reason from `Me.store`, which every page already loads. A failure of the store request can then break only Store settings.
- The sample pages get the line from D4 and keep the sample store, under a name that says so.
- The logo field accepts only JPEG, PNG and WebP, on both pages. The photo field is hidden (D1).
- Delete the samples in `updateVendorStore`, `deleteVendorStore` and `getVendorStoreSettings`, then `patchSessionInMemory`, and the `SWAP POINT` comments this plan settles.

## Phase 6: docs
- `INTEGRATION.md` (tables, uploads, cache refresh, deploy steps), `INTEGRATION-PHASES.md` (also who implements), `STRUCTURE.md`, `CLAUDE.md`, `frontend/AGENTS.md` (the new `app/api/` route), `api-gaps.md`, both `.env.example` files, research R12, the finished tasks in `tasks.md`, and this status.
- Notes for later plans:
  - 06: suspending must save a reason.
  - 07: product photos may be 5 MB, but PHP's default upload limit is 2 MB and Vercel's request limit is about 4.5 MB.
  - 10: Laravel's part of color and typeface is done.
- **Deploy order:** backend first, then the frontend, with the same `REVALIDATE_SECRET` on both and the queue worker restarted.

## Phase 7: checks
- Full backend suite, and both guards on the whole diff.
- The admin pages come in plan 06, so I approve, reject and suspend test stores with a one-off command that uses the real `ChangeStoreStatus`. It isn't added to the repository.
- Browser, in `/en` and `/ar`:
  - **Open:** with and without a logo; an Arabic name; a taken address; two accounts sending the same address; the connection cut after sending, then sent again
  - **Review:** reject, fix, resend; a logo that fails during a resend (nothing may be sent); reach the limit, then reload
  - **Approve:** the store appears on the home page and `/stores` within a minute, with its color and typeface
  - **Change** the name, description and logo of an active store, then press "View store" in the same browser and look in a second one
  - **Images:** a wrong file type, a file over 2 MB, more than 12 megapixels
  - **Delete:** an unused store, then open one again with the same address; a store with orders; two tabs around a delete
  - a suspended store is read-only and shows its reason
  - demo seller and demo customer can't delete
  - API stopped; queue stopped, then started
  - a POST from another site; `/api/revalidate` with a wrong and an empty secret
- One pull request per repository. You merge both before plan 06, backend first.

## How it runs
- Your rule of 2026-12-23: Sonnet 5.6 subagents implement, at `xhigh` effort for complex tasks and `high` for smaller ones. Opus 5.6 at `high` is only a last option, for very complex ones. At most 3 subagents run at a time. I plan, brief and review, and write no code. I review Phases 2 and 3 line by line, because they delete data and check secrets.
- Every phase ends with `clean-code-guard` and `test-guard`. You allowed me to run commands, so after each frontend phase my side runs `tsc`, lint, `check:lines` and `check:translations` instead of you.
- Backend commits and pull requests carry no AI attribution.
