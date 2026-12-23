# CommerceHub: guide for coding agents

CommerceHub is a multi-store marketplace. Shoppers buy from many independent stores with one account, vendors run their own storefront, and a platform admin reviews stores and records payouts. It's a portfolio project: Stripe runs in test mode only.

- `backend/`: Laravel 13 REST API, PostgreSQL 16, Redis 7. Runs in Docker.
- `frontend/`: Next.js 16 (App Router), React 19, TypeScript, Tailwind CSS 4. Its server side (`/bff`) is the only part that talks to Laravel.

**Current work:** connecting the frontend to the backend, one phase at a time. `INTEGRATION-PHASES.md` lists the phases and `INTEGRATION.md` shows what's connected. In the seller dashboard, Create store, Store settings and the frame are connected; the other dashboard pages show sample data and say so. Elsewhere too, pages that aren't connected yet use sample data.

## Read before you work

Don't scan the whole project. Open what the task needs:

- **Any frontend change:** `frontend/AGENTS.md`, and `frontend/DESIGN.md` for visual work.
- **Any backend change:** `backend/AGENTS.md`.
- **Connecting a page to the API:** `INTEGRATION.md`, for the steps, endpoint status and known mismatches.
- **Finding where code lives or belongs:** `STRUCTURE.md`.
- **One endpoint's request and response:** `backend/specs/001-commercehub-platform/contracts/`.
- **Data a page needs that the API doesn't send:** `frontend/specs/001-remaining-screens/contracts/api-gaps.md`.
- **Product questions:** `PRODUCT.md` and `frontend/screens/docs/DECISIONS.md`.

The `AGENTS.md` inside `frontend/` or `backend/` adds detail to this file. If they disagree, follow the inner one. If a doc and the code disagree, trust the code and fix the doc.

## Who implements (owner's rule, 2026-12-23)

**Claude Code hands every implementation task to a Claude subagent running Sonnet 5.6: at `xhigh` effort for complex tasks and `high` for smaller ones.** Opus 5.6 at `high` is only a last option, for very complex tasks. At most 3 subagents run at a time. This is the owner's standing request to use subagents, in every session, for `frontend/`, `backend/` and this folder. No need to ask first.

- **How:** call the Agent tool with `subagent_type: "general-purpose"`, `model: "sonnet"` and `effort: "xhigh"` or `"high"` (`model: "opus"` with `"high"` for the last option).
- **The main session** plans, writes the brief, reads the diff, runs the guard skills and reports to the owner. It writes no code: it sends fixes back to the subagent.
- **The brief** names the files in scope, the files not to touch, the acceptance criteria and the `AGENTS.md` files to read. The subagent doesn't see the conversation.
- **If you are that subagent,** do the work yourself. Don't start another one.
- **Other implementers** (the `*-delegate` skills, or a Claude model not named above) only when the owner asks for one.
- Never two implementers on the same files at the same time.

## Product rules

- Every cart group and order belongs to exactly one store. There's no checkout across stores.
- Money is integer cents in fields ending in `_cents`, in USD. The server computes every total; never trust a price from the browser.
- Only a verified Stripe webhook confirms a payment. The return page only reads the order's status.
- A vendor's share is held for 7 days before it can be paid out. Payouts are records; no money moves through the site.
- Another store's or customer's record answers `404`, never `403`.
- A store's web address (`slug`) can't change.

## Frontend rules

- Never run a build and never install packages. Don't run test or check commands either. Give the owner the command.
- Browser code never calls Laravel. It calls `/bff/...` or gets data from a Server Component.
- The session token stays in the `httpOnly` cookie `ch_session`. Never send it to the browser in an answer.
- Read the guide in `frontend/node_modules/next/dist/docs/` before using a Next.js API. This version has breaking changes.
- 300 lines per file at most.
- Every interface text exists in both `en` and `ar`. Arabic is right-to-left, so use logical classes (`ms-*`, `pe-*`, `text-start`), not left and right.

## Backend rules

- Run PHP commands in the container, through `make` from this folder.
- Business logic goes in `app/Domain/<Area>/`: `Actions/` change data, `Queries/` read it. Controllers stay thin.
- Update the contract first when an endpoint or error code changes, then the code (`app/Support/ErrorCode.php` for codes).
- After PHP changes, run Pint and the affected tests.
- Don't add or change dependencies, or delete tests, without the owner's approval.

## Git

- There are three separate repositories: `frontend/`, `backend/` and this folder, which holds the shared docs and Docker setup. This folder's `.gitignore` excludes the other two; never add them to it.
- Commit or push only when the owner asks. Work on a branch, not on `main`.
- Backend commits and pull requests carry no AI attribution.
- Never commit `.env` files or secrets.

## Commands

Run these from this folder:

```sh
make up                              # build, install Composer packages, start
make start                           # start without rebuilding
make stop                            # stop
make migrate                         # run migrations
make test ARGS="--filter=CartMergeTest"
make pint ARGS="--dirty"             # format changed PHP files
make logs                            # container logs
make sh                              # shell in the api container
```

**These delete the local database, so never run them without the owner's approval:** `make fresh` and `make destroy`.

The frontend starts with `npm run dev` in `frontend/`.

- Site: <http://localhost:3000>
- API: <http://localhost:8000/api>
- API docs: <http://localhost:8000/docs/api>
- Test inbox (Mailpit): <http://localhost:8025>
- Demo accounts: `frontend/app/lib/global/demoAccounts.ts`

## Before you finish

1. Review changed code with the `clean-code-guard` skill and changed tests with `test-guard`, and report one result line for each.
2. If you connected a page or added an endpoint, update the status tables in `INTEGRATION.md`.
3. Say plainly what you didn't do or couldn't check.
