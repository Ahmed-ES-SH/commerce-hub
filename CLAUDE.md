# CommerceHub: session context

Multi-store marketplace. `backend/` is a Laravel REST API, `frontend/` is a Next.js app with a server-side BFF. Current work: **connect the frontend to the backend**. Accounts, categories, stores, products, featured products on home, the store page's categories, search, live stock, the cart, checkout, payment, the payment result, Create store, Store settings and the seller dashboard's frame are connected (deploy the backend first). The other seller dashboard pages show sample data and say so. The landing page builder, the vendor product form and the rest of the frontend still run on sample data.

Don't rescan the project at the start of a session. Use this file, then open only what the task needs.

## Read when needed

| File | When |
|---|---|
| `INTEGRATION.md` | Any task that connects a page to the API: request flow, steps, endpoint status, known mismatches |
| `STRUCTURE.md` | Finding where code lives, or where new code goes |
| `frontend/AGENTS.md` | **Before any frontend change.** Owner's command rules, file layout, i18n, design rules |
| `backend/CLAUDE.md` | **Before any backend change.** Laravel, Pest and Pint rules |
| `backend/specs/001-commercehub-platform/contracts/{public,customer,vendor,admin}.md` | Request and response of one endpoint (`grep` the path) |
| `frontend/specs/001-remaining-screens/contracts/api-gaps.md` | Data a page needs and the API doesn't send |
| `frontend/screens/docs/DECISIONS.md` | Product questions about money, orders, accounts and stores |

## Tech stack

| | Backend | Frontend |
|---|---|---|
| Core | PHP 8.5 in Docker, Laravel 13 | Next.js 16.5 (App Router, `cacheComponents`), React 19, TypeScript 5 |
| Data | PostgreSQL 16, Redis 7 (queue, cache) | Sample data in `mockData/`, guest cart lines in `localStorage` |
| Auth | Sanctum bearer tokens | `httpOnly` cookie `ch_session`, set by `/bff` |
| Libraries | stripe-php 23, Intervention Image 4, Scramble (OpenAPI), Resend | Tailwind CSS 4, shadcn/ui, react-hook-form, Zod 4 (`zod/mini` in BFF code) |
| Quality | Pest 5, Pint | ESLint, `check:lines`, `check:translations`; no automated tests |

## Rules that are easy to break

- **Who implements (owner's rule, 2026-12-23):** hand every implementation task to a Claude subagent, without asking first: Sonnet 5.6 at `xhigh` effort for complex tasks and `high` for smaller ones; Opus 5.6 at `high` only as a last option, for very complex ones (Agent tool: `subagent_type: "general-purpose"`, `model: "sonnet"` or `"opus"`, `effort`). At most 3 at a time. The main session plans, briefs and reviews, and writes no code. If you are that subagent, do the work yourself. This wins over the delegation levels in `backend/CLAUDE.md`, which apply only when the owner asks for an external agent. Details: "Who implements" in `AGENTS.md`.
- **Frontend:** never run a build, never install packages, and don't run test or check commands. Give the owner the command instead.
- **Frontend:** after a code change, run the `clean-code-guard` and `test-guard` skills and report one result line for each.
- **Frontend:** read the guide in `frontend/node_modules/next/dist/docs/` before using a Next.js API. This version has breaking changes.
- **Frontend:** 300 lines per file at most. Every interface text goes in both `en` and `ar`.
- **Backend:** run PHP commands in the container (`make ...` from this folder). After PHP changes run Pint and the affected tests.
- **Backend:** new error codes go into the contract first, then `ErrorCode`.
- **Backend:** commits and pull requests carry no AI attribution.
- **Browser code never calls Laravel.** It calls `/bff/...` or gets data from a Server Component.
- **Money** is integer cents in fields ending in `_cents`. The server computes totals.
- **Git:** `frontend/` and `backend/` are separate git repositories (`CommerceHub-frontend` and `CommerceHub-backend` on GitHub). This folder is a third one, for the shared docs and Docker setup. Its `.gitignore` excludes the other two; never add them to it. Until a file here has been committed, changes to it can't be undone with git.

## Commands

From this folder:

| Command | What it does |
|---|---|
| `make up` | Builds the image, installs Composer packages, starts the stack |
| `make start` / `make stop` | Starts / stops without rebuilding |
| `make migrate` | Runs migrations |
| `make artisan ARGS="db:seed --class=DemoAccountsSeeder"` | Adds the three demo accounts |
| `make test ARGS="--filter=CartMergeTest"` | Runs some backend tests |
| `make pint ARGS="--dirty"` | Formats the PHP files changed in `backend/` |
| `make logs` / `make sh` | Container logs / shell |

Frontend: `npm run dev` in `frontend/`.

Local addresses: site <http://localhost:3000>, API <http://localhost:8000/api>, API docs <http://localhost:8000/docs/api>, Mailpit <http://localhost:8025>.

Demo accounts (customer, vendor, admin) are in `frontend/app/lib/global/demoAccounts.ts`.

## Keep these files true

When a page is connected or an endpoint is added, update the status tables in `INTEGRATION.md` in the same change. When a doc and the code disagree, the code is right: fix the doc.
