# Technical Specification — Monthly / Yearly Closing Report

- **Target app:** Smart Khata (`smart_khata_app`, `main`, requested as `v3.1.0` — note `pubspec.yaml` / `lib/core/app_info.dart` currently read `1.1.6+8`; DB `schemaVersion = 3`)
- **Scope:** Read-only architecture & UI specification for a **single-screen in-app** Monthly / Yearly Closing Report (**no PDF**, **zero DB schema changes**).
- **Status:** Specification only (no code, tests, or protected files modified).
- **Protected paths untouched:** `android/app/build.gradle.kts`, `lib/core/finance.dart`, `lib/data/**`, `pubspec.lock`, `test/goldens/**`.

---

## 1. Other Income & Related Ledger Types

### Exact storage & sign conventions

All monetary amounts are stored as **integer paisa** (`INTEGER`) in SQLite (`ShopDatabase`, `schemaVersion = 3`, `lib/data/shop_database.dart`).

| Entry Type (`transactions.type`) | Dart Origin | `transactions` Contribution Column | Sign in `transactions` | `cash_movements` | Counted in Profit (`LedgerReport.profit` & `verifyLedger()`)? |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `INCOME` | `CashKind.income` (`postCash`) | `other_income_paisa` | `+amount` | `+amount`, `category = 'Other income'` | **Yes** (`+ other_income_paisa`) |
| `CASH_ADJUSTMENT` | `CashKind.adjustment` (`postCash`) | `cash_adjustment_paisa` | `delta = counted - balance` (`+` or `-`) | `delta`, `category = 'Cash count'` | **Yes** (`+ cash_adjustment_paisa`) |
| `EXPENSE` | `CashKind.expense` (`postCash`) | `expense_paisa` | `+amount` | `-amount`, `category = <picked/trimmed>` | **Yes** (`- expense_paisa`) |
| `INVESTMENT` (cash) | `CashKind.investment` (`postCash`) | `investment_paisa` | `+amount` | `+amount`, `category = 'Investment'` | **No** (owner equity only) |
| `INVESTMENT` (stock) | `postExistingStock` | `investment_paisa` | `+value` | *(none)* | **No** (owner equity only) |
| `WITHDRAWAL` | `CashKind.withdrawal` (`postCash`) | `withdrawal_paisa` | `+amount` | `-amount`, `category = 'Owner'` | **No** (owner equity only) |
| `RECEIVE` | `postReceive` | *(all contribution cols = `0`)* | `0` | `+amount`, `category = 'RECEIVE'` | **No** (settles `account_movements` `-amount`) |
| `PAY` | `postPay` | *(all contribution cols = `0`)* | `0` | `-amount`, `category = 'PAY'` | **No** (settles `account_movements` `+amount`) |
| `ACCOUNT_OPENING` | `createAccount(openingBalancePaisa != 0)` | `account_opening_paisa` | `openingBalancePaisa` (`+` recv / `-` pay) | *(none)* | **No** (equity offset only) |
| `OPENING` | `openShop` | *(all contribution cols = `0`)* | `0` | `+cashPaisa`, `category = 'OPENING'` | **No** (baseline `settings.opening_capital_paisa`) |
| `REVERSAL` | `cancelLatest` / `reverseEntry` | Negated copy of original's contributions (plus cost variance on `cogs_paisa` for stock-only `INVESTMENT` reversals — see §4) | `-original[field]` | Exact negated `cash_movements` | **Yes**, on the reversal's own `local_day` |

### Verification against `verifyLedger()` and `LedgerReport.profit`

- In `lib/data/ledger_commands.dart` lines 11–20:
  ```dart
  int get gross => checkedSigned(
    BigInt.from(amounts['sales_paisa']!) - BigInt.from(amounts['cogs_paisa']!),
  );
  int get profit => checkedSigned(
    BigInt.from(gross) +
        BigInt.from(amounts['other_income_paisa']!) -
        BigInt.from(amounts['expense_paisa']!) -
        BigInt.from(amounts['stock_loss_paisa']!) +
        BigInt.from(amounts['cash_adjustment_paisa']!),
  );
  ```
- In `lib/data/ledger_commands.dart` lines 1641–1653 (`verifyLedger()`):
  ```dart
  final expected =
      BigInt.from(opening) +
      BigInt.from(totals.amounts['account_opening_paisa']!) +
      BigInt.from(totals.amounts['investment_paisa']!) -
      BigInt.from(totals.amounts['withdrawal_paisa']!) +
      BigInt.from(totals.profit);
  if (BigInt.from(balance) + BigInt.from(inventory) + BigInt.from(accountsNet) != expected) {
    throw StateError('Ledger reconciliation failed.');
  }
  ```
- In `lib/data/shop_database.dart` lines 275–285 (`totals()`), the exact same 6 columns (`sales_paisa`, `other_income_paisa`, `cash_adjustment_paisa` minus `cogs_paisa`, `expense_paisa`, `stock_loss_paisa`) are summed.
- **Confirmed:** `Other income` (`INCOME` / `other_income_paisa`) **is already counted** in `LedgerReport.profit`, `totals()`, and `verifyLedger()`.
- **Confirmed:** `RECEIVE`, `PAY`, `ACCOUNT_OPENING`, `OPENING`, `INVESTMENT`, and `WITHDRAWAL` are **strictly excluded** from profit.
- **Existing UI exposure:** `CashTab` (`lib/app/cash_tab.dart:85`) already exposes `CashKind.income` (`"Other income"`) under **Money in**.

---

## 2. Mobiles vs Accessories Split

### How lines distinguish IMEI-tracked vs quantity-tracked products

- **Schema:** `products.tracking_mode` (`TEXT NOT NULL DEFAULT 'QUANTITY' CHECK(tracking_mode IN ('QUANTITY','IMEI'))`, `lib/data/shop_database.dart:1014`).
- **Immutability lock:** `updateProduct()` (`lib/data/shop_database.dart:865–869`) forbids changing `tracking_mode` once a product has **any** `stock_movements` or `imei_units`. Therefore, joining `transaction_lines.product_id = products.id` **retroactively and permanently** classifies every historical sale/return line as:
  - `IMEI` → **Mobiles**
  - `QUANTITY` → **Accessories**
- **Archived products edge case:** `archive(id)` only sets `products.active = 0` (`lib/data/shop_database.dart:897`). Do **not** filter by `p.active = 1` in reporting queries; `JOIN products p ON p.id = l.product_id` preserves archived products and their exact historical `tracking_mode`.
- **Reversals edge case (critical):** `REVERSAL` transactions do **not** duplicate rows in `transaction_lines`. Their line items live on `t.reverses_id`. Any line-level split query **must** join:
  ```sql
  JOIN transaction_lines l
    ON l.transaction_id = COALESCE(t.reverses_id, t.id)
  JOIN products p
    ON p.id = l.product_id
  ```
  and apply the transaction sign multiplier (`-1` for `REVERSAL` of `SALE`, `+1` for `SALE`, `-1` for `SALE_RETURN`, `+1` for `REVERSAL` of `SALE_RETURN`).
- **Zero schema changes needed:** **Confirmed.** Existing `products.tracking_mode`, `transaction_lines`, `transactions.reverses_id`, and `transactions.linked_transaction_id` provide complete data with zero DDL changes.

---

## 3. Returns, Cancellations & Reversals (Date-Range Semantics)

All reporting date boundaries use the fixed **Asia/Karachi (`UTC+05:00`)** ISO calendar day stored in `transactions.local_day` (`YYYY-MM-DD`, e.g. `2026-12-01` to `2026-12-31` inclusive for December 2026, `2026-01-01` to `2026-12-31` inclusive for Year 2026). This matches `filteredHistory(from: ..., to: ...)` and `report(from: ..., to: ...)` (`lib/data/ledger_commands.dart:1516–1582`), which both filter strictly on `t.local_day >= from AND t.local_day <= to` (posting-day basis — cancellations and returns appear on the day they were posted, never mutating past closed periods).

| Type | `sales_paisa` | `cogs_paisa` | `stock_loss_paisa` | Effect on Period `Sales / Cost / Profit` |
| :--- | :--- | :--- | :--- | :--- |
| `SALE` | `+sum(revenue_paisa)` | `+sum(cost_paisa)` | `0` | Increases Gross Sales, COGS, and Gross Profit. |
| `REVERSAL` of `SALE` | `-orig.sales_paisa` | `-orig.cogs_paisa` | `0` | Negates the original sale on the reversal's `local_day`. Avoids inflated gross sales when both are in the same range; properly adjusts the reversal's month when cross-period. |
| `SALE_RETURN` (`RESTOCK`) | `-refund` | `-restoredCost` | `0` | Reduces net sales and COGS; profit reverses by `-(refund - restoredCost)`. |
| `SALE_RETURN` (`DAMAGED_LOSS`) | `-refund` | `-restoredCost` | `+restoredCost` | Reduces net sales and COGS by the return, **and** charges `+restoredCost` to `stock_loss_paisa`. Net profit impact is `-refund`. **Do not** double-subtract `restoredCost` in the Accessories/Mobiles profit column! |
| `REVERSAL` of `SALE_RETURN` | `+orig.refund` | `+orig.restoredCost` | `-orig.stock_loss_paisa` | Restores original sale contribution on the reversal's `local_day`. |
| `PURCHASE_RETURN` | `0` | `sum(removedCost - refund)` | `0` | **Cost variance only** (see §4). Zero sales impact. |
| `REVERSAL` of `PURCHASE_RETURN` | `0` | `-orig.cogs_paisa` | `0` | Negates that cost variance on the reversal's `local_day`. |
| `REVERSAL` of stock-only `INVESTMENT` | `0` | `sum(removedValue - origValue)` | `0` | **Cost variance only** (see §4). Zero sales impact. |

**Avoiding double-counting / inflated gross sales:**
- Reporting **net sales** (`SALE - SALE_REVERSAL - SALE_RETURN + SALE_RETURN_REVERSAL`) guarantees `Sales_mobiles + Sales_accessories == transactions.sales_paisa`.
- If the UI shows a `Returns` row/sub-line in the Sales & Gross Profit card when non-zero, it should be strictly informational (e.g. `Gross sales` vs `Less: Returns` summing to `Net sales`), never subtracted a second time. For simplicity and consistency with `LedgerReport`, displaying **Net sales** per column with an optional muted `Returns: −X` caption underneath (when `SALE_RETURN` net total != 0) is cleanest and eliminates any risk of double-counting.

---

## 4. Exact Profit Reconciliation Equation

Target equation to verify to the **single paisa**:

```text
Net profit == (Mobiles profit + Accessories profit) + Other income − Expenses − Stock loss ± Cash difference
```

### Exact finding: **2 edge-case discrepancies found in `cogs_paisa`**

For ordinary months/years containing only `SALE`, `SALE_RETURN`, `INCOME`, `EXPENSE`, `STOCK_LOSS`, `CASH_ADJUSTMENT`, and their `REVERSAL`s, the equation holds **to the single paisa** with `SUM(transactions.sales_paisa - transactions.cogs_paisa) == Mobiles profit + Accessories profit`.

**However**, two legitimate ledger operations write directly to `transactions.cogs_paisa` with **no** `sales_paisa`:

1. **`PURCHASE_RETURN` (and its `REVERSAL`)** — `lib/data/ledger_commands.dart:1342, 1396`:
   - Posts `cogs_paisa = totalVariance = sum(removedCost - refund)` when:
     - a weighted-average `QUANTITY` product's current average cost differs from the original purchase `unit_price_paisa`, **or**
     - a freighted `IMEI` unit is returned (since `refund = unit_price_paisa` excludes allocated freight, while `removedCost = imei_units.cost_paisa` includes freight).
2. **`REVERSAL` of stock-only `INVESTMENT` (Existing stock added)** — `lib/data/ledger_commands.dart:802, 818–820`:
   - Posts `cogs_paisa = totalVariance = sum(removedValue - origValue)` when a `QUANTITY` product's weighted-average cost changed between `postExistingStock` and `reverseEntry`.

### Guaranteed reconciliation formula (to the single paisa for ALL possible months/years)

Compute:
- `mobiles` = sum over `SALE`, `SALE_RETURN`, and their `REVERSAL`s where `p.tracking_mode = 'IMEI'`:
  - `sales = sum(sign * l.revenue_paisa)`
  - `cost  = sum(sign * l.cost_paisa)`
  - `profit = sales - cost`
- `accessories` = same query where `p.tracking_mode = 'QUANTITY'`.
- `costVariance = report.amounts['cogs_paisa'] - (mobiles.cost + accessories.cost)`
  - Equivalently, the exact sum of `cogs_paisa` from `PURCHASE_RETURN`, its `REVERSAL`, and stock-only `INVESTMENT` `REVERSAL`s in the window.
  - Because `report.amounts['sales_paisa'] == mobiles.sales + accessories.sales` always holds, we have the mathematical identity:
    ```text
    Gross profit
      == report.amounts['sales_paisa'] - report.amounts['cogs_paisa']
      == mobiles.profit + accessories.profit - costVariance
    ```
  - And therefore:
    ```text
    Net profit (== LedgerReport.profit == verifyLedger() delta)
      == (mobiles.profit + accessories.profit)
         - costVariance          // shown ONLY when != 0 ("Cost adjustments")
         + other_income_paisa
         - expense_paisa
         - stock_loss_paisa
         + cash_adjustment_paisa
    ```
- In unit tests, assert **both**:
  1. `mobiles.sales + accessories.sales == report.amounts['sales_paisa']`
  2. `mobiles.cost + accessories.cost + costVariance == report.amounts['cogs_paisa']`
  3. `(mobiles.profit + accessories.profit) - costVariance + otherIncome - expenses - stockLoss + cashAdj == report.profit`
  4. When `costVariance == 0`, the original equation holds identically without an extra row.

---

## 5. Expenses Breakdown

### How categories are stored

- There is **no** separate `expense_categories` table. Categories are stored as free-text in `cash_movements.category` (`TEXT NOT NULL`, no `CHECK` constraint).
- `CashPage` (`lib/app/cash_page.dart:617–625`) currently offers 7 picker options:
  `'Rent'`, `'Electricity'`, `'Transport'`, `'Household'`, `'Repairs'`, `'Other'`, `'Services'`.
- Historical databases or older flows may contain other trimmed strings (including `'Owner'` if an expense was ever tagged that way).
- **Critical filter:** `WITHDRAWAL` entries **also** write `cash_movements.category = 'Owner'` (`lib/app/cash_page.dart:132`). You **must** filter on `t.expense_paisa != 0` (not `m.category`), so:
  ```sql
  SELECT m.category AS category,
         SUM(-m.signed_amount_paisa) AS amount_paisa
  FROM cash_movements m
  JOIN transactions t ON t.id = m.transaction_id
  WHERE t.expense_paisa != 0
    AND (? IS NULL OR t.local_day >= ?)
    AND (? IS NULL OR t.local_day <= ?)
  GROUP BY m.category
  HAVING SUM(-m.signed_amount_paisa) != 0
  ORDER BY amount_paisa DESC, m.category ASC
  ```
- **Why this reconciles exactly:**
  - `EXPENSE`: `t.expense_paisa = +X`, `m.signed_amount_paisa = -X` → `-m.signed_amount_paisa = +X`.
  - `REVERSAL` of `EXPENSE`: `t.expense_paisa = -X`, `m.signed_amount_paisa = +X` → `-m.signed_amount_paisa = -X`.
  - Sum of all returned rows equals `report.amounts['expense_paisa']` **to the single paisa**.
  - Historical `'Owner'` expenses (if any exist with `t.expense_paisa != 0`) are preserved and shown honestly; `WITHDRAWAL` rows (`t.expense_paisa = 0`) are strictly excluded.

---

## 6. Shop Position & Owner Flow

### Existing queries

| Metric | Source Query | Period-scoped or Snapshot? |
| :--- | :--- | :--- |
| **Cash** | `db.cash()` (`SUM(cash_movements.signed_amount_paisa)`) | **As of today** (no historical snapshot table) |
| **Stock at cost** | `db.stock()` (`SUM(stock_movements.value_delta_paisa)`) | **As of today** (no historical snapshot table) |
| **To get (Receivables)** | `db.accountsOverview(includeArchived: true).totalReceivablesPaisa` | **As of today** (archived accounts included so open balances are never hidden) |
| **To give (Payables)** | `db.accountsOverview(includeArchived: true).totalPayablesPaisa` | **As of today** (archived accounts included) |
| **Owner invested** (cash + existing stock) | `report.amounts['investment_paisa']` (optionally split into `ownerStock = db.contributedStock(from, to)` and `ownerCash = investment_paisa - ownerStock`) | **Selected period** (`local_day` range) |
| **Owner withdrew** | `report.amounts['withdrawal_paisa']` | **Selected period** (`local_day` range) |

### Past-period labeling rule

Until Month Open/Close snapshot tables exist (deferred out of scope), **Shop Position** numbers (`Cash`, `Stock at cost`, `To get`, `To give`) can **only** be shown **"As of today"** when viewing any past month or year.
- Current month/year: subtitle `"As of today"` (optional, clear).
- Past month/year (i.e. `range.end < karachiToday`): **mandatory** visible label `"As of today"` (e.g. badge/subtitle on Card 4 header) so the owner never confuses current cash/stock/udhaar with December 31 / year-end balances.
- `Owner invested` and `Owner withdrew` **are** exact for the selected month/year because they read `transactions` filtered by `local_day`.

---

## 7. Proposed Single-Screen UI & Navigation Spec

### Period Selector Recommendation

**Recommendation:** Make the **Closing Stepper (`Month | Year` + `< Dec 2026 >`)** the **primary** control on `Reports`, and keep quick ranges (`Today / Yesterday / 7d / 30d / Custom`) cleanly tucked under a compact secondary mode toggle (e.g., segmented control: `Month | Year | Custom` or a compact overflow/chip row).

Why:
- Monthly / Yearly closing is the core mental model for shop owners reviewing profit and reconciling the drawer.
- Preserving `Today / Yesterday / 7d / 30d / Custom` as quick presets avoids regressing existing tests and day-to-day checks while keeping the default view uncluttered.
- **RTL-safe stepper chevrons:** Use `Icons.chevron_left` / `Icons.chevron_right` only with `Icon` auto-mirroring (`Icons.chevron_left` doesn't mirror automatically; prefer `Icons.arrow_back_ios_new` / `Icons.navigate_before` / `Icons.navigate_next` which set `matchTextDirection: true` in Flutter, or wrap directional icons properly) so Previous/Next mirror naturally in RTL.
- Disable the **Next (`>`)** button when already on the current Asia/Karachi month or year.

### v3.1 UI Rules Checklist

- Whole-rupee UI display (`wholeRupees: true` via `roundedRupees()`) with **exact integer paisa math underneath**.
- **No repeating `PKR`** inside dense table cells (show `PKR` once in header/caption or on the hero figure; use `AmountText(..., currency: '')` inside mini-table columns).
- **No charts**.
- **0 `FontWeight.w600`** in `lib/` (enforced by `test/font_weight_test.dart`; use `AppTokens.weightRegular`, `AppTokens.weightMedium`, `AppTokens.weightBold`).
- **0 `"bulk"`** anywhere in `lib/` (per `test/imei_ui_test.dart:325`).
- Directional layout APIs only (`EdgeInsetsDirectional`, `AlignmentDirectional`).
- Single-line tabular amounts (`FontFeature.tabularFigures()`, `softWrap: false`, `FittedBox(fit: BoxFit.scaleDown)`).
- Responsive at 320–360 dp widths and 100%–200% text scale.

### The 4 Cards

1. **Card 1 — Hero: Net Profit**
   - Label: `Net profit` (plus period caption, e.g. `December 2026` or `Year 2026`).
   - Hero amount: `AmountText(report.profit, size: AppTokens.heroAmount, wholeRupees: true, textAlign: TextAlign.start)`.
   - **Margin % pill** (inline next to label or hero when `netSales > 0`):
     - Compute with integer math (no `double` drift for rounding):
       `marginTenths = (BigInt.from(report.profit) * BigInt.from(1000) ~/ BigInt.from(netSales))` (half-up) → e.g. `14.2%`.
     - Hidden (or `"—"`) when `netSales <= 0`.

2. **Card 2 — Sales & Gross Profit Mini-Table**
   - Columns: *(Row label)* | `Mobiles` | `Accessories` | `Total`
   - Unit header note: `Amounts in PKR` (no repeated `PKR` prefix in cells).
   - Rows:
     - `Sales` (net of returns & reversals) — if `returnsTotal != 0`, show subtle caption or sub-row `Returns` (informational, labeled so it is clear `Sales` is already net).
     - `Cost` (COGS)
     - `Gross profit` (bold/medium separator row)
     - If `costVariance != 0` (from `PURCHASE_RETURN` / stock-only `INVESTMENT` reversal): show footnote/row `Cost adjustments` so the table sums cleanly to Card 3's `Gross profit`.

3. **Card 3 — Income, Expenses & Adjustments → Net Profit**
   - `Gross profit` (from `report.gross`, exact match to Card 2 Total + any `costVariance`)
   - `Add: Other income` (always shown or shown when non-zero; recommend showing when non-zero or as `0` if clarifying)
   - `Less: Expenses` — **expandable** row (`InkWell` / `ExpansionTile` with ≥ 48 dp touch target and chevron):
     - Collapsed: shows total `−expenses`.
     - Expanded: lists each non-zero category from `cash_movements` (where `t.expense_paisa != 0`) sorted descending by amount, including any historical `'Owner'` expense category if present.
   - `Less: Stock loss` *(shown only when `stock_loss_paisa != 0`)*
   - `Cash difference` *(shown only when `cash_adjustment_paisa != 0`, signed `+`/`−`)*
   - Divider + **`Net profit`** (matches Card 1 hero to the single paisa).

4. **Card 4 — Shop Position & Owner Flow (separate from profit)**
   - Header: `Shop position` + badge/label **`As of today`** (always shown for past periods; recommended always for clarity).
   - Rows:
     - `Cash` (`db.cash()`)
     - `Stock at cost` (`db.stock()`)
     - `To get (Receivables)` (`overview.totalReceivablesPaisa`, shown if non-zero)
     - `To give (Payables)` (`-overview.totalPayablesPaisa`, shown if non-zero)
     - *(Optional net line: `Shop value = Cash + Stock + To get − To give`, matching existing `Current shop value`.)*
   - Divider + **Period Owner Flow footer** (`Selected period` caption):
     - `Owner invested` (`report.amounts['investment_paisa']`, or expandable into `Cash added` + `Existing stock added`)
     - `Owner withdrew` (`-report.amounts['withdrawal_paisa']`)
   - Primary footer link: **`View transactions`** (`ActionRow` opening `_ReportHistoryPage(db: db, initialRange: range)` pre-filtered to the exact month/year `Asia/Karachi` range).

---

## 8. Implementation Plan (Zero Schema Changes)

### Where query helpers should live

Because `lib/data/**` is in `PROTECTED_PATHS` (and requires zero schema/write changes), **keep all new read-only closing report query helpers in `lib/app/reports/closing_report_queries.dart`** (following the exact pattern already established by `RedesignQueries` in `lib/app/redesign_models.dart`).

> If the owner later approves adding them to `lib/data/`, `ClosingReportQueries` can be moved cleanly with no API changes.

### Exact files to create / edit

| Action | File | Purpose |
| :--- | :--- | :--- |
| **Create** | `lib/app/reports/closing_report_models.dart` | Immutable DTOs (`ClosingPeriodMode`, `ClosingPeriod`, `CategorySplitRow`, `ExpenseBreakdownRow`, `ClosingReportData`, integer `marginTenths` helper, `Asia/Karachi` month/year `DateTimeRange` builder). |
| **Create** | `lib/app/reports/closing_report_queries.dart` | Read-only SQLite queries using `db.customSelect(...)` and existing `db.report(...)`, `db.cash()`, `db.stock()`, `db.accountsOverview(includeArchived: true)`, `db.contributedStock(...)`. Handles `COALESCE(t.reverses_id, t.id)`, `tracking_mode` split, `costVariance`, and `t.expense_paisa != 0` category breakdown. |
| **Create** | `lib/app/reports/closing_report_cards.dart` | Stateless widgets for the 4 cards (Hero, Sales & Gross Profit mini-table, Income/Expenses/Adjustments with expandable expense breakdown, Shop Position + Owner Flow footer), strictly obeying v3.1 rules. |
| **Edit** | `lib/app/reports_page.dart` | Integrate the `Month | Year` closing stepper (`< Dec 2026 >`) alongside existing quick ranges, render the 4 cards, and keep `View transactions` linked to `_ReportHistoryPage(initialRange: range)`. |
| **Optional** | `lib/l10n/app_en.arb` + run `python3 tool/generate_redesign_strings.py` | Only if adding new `R.*` strings (recommended for RTL/localization readiness). |
| **Create** | `test/closing_report_test.dart` | Comprehensive unit + widget tests proving exact paisa reconciliation and v3.1 UI rules. |
| **Review/Update** | `test/remaining_flows_test.dart`, `test/returns_ui_test.dart`, `test/v3_trade_return_ui_test.dart` | Update only assertions coupled to old label text (e.g. `'Current shop value'` / `'Stock losses'`) if labels are renamed. |

### Required tests (`test/closing_report_test.dart`)

1. **Exact reconciliation — standard month:**
   - Mix of `IMEI` (Mobiles) and `QUANTITY` (Accessories) sales, `INCOME` (Other income), multi-category `EXPENSE`, `STOCK_LOSS`, positive & negative `CASH_ADJUSTMENT`, `RECEIVE`, `PAY`, `ACCOUNT_OPENING`, `INVESTMENT`, and `WITHDRAWAL`.
   - Assert `mobiles.sales + accessories.sales == report.amounts['sales_paisa']`, `costVariance == 0`, `(mobiles.profit + accessories.profit) + otherIncome - expenses - stockLoss + cashAdj == report.profit`, and `RECEIVE`/`PAY`/`ACCOUNT_OPENING`/`INVESTMENT`/`WITHDRAWAL` contribute **0** to profit.
2. **Archived products:**
   - Sell an `IMEI` phone and a `QUANTITY` accessory, archive both, and verify they remain accurately split in the closing report.
3. **Returns, cancellations & cross-month reversals:**
   - `SALE` in Nov reversed in Dec (verifies `COALESCE(t.reverses_id, t.id)` negation on Dec's `local_day`).
   - `SALE_RETURN` with `RESTOCK` and `DAMAGED_LOSS` (verifies `stock_loss_paisa` is not double-counted).
   - `PURCHASE_RETURN` with weighted-average cost variance AND freighted `IMEI` return (verifies `costVariance != 0` still reconciles to the single paisa).
   - `REVERSAL` of stock-only `INVESTMENT` with weighted-average cost variance (verifies exact reconciliation).
4. **Expenses breakdown:**
   - Multiple categories + historical `'Owner'` `EXPENSE` + `WITHDRAWAL` (`category = 'Owner'`) + reversed `EXPENSE`.
   - Assert `'Owner'` expense appears, `WITHDRAWAL` does **not**, reversed amount nets cleanly, and sum of category rows equals `report.amounts['expense_paisa']` to the single paisa.
5. **Asia/Karachi boundary test:**
   - Transactions at `2026-11-30T19:05:00Z` (`2026-12-01` PKT) land in **Dec 2026**, not Nov 2026.
6. **Widget tests:**
   - Stepper `<` / `>` moves months/years and disables `>` on current period; RTL directional rendering.
   - `"As of today"` badge visible on past months/years.
   - Tapping `Expenses` expands category breakdown.
   - `View transactions` opens history pre-filtered to that month/year.
   - No horizontal overflow at 320 dp width and 200% text scale.
   - Existing guard tests continue to pass (`test/font_weight_test.dart`, `bulk` check).
