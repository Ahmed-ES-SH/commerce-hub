# Plan 01: connect categories to the API

**Status: waiting for the owner's permission. Don't start before it is given.**
Written 2026-12-20 from the code. Nothing in it has been run: Docker was stopped.

You are the implementer. Do the phases in order, and only what is written here. If the code differs from this plan, or a "Stop" line applies, stop and report. Don't improvise.

## Goal

1. The admin page `/admin/categories` reads, adds, edits, moves, hides, shows and deletes real categories.
2. The public category chips (home, search, `/stores`) show the real category tree in both languages.

### Not in this plan

These stay on sample data, because their products are still samples with sample category ids such as `"31"`:

- the store page's category grid and filter, and the landing page builder
- the vendor product form (`getProductCategoryOptions.ts`, `getVendorCategories.ts`)
- stores, products, featured products, and the store's own `category` field

## What exists and what is missing

| Topic | Today | This plan |
|---|---|---|
| Admin endpoints | `GET`, `POST /api/admin/categories`; `PATCH`, `DELETE /api/admin/categories/{id}` work and have tests | Connect them |
| Arabic name | The admin form requires `name_ar`; the backend has no such column | Add it (phase 1) |
| Product numbers | The page shows `product_count`; the API doesn't send it | Add it (phase 1) |
| Use by unlisted products | The page offers "Delete" when no product is on sale. The API refuses if any product exists, even a draft | Send `has_products` (phase 1) |
| Order | The contract says a new category goes last. `SaveCategory` leaves `sort_order` at 0 | Fix it (phase 1) |
| Starting data | No category seeder | Add one (phase 1) |
| `DELETE` | `callLaravel()` and `sendToBff()` don't allow it | Allow it (phase 2) |
| Ids | Laravel: integers. Frontend types: strings | Convert at the edge with `String()` and `Number()` |

## Decisions the owner approves with this plan

- **D1. Schema change:** a new required column `categories.name_ar`, unique among siblings like `name`.
- **D2. Demo admin:** Laravel doesn't enforce demo restrictions yet (backend task T162). After this change the local demo admin **really changes categories**. The page's own pretend refusal goes away, but `DEMO_READ_ONLY` from the API stays handled. Demo accounts can only be seeded in local and testing.
- **D3. API down:** public pages still open, without category chips, and recover by themselves.
- **D4. `?mock=` states:** they stop working on `/admin/categories`, because the page is real now.

## Rules

- Read first: `CLAUDE.md`, `INTEGRATION.md`, `frontend/AGENTS.md` (command and structure rules), `backend/CLAUDE.md`.
- Never read, print or edit `.env` files. Never install packages. Never run a frontend build, test or check command.
- Never run `make fresh`, `make destroy` or `migrate:fresh`: they erase the owner's data.
- 300 lines per file at most. Interface texts go in both `en` and `ar`.
- Don't commit or push unless the owner asks.

## Phase 0: preparation

**Owner:**

- [ ] Start Docker, then `make start`.
- [ ] Set `BFF_SHARED_SECRET` (same value on both sides), `FRONTEND_URL`, `APP_ORIGIN` and `API_INTERNAL_URL`. See "Settings that must agree" in `INTEGRATION.md`. Without them sign-in and every API call fail.

**Implementer:**

- [ ] `backend/` has no git. From the project root, save the files this plan changes:
  ```sh
  mkdir -p integration_plans/backup
  tar czf integration_plans/backup/01-categories.tgz \
    backend/app/Domain/Catalog backend/app/Http/Resources backend/app/Http/Requests/Admin \
    backend/app/Http/Controllers/Api/Admin backend/database backend/tests/Feature/Catalog \
    backend/tests/Database backend/specs/001-commercehub-platform docs/CommerceHub-schema-v6.sql INTEGRATION.md
  ```
- [ ] In `frontend/`, create the branch `feat/categories-api` from `main`. Leave the untracked `.freebuff/` alone.
- [ ] Run `make test ARGS="--filter=AdminCategoryTest"`. **Stop** if it fails before you change anything.

## Phase 1: backend

Update the contracts first, then the code.

### 1.1 Contracts and schema document

- [ ] `contracts/admin.md`, Categories: add `name_ar` to the `POST` and `PATCH` requests. Describe `Category` as `{ id, parent_id, name, name_ar, slug, sort_order, is_active }`. The `GET` tree also has `product_count`, `has_products` and, on main categories, `children`.
- [ ] `contracts/public.md`: `GET /api/categories` returns `[{ id, slug, name, name_ar, children: [{ id, slug, name, name_ar }] }]`.
- [ ] `data-model.md`, Category: `(parent_id, name_ar)` is unique with `NULLS NOT DISTINCT`.
- [ ] `docs/CommerceHub-schema-v6.sql`: add the column and the constraint from 1.2.

### 1.2 Migration

Create it with `make artisan ARGS="make:migration add_name_ar_to_categories_table"`. Don't edit the old migration. Run this SQL in `up()` with `DB::unprepared`:

```sql
ALTER TABLE categories ADD COLUMN name_ar varchar(100);
UPDATE categories SET name_ar = name;
ALTER TABLE categories ALTER COLUMN name_ar SET NOT NULL;
ALTER TABLE categories ADD CONSTRAINT categories_parent_name_ar_unique UNIQUE NULLS NOT DISTINCT (parent_id, name_ar);
```

Existing rows get their English name until an admin edits them. `down()` drops the constraint, then the column.

### 1.3 Model, factory and requests

- [ ] `Category.php`: add `name_ar` to `#[Fillable]`, and this scope (copy the `#[Scope]` style of `Product.php`):
  ```php
  /** Products on sale, and whether any product uses the category, whatever its status. */
  #[Scope]
  protected function withUsage(Builder $query): void
  {
      $query->withCount(['products as product_count' => fn (Builder $products) => $products->publiclyListed()])
          ->withExists('products');
  }
  ```
- [ ] `CategoryFactory.php`: `'name_ar' => 'فئة '.fake()->unique()->numberBetween(1, 999999)`.
- [ ] `StoreCategoryRequest`: `name_ar` has the rules of `name` (its unique rule on the column `name_ar`), plus `'regex:/\p{Arabic}/u'`.
- [ ] `UpdateCategoryRequest`: the same, with `sometimes` and `ignore($categoryId)` like `name` there.

### 1.4 Order: `SaveCategory.php`

After `fill()`, before `save()`:

```php
$changesPlace = ! $category->exists || $category->isDirty('parent_id');

if ($changesPlace && ! array_key_exists('sort_order', $attributes)) {
    $category->sort_order = 1 + (int) Category::query()->where('parent_id', $category->parent_id)->max('sort_order');
}
```

Add `name_ar?: string` to the PHPDoc array shape.

### 1.5 Answers

- [ ] `CategoryController@index`: call `->withUsage()` on the main query and on the `children` query.
- [ ] `CategoryResource`: always send `name_ar`. Send `product_count` (int) and `has_products` (bool, from `products_exists`) only when the counts were loaded: `array_key_exists('products_exists', $this->resource->getAttributes())`. For a category with loaded children, `product_count` is its own count plus `$this->children->sum('product_count')`. Update the PHPDoc.
- [ ] `CategoryTreeResource`: send `name_ar` on both levels. Update the PHPDoc.

### 1.6 Seeder

Create `database/seeders/CategorySeeder.php`. Use `Category::query()->firstOrCreate(['slug' => ...], [...])`, so a second run never overwrites an admin's changes. Set `sort_order` 1, 2, 3... inside each level. **Keep these slugs exactly:** icons, photos and sample stores depend on them.

| Main (`slug`: en / ar) | Inside (`slug`: en / ar) |
|---|---|
| `clothing`: Clothing / ملابس | `knitwear`: Knitwear / ملابس صوفية; `hats-and-scarves`: Hats and scarves / قبعات وأوشحة; `socks-and-gloves`: Socks and gloves / جوارب وقفازات |
| `food-and-drink`: Food and drink / مأكولات ومشروبات | `tea`: Tea / شاي; `teaware`: Teaware / أدوات الشاي |
| `home-and-kitchen`: Home and kitchen / المنزل والمطبخ | `mugs-and-cups`: Mugs and cups / أكواب وفناجين; `bowls-and-plates`: Bowls and plates / أوعية وأطباق; `home-decor`: Home decor / ديكور المنزل |
| `stationery`: Stationery / قرطاسية | `notebooks`: Notebooks / دفاتر; `pens-and-pencils`: Pens and pencils / أقلام; `desk`: Desk / لوازم المكتب |
| `electronics`: Electronics / إلكترونيات | `cables-and-chargers`: Cables and chargers / كابلات وشواحن; `desk-tech`: Desk tech / تقنيات المكتب; `audio`: Audio / صوتيات |
| `garden`: Garden / الحديقة | `houseplants`: Houseplants / نباتات منزلية; `garden-tools`: Garden tools / أدوات الحديقة |

### 1.7 Tests

Read the `testing-best-practices` skill first.

- [ ] `AdminCategoryTest.php`: add a valid `name_ar` to every `POST` by an admin, including those that expect 422, so each still fails for the reason it tests.
- [ ] New cases there:
  - a missing `name_ar`, and one without Arabic letters, give 422 on `name_ar`
  - a duplicate `name_ar` among siblings gives 422
  - a new category gets a higher `sort_order` than its siblings; a moved one goes last in its new place
  - the tree counts an active product in an active store, and the main category shows the sum
  - a category with only a draft product has `product_count` 0 and `has_products` true
- [ ] `StorefrontReadTest.php`, category tree: both levels send `name_ar`.
- [ ] `SchemaParityTest.php`: add `['categories', 'categories_parent_name_ar_unique']` to the unique constraints.
- [ ] New `CategorySeederTest.php`: it creates 6 main and 16 inside; a second run adds none and keeps a changed name.

### 1.8 Finish the phase

```sh
make migrate
make artisan ARGS="db:seed --class=CategorySeeder"
make pint ARGS="<paths of the changed PHP files>"
make test ARGS="tests/Feature/Catalog"
make test ARGS="tests/Database/SchemaParityTest.php"
```

**Stop** if a test still fails after two honest attempts. Never weaken a test to make it pass.

## Phase 2: frontend, shared request code

Paths below are in `frontend/app/`.

- [ ] `lib/global/laravelApi.ts`: add `"DELETE"` to `LaravelRequest["method"]`. A call without a schema already handles 204.
- [ ] `helpers/global/sendToBff.ts`: add `"DELETE"` to `BffRequest["method"]`, and allow `number` and `null` as body values.

Change nothing else in these two files: sign-in uses them.

## Phase 3: frontend, admin categories

### 3.1 Route handlers

Create `bff/admin/categories/route.ts` (`POST`) and `bff/admin/categories/[categoryId]/route.ts` (`PATCH`, `DELETE`). Follow the order of `PATCH` in `bff/me/route.ts`: `refuseForeignRequest` → cookie or `bffUnauthenticated()` → `readBffBody` or `bffBadRequest()` → `callLaravel` with `token`, `locale`, `clientIp` → `bffFailure`.

- `POST` body: `name`, `name_ar`, `slug` (strings), `parent_id` (number or null). Answer with status 201.
- `PATCH` body: optional `name`, `name_ar`, `parent_id`, `is_active`. **Not `slug`:** a category keeps its address so shared links keep working.
- `categoryId`: await `params`, accept only `/^\d+$/`, otherwise `bffBadRequest()`. Never put an unchecked value in the path.
- Laravel's answer for `POST` and `PATCH`: check `{ data: { id: number, slug: string } }` with `zod/mini`. `DELETE`: no schema, answer `bffEmpty()`.
- After every success call `revalidateTag(CATEGORIES_TAG, { expire: 0 })` from `next/cache`. Put `CATEGORIES_TAG = "categories"` in a new `lib/global/cacheTags.ts`. `updateTag` doesn't work in route handlers.
- No admin check here: Laravel's `admin` middleware does it and answers 403.

### 3.2 Reading

- [ ] `lib/dashboard/adminTypes.ts`: add `has_products: boolean` to `AdminCategory`, with the comment "Any product uses it, even one that isn't on sale".
- [ ] `helpers/dashboard/getAdminCategories.ts`: no parameter any more. Read the token with `(await cookies()).get(SESSION_COOKIE)?.value`, call `GET /api/admin/categories`, check it with `zod/mini`, turn ids into strings, and give second-level categories `children: []`. Throw when the answer isn't `ok`: the screen already shows `AdminCategoriesFailure`.
- [ ] `AdminCategoriesScreen.tsx`: call it without the address. Keep `requirePlatformAdmin(locale)` before it, and `q`.

### 3.3 Rules that use the numbers

- [ ] `adminCategoryActions.ts`: `isCategoryUsed` is `category.has_products || category.children.length > 0`.
- [ ] `adminCategoryProblems.ts`, `placeProblem`: use `edited.has_products` in place of `edited.product_count > 0`.
- [ ] `AdminCategoryProblemText.tsx`: for `hasProducts` with `product_count` 0, show the new text `errors.hasUnlistedProducts`:
  - en: `{name} has products that aren't on sale, so it can't become a main category. Products belong to the second level.`
  - ar: `في {name} منتجات غير معروضة للبيع، لذلك لا يمكن أن تصبح فئة رئيسية. المنتجات مكانها المستوى الثاني.`

### 3.4 Changing

The three helpers keep their names and still answer with the changed tree (`AdminCategoryAnswer`). Their last parameter becomes `locale: Locale` in place of `scenario`. Remove the fake waits, the scenario checks and the `SWAP POINT` comments.

- [ ] New `helpers/dashboard/adminCategoryRefusal.ts`: turns a `BffAnswer` that isn't `ok` into `{ ok: false, code }`. `VALIDATION_FAILED`, `CATEGORY_IN_USE` and `DEMO_READ_ONLY` keep their code; everything else is `FAILED`.
- [ ] `saveAdminCategory.ts`: new → `POST /bff/admin/categories` with the slug from `freeSlug()`; existing → `PATCH /bff/admin/categories/{id}`. Send `parent_id` as a number or null. For a new one, build the category from the API's `id` and `slug`, with `has_products: false`, and use `withAddedCategory`; for an existing one use `withChangedCategory`. If the 201 body can't be read, answer `FAILED`.
- [ ] `saveAdminCategoryVisibility.ts`: `PATCH` with only `{ is_active }`.
- [ ] `deleteAdminCategory.ts`: `DELETE`. Let the API decide whether it is used.
- [ ] `useAdminCategoryTree.tsx`: replace `useAdminActionScenario()` with `useLocale()` and pass the locale to the request. Call `router.refresh()` after a success, and after `VALIDATION_FAILED` or `CATEGORY_IN_USE`, because another admin may have changed the tree. Not after `FAILED`. The existing `serverDataMoved` check then swaps in the server's tree.
- [ ] `useAdminCategoryForm.tsx` and `useAdminCategoryActions.tsx`: only rename `scenario` to `locale` in the `send` callbacks. `useAdminCategoryForm.tsx` already calls `useLocale()` inline.
- [ ] Delete `lib/dashboard/mockData/adminCategories.ts` after `grep` shows nothing imports it. Keep `lib/global/mockData/categories.ts`: sample stores and products use it. Keep `useAdminActionScenario`: other pages use it.

## Phase 4: frontend, public chips

Read first, in `frontend/node_modules/next/dist/docs/app/api-reference/`: `directives/use-cache.md`, `functions/cacheLife.md`, `functions/cacheTag.md`.

### 4.1 Keep the sample pages on sample ids

Do this **before** 4.2. In `helpers/website/getStoreCategories.ts` and `helpers/dashboard/getLandingPage.ts`, replace `await getCategories()` with `mockCategories` from `@/app/lib/global/mockData`. Add a comment: the store's products are samples, so their category ids are too; change both together.

### 4.2 `helpers/website/getCategories.ts`

Keep the name, the return type `Promise<CategoryTree[]>` and `findCategory`. The home page reads this outside `<Suspense>`, so it must be cached:

```ts
export async function getCategories(): Promise<CategoryTree[]> {
  "use cache";
  cacheTag(CATEGORIES_TAG);
  const answer = await callLaravel({ method: "GET", path: "/api/categories" }, categoriesSchema);
  if (answer.kind !== "ok") {
    // Asked again soon. Under 5 minutes of `expire`, the home page could not be prepared in advance.
    cacheLife({ stale: 300, revalidate: 10, expire: 300 });
    return [];
  }
  cacheLife("hours");
  return answer.data.data.map(toCategoryTree);
}
```

`toCategoryTree` turns the ids into strings. Don't throw, and don't read cookies or headers here.

**Stop** if Next.js reports uncached data outside `<Suspense>`. Don't fix it with `connection()` or by wrapping the page.

### 4.3 Names

- [ ] `lib/global/catalogTypes.ts`: `CategoryRef` gets `name_ar?: string`, with the comment "Sent by the API; sample categories use the translations".
- [ ] `helpers/website/categoryName.ts`: when `name_ar` is there, return `name_ar` for `ar` and `name` for `en`. Otherwise keep today's lookup by slug. Without this, the translation files would hide an admin's rename.

`CategoryChips`, `HomeCategories`, `SearchState`, `StoresFilter`, `StoresEmpty` and the `/stores` title need no change.

## Phase 5: documents

- [ ] `INTEGRATION.md`: move `GET categories` and the four admin category endpoints to "Connected". A read by a Server Component has no `/bff` address, so say "Server Component". Update "Category names", "HTTP methods" (only `PUT` is missing now) and step 5 of "Suggested order".
- [ ] `frontend/specs/001-remaining-screens/contracts/api-gaps.md`: remove row D4.
- [ ] `STRUCTURE.md`: add `lib/global/cacheTags.ts` and `admin/categories` under `bff/`.
- [ ] `CLAUDE.md`: "Accounts are connected" becomes "Accounts and categories are connected", with the sample pages still named.

## Phase 6: checks

**Implementer:** run the `clean-code-guard` and `test-guard` skills on the changes, fix what they find and report one line for each.

**Owner, in `frontend/`:**

```sh
npm run lint
npm run check:lines
npm run check:translations
npx tsc --noEmit
```

**Owner, in the browser, in `/en` and `/ar`:**

- [ ] Signed in as the demo admin, `/admin/categories` shows 6 main categories with 16 inside them.
- [ ] Add a main category, then one inside it. Both stand last and are still there after a reload.
- [ ] Rename a main category. Its chip on the home page has the new name in both languages after a reload, and its `?category=` address is unchanged.
- [ ] Hide a main category: its chip goes away. Show it: the chip is back.
- [ ] Delete an unused category: it is gone after a reload.
- [ ] A name already used in the same place is refused beside the field.
- [ ] Signed in as the demo customer, `/admin/categories` is "Page not found".
- [ ] `make stop`, then open the home page: it still opens. After `make start` the chips are right again within a few reloads.
- [ ] The Copper Kettle store page still shows its category grid, and its filter works.

## Report at the end

List the changed files by phase, the test results as printed, the two guard lines, every difference from this plan and everything not done. Delete `integration_plans/backup/` only when the owner accepts the work.

## Who does what

| Phase | Implementer | Review |
|---|---|---|
| 1 Backend | Cheaper model, L2 | Opus reads the migration, `SaveCategory` and the tests |
| 2 and 3 Request code, admin page | Cheaper model, L2 | Opus line by line: `AGENTS.md` rates `/bff` handlers L1 because they carry the session |
| 4 Public chips | Cheaper model, L2 | Opus checks the caching |
| 5 Documents | Cheaper model, L4 | Quick read |

Give the model one phase at a time, and review it before the next one starts.
