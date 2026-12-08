# TalaKo — Offline Credit Management for Small Stores

**Version:** 2.17.1
**Build:** 1
**Platform:** Android (offline-first Flutter app)
**Repository:** [github.com/jjjardev/talako](https://github.com/jjjardev/talako)
**APK:** `build/app/outputs/flutter-apk/app-release.apk`

---

## Table of Contents

1. [Executive Summary](#1-executive-summary)
2. [Problem Statement](#2-problem-statement)
3. [Target User](#3-target-user)
4. [Product Principles](#4-product-principles)
5. [Architecture Overview](#5-architecture-overview)
6. [Data Model & Schema](#6-data-model--schema)
7. [Screens](#7-screens)
8. [Providers & State Management](#8-providers--state-management)
9. [Database Layer](#9-database-layer)
10. [Utilities](#10-utilities)
11. [Backup & Restore](#11-backup--restore)
12. [Error Handling & Logging](#12-error-handling--logging)
13. [Testing](#13-testing)
14. [Known Limitations](#14-known-limitations)
15. [Changelog Summary](#15-changelog-summary)
16. [File Manifest](#16-file-manifest)

---

## 1. Executive Summary

TalaKo is an **offline-first** Flutter mobile application for Android that gives sari-sari store owners and other micro-businesses a digital **utang (credit) ledger**: record credit sales with full item breakdowns, accept partial payments through a numpad interface, see overdue debts at a glance, and back up data without any internet connection.

The app uses SQLite (`sqflite`), requires no accounts, no login, no network permission, and runs on Android 7.0+ (API 24).

---

## 2. Problem Statement

There are an estimated 800,000–1.3 million sari-sari stores in the Philippines. They function as the lender of last resort for their neighborhoods — but track credit in paper notebooks that get wet, lost, or miscalculated. TalaKo solves:

| Problem | TalaKo's Answer |
|---------|----------------|
| Forgotten/miscomputed balances | Auto-calculated totals and remaining balance per receipt |
| Debts going stale unnoticed | 7-day (orange) / 14-day (red) overdue color coding + overdue total |
| Notebook loss | JSON + raw SQLite backup via share sheet |
| Slow lookup | Search by customer name; group-by-customer aggregation |

Deliberately excluded: inventory tracking, income/expense logging, cloud sync, barcode scanning. These add friction that kills adoption for this user base.

---

## 3. Target User

- Sari-sari store owners selling on credit ("listahan" system)
- Tricycle operators tracking boundary payments
- Rice retailers, water refilling stations, hardware stores — any micro-business extending credit
- Android-only market, prepaid mobile data, low tolerance for complexity

---

## 4. Product Principles

| Principle | Implementation |
|-----------|---------------|
| Offline-first | No INTERNET permission; SQLite only |
| Zero training | Autocomplete everywhere, numpad payment, 4-page onboarding |
| Forgiving | Undo SnackBars after save and after payment (reversal) instead of confirmation dialogs |
| Disaster-resistant | One-tap export/import in two formats |
| Transparent | Item-level breakdown shown on every receipt tile |

---

## 5. Architecture Overview

```
┌────────────────────────────────────────────────┐
│ UI Layer                                       │
│ MainShell → CollectionsScreen / SettingsScreen │
│ AddCreditSheet · PaySheet · CustomerDetail ·   │
│ SettledDebts · Onboarding                      │
├────────────────────────────────────────────────┤
│ State Layer (Provider + ChangeNotifier)        │
│ TransactionsProvider · CustomersProvider ·     │
│ ThemeProvider                                 │
├────────────────────────────────────────────────┤
│ Data Layer                                     │
│ DatabaseHelper (singleton DAO)                 │
├────────────────────────────────────────────────┤
│ Persistence                                    │
│ SQLite (sqflite) · SharedPreferences           │
└────────────────────────────────────────────────┘
```

Data flow is unidirectional: widget action → provider method → DatabaseHelper → SQLite → `notifyListeners()` → `Consumer` rebuilds. Every mutation reloads state from the database afterwards.

---

## 6. Data Model & Schema

### 6.1 Tables (schema version 8)

```sql
CREATE TABLE items (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL COLLATE NOCASE UNIQUE,
  price INTEGER NOT NULL DEFAULT 0,          -- integer centavos
  created_at TEXT NOT NULL,
  usage_type TEXT NOT NULL DEFAULT 'retail_only',
  stock_status TEXT NOT NULL DEFAULT 'well_stocked',
  notes TEXT,
  last_status_updated TEXT,
  last_restocked TEXT
);

CREATE TABLE customers (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  created_at TEXT NOT NULL
);

CREATE TABLE transactions (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  customer_id INTEGER,                       -- NULL for owner-use rows
  date TEXT NOT NULL,                        -- ISO 8601
  total_amount INTEGER NOT NULL DEFAULT 0,   -- integer centavos
  paid_amount INTEGER NOT NULL DEFAULT 0,    -- integer centavos
  status TEXT NOT NULL DEFAULT 'ACTIVE',     -- 'ACTIVE' | 'PAID' (derived)
  is_owner_consumption INTEGER NOT NULL DEFAULT 0,
  is_cash_sale INTEGER NOT NULL DEFAULT 0,
  transcribed_to_book INTEGER NOT NULL DEFAULT 0,
  transcribed_at TEXT,
  FOREIGN KEY (customer_id) REFERENCES customers(id)
);

CREATE TABLE transaction_items (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  transaction_id INTEGER NOT NULL,
  item_id INTEGER,                           -- snapshot link, NULL when ambiguous
  item_name TEXT NOT NULL,                   -- denormalized on purpose
  quantity INTEGER NOT NULL DEFAULT 1,
  price INTEGER NOT NULL DEFAULT 0,          -- integer centavos
  subtotal INTEGER NOT NULL DEFAULT 0,       -- integer centavos
  FOREIGN KEY (transaction_id) REFERENCES transactions(id) ON DELETE CASCADE,
  FOREIGN KEY (item_id) REFERENCES items(id) ON DELETE SET NULL
);

CREATE TABLE spoilage_log (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  item_id INTEGER,
  estimated_value INTEGER NOT NULL DEFAULT 0,
  note TEXT,
  date TEXT NOT NULL,
  FOREIGN KEY (item_id) REFERENCES items(id) ON DELETE SET NULL
);

-- Indexes: idx_txn_date, idx_ti_txn, idx_txn_cash_day, idx_txn_customer,
-- idx_txn_transcribed, idx_customers_name
```

Key decisions:
- A **transaction (receipt)** holds many **transaction_items**. Payments apply to the whole receipt.
- `item_name` is stored as text, not an FK to `items.id`, so historical receipts survive price changes and item deletion.
- "Active debt" = `paid_amount < total_amount` (the status column is kept in sync but the inequality is authoritative).
- Overdue thresholds: orange ≥ 7 days old, red ≥ 14 days old (both computed against receipt date).

### 6.2 Migration from v1 (`credits` table)

`onUpgrade` (v1 → v2) reads every row of the legacy single-item `credits` table, converts each into one `transactions` row plus one `transaction_items` child, then drops `credits`. Existing paid amounts and totals are preserved exactly.

---

## 7. Screens

### 7.1 Onboarding (`onboarding_screen.dart`)
4-page swipe tutorial on first launch. Shown when `SharedPreferences['onboarding_version'] < 4`. Skip / Get Started dismisses permanently.

### 7.2 Main Shell (`main_shell.dart`)
Bottom navigation with three destinations: **Credit Book**, **Stock**, and **Settings**. The FAB opens `AddCreditSheet` on Credit Book and `AddItemSheet` on the Shelf (hidden on the Shopping segment). Tab switches reload state so lists are always fresh.

### 7.3 Credit Book (`collections_screen.dart`)
The main dashboard.

- **Summary bar**: Total outstanding across all active receipts; red warning chip when overdue money exists.
- **Search field**: filters by customer name (client-side, both modes).
- **Individual mode**: one card per receipt, sorted oldest first. Card shows customer name, age label ("Today", "N days ago"), color-coded background (grey/orange/red), full item table (`name · qty × unit price · subtotal`), paid-vs-total line, remaining balance, and a green **Pay** button opening `PaySheet`.
- **Grouped mode** (toggle in AppBar): one aggregated card per customer — receipt count, oldest date, summed paid/total/remaining. Tapping a grouped card opens `CustomerDetailScreen` for that customer (drill-down).

### 7.4 Add Credit (`add_credit_sheet.dart`)
Bottom-sheet form:

- Customer name field with autocomplete from DB.
- Repeatable item rows: name (autocomplete from `items` table *and* historical `transaction_items` names), quantity stepper (min 1), unit price, live subtotal. New rows insert at top; whole form scrolls under the keyboard.
- Total auto-computed; Save inserts one transaction + N items atomically (`db.transaction`) and shows an Undo snackbar (undo deletes the just-created receipt).

Validation: non-empty customer, at least one item with price > 0.

### 7.5 Pay Sheet (`pay_sheet.dart`)
Modal bottom sheet with custom numpad (digits, decimal point limited to 2 places, backspace). Shows remaining balance, entered amount (green if valid / red if exceeding balance), and preview of new remaining. Confirm button enabled only for valid amounts. Full payment auto-detected within centavo epsilon.

### 7.6 Customer Detail (`customer_detail_screen.dart`)
Drill-down from grouped tiles. Lists all of a customer's active receipts (same tile layout as Credit Book individual mode), each independently payable, with its own Undo snackbar. Header shows the customer's combined outstanding total. Pull-to-refresh supported. Reached customers with zero remaining show a green "no active debts" state.

### 7.7 Settings (`settings_screen.dart`)
Dark/light toggle (persisted), Settled Debts entry point, and the four backup/restore operations (see §11).

### 7.8 Settled Debts (`settled_debts_screen.dart`)
Read-only list of customers with no outstanding receipts, ordered by last cleared date.

---

## 8. Providers & State Management

### TransactionsProvider (`providers/transactions_provider.dart`)
Owns the Credit Book state.

- `activeTransactions: List<ActiveTransaction>` — receipts with stitched item lines.
- `groupedCustomers: List<GroupedCustomer>` — per-customer aggregates (includes `customerId` for drill-down).
- `loadActiveTransactions()` — two queries: transactions joined with customer names, then all items for those transaction IDs in one `IN (...)` query, stitched in Dart by `transaction_id`.
- `fetchCustomerTransactions(customerId)` — same construction scoped to one customer; used by Customer Detail without disturbing main book state.
- Computed getters: `totalOutstanding`, `totalOverdue`, `overdueCount`.
- Mutations: `processPayment`, `reversePayment`, `deleteTransaction`, `addTransactionWithItemNames` — each reloads state afterwards.

> **Note:** earlier versions serialized items through SQL `GROUP_CONCAT` and split on commas, which corrupted item lists whenever a product name contained a comma. The current two-query stitch has no such failure mode (covered by regression test).

### CustomersProvider
Customer summaries with balances and overdue flags; `getOrCreateCustomer(name)` used by Add Credit; thin pass-through accessors for per-customer transaction/balance queries.

### ThemeProvider
Dark/light persisted to SharedPreferences; loaded synchronously in `main()` before `runApp()` to prevent theme flash.

---

## 9. Database Layer

`DatabaseHelper` (`database/database_helper.dart`) is a singleton. Concurrent callers share a single init via `_initFuture ??=`; `close()` nulls it so the next access reopens (used by raw .db import).

Highlights:

| Method | Purpose |
|--------|---------|
| `insertTransactionWithItems(customerId, items)` | Atomic receipt creation; rounds subtotals and total |
| `getActiveTransactionsWithCustomer({customerId})` | Active receipts + customer name (optionally scoped) |
| `getItemsForTransactions(ids)` | Single `IN (...)` fetch of items for stitching |
| `getGroupedActiveTransactions()` | Per-customer SUM/COUNT/MIN/MAX aggregate incl. `customer_id` |
| `updateTransactionPayment(id, amount)` | Adds payment, clamps, flips status to PAID at threshold |
| `reverseTransactionPayment(id, amount)` | Subtracts payment, clamped to `[0, total]` |
| `checkpoint()` | `PRAGMA wal_checkpoint(TRUNCATE)` before raw .db export |
| `exportBackup()` / `importBackup(data)` | JSON snapshot / transactional restore |

All queries use parameterized arguments. All money parsing goes through `parseMajorToMinor` and clamping through `clampMinor` (integer centavos everywhere; totals are recomputed at the DB boundary).

---

## 10. Utilities

| File | Contents |
|------|----------|
| `utils/money.dart` | `parseMajorToMinor`, `majorToMinor`, `formatMinorPlain`, exact `isFullPayment`, `clampMinor` |
| `utils/app_logger.dart` | `logError(context, error, stack)` / `logInfo` — debug-console logging; replaces the former silent `catch (_) {}` blocks |
| `utils/currency_format.dart` | Cached `NumberFormat.currency(locale: 'fil_PH', symbol: '₱')` |
| `utils/date_format.dart` | Cached full + short date formatters |
| `utils/pay_flow.dart` | Shared pay-with-Undo flow used by Credit Book tiles and Customer Detail |

Money is stored as `INTEGER` centavos (e.g. ₱50.00 → `5000`). Parsing rounds half-up at the third decimal; equality and clamping are exact integer comparisons — no floating-point epsilon is needed.

---

## 11. Backup & Restore

| Operation | Mechanism |
|-----------|-----------|
| Export JSON | Full dump of all eight backup tables (with record counts + corruption checksum; the checksum detects accidents, it is not tamper-proof) → pretty-printed file → share sheet |
| Import JSON | File picker → confirm dialog → validates `app == 'TalaKo'` + required keys → transactional delete-all + re-insert (rollback on any error) → providers reloaded |
| Export raw .db | **WAL checkpoint first**, then copy of the database file → share sheet |
| Import raw .db | Confirm dialog → close connection → overwrite file → reopen lazily → providers reloaded |

The WAL checkpoint guarantees pending journal contents are folded into the main `.db` file, so the exported copy can never miss recent writes.

---

## 12. Error Handling & Logging

- Every provider load/mutation wraps DB calls in `try/catch`, logs via `logError` (tagged context + stack trace in debug builds) and degrades gracefully (empty list / no-op) instead of crashing.
- Import/export failures surface a SnackBar with the cause *and* are logged.
- Async gaps guard with `mounted` / `context.mounted` before touching context.
- `flutter analyze` is clean; regressions are caught by the test suite below.

---

## 13. Testing

Run with `flutter test` (84 tests). Uses `sqflite_common_ffi` so real SQL executes on the host machine, plus widget tests for the Credit Book search/filter/warning flows.

| Suite | Covers |
|-------|--------|
| `test/database_test.dart` | Receipt insertion (incl. item names containing commas), partial→full payment transitions, reversal clamping at 0, grouped query shape (customer_id present), cascade delete, provider item-stitching regression test |
| `test/money_test.dart` | Rounding, centavo epsilon semantics, clamping |
| `test/format_test.dart` | Currency symbol/grouping, date rendering |
| `test/widget_test.dart` | Credit Book search/no-results/filter chips, W1 transcription warning |

Tests wipe the ffi database in `setUpAll` and are safe to run repeatedly.

---

## 14. Known Limitations

| Limitation | Notes |
|------------|-------|
| Money stored as INTEGER centavos | Exact arithmetic; legacy REAL backups are converted on import and during the v7 migration |
| Indexed queries | `transactions(date, customer_id, is_cash_sale, transcribed_to_book)`, `transaction_items(transaction_id)`, `customers(LOWER(TRIM(name)))` |
| No pagination | Whole active set loads into memory |
| Android only | Target market is Android; iOS/web not built |
| Manual backup only | No automatic scheduled backups (offline constraint) |
| English UI only | Tagalog/Bisaya localization is the top roadmap item |

---

## 15. Changelog Summary

| Version | Highlights |
|---------|-----------|
| 2.4.x | Payment bugfix, undo snackbars, search, group-by-customer, scrollable form, drill-down |
| 2.3.0 | English localization, timestamps on tiles |
| 2.2.0 | Price breakdown per tile, removed Prices tab |
| 2.0–2.1 | Utang-first overhaul: receipts model, Pangolekta dashboard, Bayad numpad |
| 1.0 | Initial release: price reference + single-item credits |
| 2.6.0 | Macro Inventory & Kitchen Mode: Stock Watch, dishes, Palengke List, owner consumption, spoilage log, monthly report |
| 2.7.0 | Menu Inventory revision: dish capital/pricing, tap-to-sell with per-tap undo, daily profit goal, unified margin analytics across cash and credit |
| 2.8.0 | Live-feedback pass: End-of-Day recaps + leftovers, A-Z index navigation, compact shelf cards, simplified earnings strip, priceless ingredients |
| 2.9.0 | Simplification release: single unified item status (freshness layer removed), dishes become pure menu items (no ingredient links), Palengke renamed to Shopping List |
| 2.10.0 | UX pass: context-aware Stock FAB (Add Item / New Dish / hidden on List), per-dish tap debounce, plates-always-visible strip, Puhunan-first dish editor |
| 2.10.1 | Output semantics per field feedback: Capital = whole-dish cost; Menu measures OUTPUT (revenue) + per-dish puhunan recovery bar; loss-pricing allowed silently; Tagalog terms removed |
| 2.12.0 | **Menu/Tally feature removed** by owner decision: dishes, tap-sell, tallies, EOD dish recaps and leftovers retired; Stock = Shelf + Shopping List; schema tables retained unused for rollback |
| 2.12.1 | Settlement-day pass: Customer Detail "Mark all as paid" bulk settle; Credit Book swipe-to-settle with exact-restore Undo; Add Credit suggestions ordered by most recent customer; Hot/Cold badge layer removed (statuses are the only signal) |
| 2.12.3 | **Audit fix**: bulk-settle now writes total (was remaining), swipe Undo exact amount, grouped totals correct, dead code removed (ItemsProvider/CustomerTile/ItemTile/orphan DB methods), ShoppingList empty-state fixed, race + epsilon unified, docs synced |
| 2.12.4 | Edit item names on Shelf (history-preserving, case-insensitive, audit hint) |
| 2.13.0 | **Stock workflow (quantity-free)**: 3-step tap Well→Low→Out + Archive, price + stamp on cards, badge counts, A-Z always, Restock all + count-only Share, initial Shelf chooser on Add Item, debounce + Undo |
| 2.17.0 | **Review fixes**: undo revalidation, money-preserving receipt edits, success-gated payments, WAL-safe migrations, backup validation, theme-aware colors, search/error states, release signing + CI, 84 tests (incl. P1 regression suite) |
| 2.16.0 | **Credit-book semantics correction**: global outstanding/overdue include transcribed debt, Transcribed includes paid rows with Paid pill, All open label, grouped/detail remaining consistency, bulk-settle Undo, transcription guards, zero-price lines |
| 2.15.0 | **Physical credit book + polish**: schema v8 transcription flag/timestamp, All/Active/Transcribed filters, long-press mark/unmark with Undo, edit clears mark, backup v8, keyboard-safe sheets, two-decimal display, escaped LIKE search, unified backup filenames, archive/restore confirmations, empty-state actions, Credit Book A–Z |
| 2.14.0 | **Schema v7 refactor**: integer centavo money, nullable customer + owner-use rows, derived status repair, item_id line links, validated raw restore + recovery gate, checksummed backups, first-launch restore, cash sales, Log loss, 4-page onboarding, system theme, Monthly Summary |
> Note: Appendices B-E describe features partially removed in v2.12.0 - kept as release history.

---

## Appendix E - Output Semantics (v2.10.1)

---

## Appendix F - Tally-First Recording (v2.11.0)

Field feedback: the assistant-user is not always in the store, so per-tap recording produced stale data.

| Rule | Detail |
|------|--------|
| Tally = primary flow | "Tally today" button on Menu opens a steppers sheet; saving records ONE settled cash transaction with one stamped line per non-zero dish |
| Tap-sell retained | Card taps still work when someone is present - both paths feed the same summary/recovery/served numbers |
| Undo | Snackbar deletes the whole tally receipt in one action |
| Zero rows skipped | All-zero tallies record nothing |

Field testing showed owners think of **capital as the whole-pot cost** (Chopseuy = 150 to cook) with price **per serving** (25). Per-plate profit math produced nonsense (-125 after one sale).

| Rule | Detail |
|------|--------|
| Strip = OUTPUT | Today strip reports revenue and plates only - no derived profit anywhere |
| Recovery per dish | All-time dish revenue vs whole-batch capital drives a progress bar; at 100% the dish is in pure-kita mode |
| No margin blocks | Any capital/price combination saves; no validation ties them |
| unit_capital retired | Column remains but is never written; recovery uses raw line revenue |

---

## Appendix D — UX Pass (v2.10.0)

| Change | Detail |
|--------|--------|
| Context-aware FAB | MainShell owns a `ValueNotifier<StockSegment>`. Shelf: Add Item sheet. Kitchen: "New Dish" extended FAB opening the editor. Shopping List: FAB hidden (no creation flow; Share lives in the AppBar) |
| Tap debounce | `recordTapSale` swallows same-dish presses inside 350ms (`now` injectable for tests) - accidental double-fires register one plate |
| Strip clarity | Plates count always visible beside profit; sell-snackbar reduced to '+margin profit · Undo' so the strip is the single running total |
| Dish fields reordered | Capital (Puhunan) first, Tinda (selling price) second - puhunan-first matches owner thinking |

---

## Appendix C2 — Unification Release (v2.9.0)

Per field feedback: **one status per item, judged by the owner.**

| Change | Detail |
|--------|--------|
| Freshness removed | `FreshnessStatus`, freshness cycling, demote-on-sale, availability derivation all deleted from UI/logic. Legacy DB columns (`freshness_status`, `perishable`) remain but are no longer written |
| Unified status | Every item (retail or ingredient) cycles Well Stocked -> Running Low -> Out of Stock -> Cold |
| Dishes simplified | Pure menu items: name + Cost(Puhunan) + Selling Price + sales analytics. `dish_ingredients` table retained but unused; picker/availability removed |
| Shopping List | Renamed from Palengke; single unified low/out section (type-independent), out-of-stock first |
| Tabs | Stock = Shelf \| Kitchen(Menu+Ingredients) \| Shopping List. Ingredients tab now cycles stock status like everything else |
| Leftovers kept | Reheat consumption still precedes nothing (no demotion anymore) - purely tracks unsold plates; 'use as ingredient' creates a well-stocked pseudo-item |

---

## Appendix C — Live-Feedback Pass (v2.8.0)

### Schema v5

```sql
CREATE TABLE dish_leftovers (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  dish_id INTEGER NOT NULL,
  qty INTEGER NOT NULL DEFAULT 0,
  disposition TEXT NOT NULL,   -- 'reheat' | 'ingredients' | 'spoiled'
  day TEXT NOT NULL,
  created_at TEXT NOT NULL
);
```

### Behaviors

| Feature | Rule |
|---------|------|
| Auto close-out | First Menu open of a new day computes yesterday's per-dish recap (plates/sales/profit via `dish_id`) and holds it until dismissed; "End Day" button runs the same flow for today |
| Leftovers | Per-dish stepper in close-out sheet. **Reheat**: consumed by next tap-sales BEFORE any fresh demotion. **Ingredient**: ensures pseudo-item `Leftover: <dish>` (ingredientOnly, use_soon). **Spoiled**: spoilage_log entry at capital x qty |
| Strip | Earnings-only: today's profit, plates, [Undo last] and [Reset taps] (deletes today's `is_cash_sale` rows only; credit receipts structurally untouched). Daily Profit Goal removed entirely |
| Price-less ingredients | usage_type = ingredientOnly hides the selling-price field everywhere and stores 0 |
| A-Z navigation | Reusable `AlphabetStrip`: letters without items are hidden; drag jumps grids on Shelf, Ingredients, and the dish editor's ingredient picker (search bar removed there) |
| Compact cards | Shelf grid extent 180->145, tighter spacing - roughly +40% density |
| Editor controls | Long-press item editor now cycles Shelf status AND Freshness directly (root cause of the Palengke ghost bug) |
| Terminology | UI labels: "Cost / Puhunan" and "Selling Price" (DB column `capital` unchanged) |

---

## Appendix B — Menu Inventory Revision (v2.7.0)

Dishes were rethought from recipe-tracker to **profit machine**.

### Schema v4

```sql
ALTER TABLE dishes            ADD COLUMN capital REAL NOT NULL DEFAULT 0;
ALTER TABLE transaction_items ADD COLUMN dish_id INTEGER;
ALTER TABLE transaction_items ADD COLUMN unit_capital REAL NOT NULL DEFAULT 0;
ALTER TABLE transactions      ADD COLUMN is_cash_sale INTEGER NOT NULL DEFAULT 0;
ALTER TABLE transactions      ADD COLUMN deducted_ingredients INTEGER NOT NULL DEFAULT 0;
```

### Rules

| Rule | Detail |
|------|--------|
| Tap = sale | Menu card tap writes an instantly-settled (`PAID`) transaction under the hidden "Cash Sales" customer; per-tap Undo deletes exactly that row |
| unit_capital snapshot | Margins are computed from the puhunan captured at sale time - later capital edits affect only future plates |
| Both channels count | Cash taps and credit dish lines (stamped `dish_id`/`unit_capital` by Add Credit) roll into one Today summary: sales / profit / plates |
| Credit Book stays pure | Every book query excludes `is_cash_sale = 0`; reports INCLUDE cash so karenderia numbers are truthful |
| Deduction demote-only | Selling demotes `fresh -> use_soon`, stamped via `deducted_ingredients`; never upgrades or clears |
| Goal indicator | Daily Profit Goal in Settings; Menu strip shows progress bar and a green "Goal passed!" state |
| Thin margin | Cards show a warning when margin rate < 20% (only once capital is entered) |
| Swipe-serve retired | The deduction-without-sale gesture is gone - serving is always a recorded sale |

---

## Appendix A — Macro Inventory & Kitchen Mode (v2.6.0)

### Schema v3 additions

`items`: `usage_type`, `stock_status`, `freshness_status`, `perishable`, `notes`, `last_status_updated`, `last_restocked`
`transactions`: `dish_id`, `is_owner_consumption`
New tables: `dishes(name UNIQUE, price)` · `dish_ingredients(dish_id, item_id, UNIQUE pair, FK CASCADE)` · `spoilage_log(item_id, estimated_value, note, date)`
Foreign keys are now enforced per connection (`PRAGMA foreign_keys = ON` in `onConfigure`). Backup format bumped to version 3 and restores v2 backups unchanged.

### Design rules

| Rule | Detail |
|------|--------|
| Macro statuses only | Tap-to-cycle; no quantity counting anywhere |
| Freshness cycle order | `fresh → use_soon → frozen → empty_spoiled` - destructive state last (mis-tap safe) |
| Dish availability derived | any ingredient `empty_spoiled` → 🔴 · any `use_soon` → 🟡 · otherwise 🟢 (frozen counts as usable); never stored |
| Deduction is demote-only | serving can move `fresh → use_soon`, never upgrades or clears; manual taps stay source of truth; toggle defaults OFF |
| Owner consumption isolated | flagged transactions are excluded from every credit-book query via `is_owner_consumption = 0`; logged under hidden "Personal Use" pseudo-customer |
| Badges via normalized matching | `LOWER(TRIM(item_name))` against denormalized transaction lines - no risky FK migration |
| No aggregate columns | consumption/spoilage totals computed by SUM over logs |

### New screens

`stock_home_screen.dart` hosts Shelf / Kitchen / Palengke segments inside the Stock tab.
`add_edit_dish_screen.dart`, `owner_use_sheet.dart`, `personal_use_log_screen.dart`; Monthly report lives in Settings.
Add Credit autocomplete merges 🍽️ dish names; dish lines render through the existing receipt tile pipeline.

### Intelligence

Hot (≥5 sales/wk), Cooling (hot last week, ≤2 now), Cold (existed ≥14d, zero sales), New (<7 days). Monthly report aggregates sales/collected/owner-use/spoilage plus top sellers, shareable as text.

Maintenance fixes in this cycle: comma-in-item-name parsing bug eliminated, WAL-safe raw exports, centralized money rounding, error logging, version metadata aligned with releases, documentation rewritten to match code, automated tests introduced.

---

## 16. File Manifest

```
lib/
├── main.dart                              # Entry: prefs preload, providers, routing
├── database/
│   └── database_helper.dart               # Singleton DAO, schema v8 + v1..v8 migrations, backup
├── models/
│   ├── customer.dart
│   ├── customer_summary.dart
│   ├── item.dart
│   ├── spoilage_entry.dart
│   ├── stock_enums.dart
│   ├── transaction.dart
│   └── transaction_item.dart
├── providers/
│   ├── customers_provider.dart            # Minimal: getOrCreate + summaries (legacy)
│   ├── inventory_provider.dart            # Shelf / Shopping / spoilage / reports
│   ├── theme_provider.dart
│   └── transactions_provider.dart         # Book state, item stitching, grouped view
├── screens/
│   ├── add_credit_sheet.dart              # Multi-item credit entry (bottom sheet)
│   ├── add_item_sheet.dart                # Quick item entry (usage type)
│   ├── collections_screen.dart            # Credit Book dashboard
│   ├── customer_detail_screen.dart        # Per-customer drill-down + pay + bulk settle
│   ├── main_shell.dart                    # Bottom nav (Credit Book / Stock / Settings)
│   ├── onboarding_screen.dart             # First-launch tutorial
│   ├── owner_use_sheet.dart               # Personal consumption quick log
│   ├── pay_sheet.dart                     # Numpad payment sheet
│   ├── personal_use_log_screen.dart       # Owner consumption history
│   ├── settled_debts_screen.dart          # Fully-paid history
│   ├── settings_screen.dart               # Theme, settled debts, backup/restore + report
│   ├── shopping_list_screen.dart          # Auto-built shopping list
│   ├── stock_home_screen.dart             # Stock host (Shelf/Shopping)
│   └── stock_watch_screen.dart            # Shelf scan grid + item editor + A-Z strip
├── utils/
│   ├── app_logger.dart
│   ├── currency_format.dart
│   ├── date_format.dart
│   ├── money.dart
│   ├── pay_flow.dart                      # Shared pay-with-Undo flow
│   └── snackbars.dart                     # Auto-dismiss watchdog
└── widgets/
    └── alphabet_strip.dart                # A-Z quick-jump strip

test/
├── database_test.dart                     # Receipt / payment / backup round-trip
├── inventory_test.dart                    # Migration v3, stock cycle, filtering, isolation, reports
├── format_test.dart
├── money_test.dart
└── snackbars_test.dart
```

*Documentation regenerated from source analysis at version 2.17.1.*
