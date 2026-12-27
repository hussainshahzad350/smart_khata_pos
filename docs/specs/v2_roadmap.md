# Smart Khata v2 — Architecture & Rollout Plan

> **Branch:** `docs/v2-roadmap-spec` | **Status:** Proposed Spec (no code or schema edits yet)
> **Scope Constraint:** Everything lives strictly inside Smart Khata's existing 5-tab navigation (**Home, Stock, Cash, History, More**). Zero new bottom tabs, zero standalone mini-apps, and zero changes to core offline/PKR-paisa/Asia-Karachi invariants.
> **Rollout Order:** **Phase A → Phase B → Phase C** (IMEI-based mobile stock ships strictly last).

---

## 1. Rollout Overview & Guardrails

| Phase | Scope | DB Schema | Protected Paths Touched (With Owner Approval) |
|---|---|---|---|
| **Phase A** | Deep Navy brand palette, Home hero card alignment, `Existing stock added` activity subtitle | **v1 (zero DB changes)** | `test/goldens/**` (Windows re-baseline only) |
| **Phase B** | Linked returns (`SALE_RETURN`, `PURCHASE_RETURN`) & non-latest cash-op reversals | **v1 → v2** (recommended single migration)* | `lib/data/` |
| **Phase C (Last)** | IMEI-based mobile stock (`imei_units`) + offline 1D barcode scanner (`mobile_scanner`) | **v2** (already migrated, or `2 → 3` if split)* | `lib/data/`, `pubspec.yaml`, `pubspec.lock`, `android/app/build.gradle.kts` (if needed) |

> **\*Schema Timing Note:** In v1 (`lib/data/shop_database.dart`), `transactions` enforces `CHECK(type IN (...))` without `SALE_RETURN`/`PURCHASE_RETURN` and `reverses_id TEXT UNIQUE` (1-to-1 only). Therefore **Phase B requires a schema migration** for partial/linked returns. **Recommended:** run **one single `schemaVersion: 1 → 2` migration** at Phase B that introduces both the Phase B return columns/types and the dormant Phase C `tracking_mode`/`imei_units` tables (so the shop phone undergoes only **one** production DB migration total). Alternatively, split into `1 → 2` (Phase B) and `2 → 3` (Phase C) if the owner prefers deferring IMEI DDL entirely until Phase C.

**Non-Negotiable Invariants Preserved Across All Phases:**
- **PKR integer paisa** (`int` + `BigInt` intermediates in `lib/core/finance.dart`); never `double`.
- **100% offline**, single-device SQLite ledger, `Asia/Karachi (UTC+05:00)` day bucketing.
- **Immutable append-only ledger:** posted transactions are never mutated or deleted; `verifyLedger()` enforces `Cash + Stock == OpeningCapital + Investment - Withdrawal + Profit` after every write.
- **Customer receipt privacy:** `ReceiptData` and exported PNG/text receipts never expose cost, profit, freight, stock count, cash balance, internal IDs, or private notes.
- **Typography & layout:** no hardcoded colors/font sizes, zero `FontWeight.w600`, directional padding (`EdgeInsetsDirectional`), >= 48×48 dp touch targets, zero overflow at 320–360 dp widths and 200% text scale.

---

## 2. Phase A — Brand Color & Home/History Polish (Zero DB Changes)

### A1. Color System — Option 1: Deep Navy
Replace the indigo/purple palette in `lib/app/design/tokens.dart` (`VisualTokens`, `AppTokens`, `KhataTokens`, `KhataPalette`) and `lib/app/design/theme.dart`:

| Token Role | Light (`KhataPalette(dark: false)`) | Dark (`KhataPalette(dark: true)`) | Usage |
|---|---|---|---|
| **Primary (fill / actions)** | `#1B365D` | `#2E5B9A` | `FilledButton` background, primary CTA fill (`+ Sell`), focus accents |
| **Hero Gradient** | `#1B365D` → `#24477A` | `#1D3B66` → `#152B4C` | Home hero card (`LinearGradient`, top-left → bottom-right) |
| **Soft Tint (`info` / `accentTint`)** | `#E6ECF5` | `#1E304B` | Active bottom-nav indicator, receipt total band, subtle badges |
| **Brand Text (`brandText` / compat `violet`)** | `#1B365D` | `#8BB6F0` | Wordmark `"Khata"`, `OutlinedButton` border/text (`+ Buy`), `TextButton`, active nav icon/label |
| **Canvas** | `#F4F6FA` | `#0D131D` | Scaffold background, input fill |
| **Surface** | `#FFFFFF` | `#151E2D` | Cards, AppBar, NavigationBar, sheets, dialogs |
| **Border / Divider** | `#E1E6EF` | `#253248` | Card borders, row hairlines, input outlines |
| **Primary Text (`ink`)** | `#121A28` | `#F1F5FA` | Headings, body, amounts |
| **Muted Text (`grey`)** | `#5B657A` | `#95A3BA` | Captions, dates, secondary labels |
| **Positive (Cash In / Profit)** | `#1F7A4D` (tint `#E6F3EC`) | `#83DAAD` (tint `#193F2E`) | Strictly cash in & profit |
| **Danger (Loss / Cancellations)** | `#BB263D` (tint `#FDE8EB`) | `#FFA0B0` (tint `#492332`) | Strictly loss, cancellations, destructive errors |
| **Caution (Cash Out / Warnings)** | `#B45309` (tint `#FFF2E5`) | `#FFCE80` (tint `#43331E`) | Purchases, cash outflow, low-stock/below-cost banners |

**Implementation Details:**
- Add a palette-aware `primaryButton` getter (`dark ? Color(0xff2e5b9a) : Color(0xff1b365d)`) and `heroGradient` (`LinearGradient`) to `KhataPalette`. Update `khataTheme()` (`filledButtonTheme`) and `HomeRedesign` (`+ Sell` button) to use `p.primaryButton` instead of static `AppTokens.primary`.
- Paint the Home hero card using `Ink(decoration: BoxDecoration(gradient: p.heroGradient, borderRadius: BorderRadius.circular(12)))` inside `Material(type: MaterialType.transparency)` so ripple feedback stays intact over the gradient.
- Sync native brand surfaces: `VisualTokens.splashFill` → `#1B365D`, `android/app/src/main/res/values/splash_colors.xml`, `ic_launcher_background.xml`, and `assets/branding/*.png` (via `scripts/generate-branding.cjs`).

**WCAG AA Contrast Audit (Mathematically Verified — All >= 4.5:1):**

| Pair | Light Ratio | Dark Ratio | Result |
|---|---|---|---|
| `#FFFFFF` on Primary (`#1B365D` / `#2E5B9A`) | **12.12:1** | **6.82:1** | PASS |
| `#FFFFFF` on Hero start → end | **12.12:1 → 9.30:1** | **11.23:1 → 14.17:1** | PASS |
| `onHeroMuted` (80% white) on Hero (worst stop) | **6.61:1** | **7.83:1** | PASS |
| `onHeroStatLabel` (95% white) on `heroPanel` (14% white over Hero) | **5.88:1** | **6.85:1** | PASS |
| Primary Text (`ink`) on Surface / Canvas | **17.44:1 / 16.12:1** | **15.28:1 / 17.00:1** | PASS |
| Muted Text (`grey`) on Surface / Canvas | **5.85:1 / 5.41:1** | **6.55:1 / 7.29:1** | PASS |
| Brand Text on Surface / Soft Tint | **12.12:1 / 10.21:1** | **8.00:1 / 6.36:1** | PASS |
| Positive / Danger on Surface | **5.32:1 / 6.07:1** | **10.03:1 / 8.69:1** | PASS |

### A2. Home Hero Card Alignment (`lib/app/home_redesign.dart`)
1. **Header Row (`Al-Fajar Mobiles` vs. `Sun, 27 Dec 2026 >`):**
   - Group `date` + `chevron_right` inside a `Row(mainAxisSize: MainAxisSize.min)` pinned to the trailing edge of the header `Row` (`Expanded` for `business`, `SizedBox(width: 8)`, `Flexible` for the date+chevron group), trimming the trailing optical padding of `Icons.chevron_right` (`visualDensity` / `Transform.translate` or exact alignment) so `Sun, 27 Dec 2026 >` sits flush-right with the card's 16 dp edge and aligns on the same vertical centerline as `Al-Fajar Mobiles`. At 200% text scale (`large`), allow clean vertical stacking or right-aligned wrap without overflow.
2. **Stat Bar Spacing (Profit Eye Icon vs. `STOCK AT COST`):**
   - Currently all 3 stat columns sit in equal `Expanded` slots with **0 dp gutter**, and the eye icon sits at `labelWidth + 4` with only 18 dp reserved — causing it to crowd `STOCK AT COST` on 320–360 dp screens.
   - **Fix:** Insert explicit `const SizedBox(width: 12)` gutters between the 3 stat columns (`col1`, gap `12`, `col2`, gap `12`, `col3`), reserve `end: 22` dp inside the Profit label slot for the 14 dp eye icon, and compute the `PositionedDirectional` eye offset from `(bounds.maxWidth - 24) / 3 + 12` so the 48×48 dp touch target remains centered over the eye icon with clear visual breathing room before `STOCK AT COST`.

### A3. `Existing stock added` Activity Subtitle (`lib/app/redesign_models.dart`)
- In `RedesignQueries.activity()`, detect existing-stock investments (`type == 'INVESTMENT' && ls.isNotEmpty && cash == null`) and format them identically to `STOCK_LOSS` / `SALE`:
  - **1 product added:** `<Product Name> × <qty> · <time>` (e.g., `USB-C Cable × 5 · 2:15 PM`)
  - **2+ products added:** `<First Product> + N more · <time>` (e.g., `USB-C Cable + 2 more · 2:15 PM`)
- Update `test/investment_activity_test.dart` to assert both single-product and multi-product subtitle formats on Home and History.

---

## 3. Phase B — Linked Returns & Reversals (Append-Only Ledger)

### B1. UX Placement (Inside Existing `TransactionDetail`)
- **Latest effective entry:** Retain the fast one-step red **`Cancel entry`** action (exact-inverse `REVERSAL` via `cancelLatest()`).
- **Older effective entries:** Replace the passive *"Only latest can be cancelled"* dead-end in `TransactionDetailScreen` with a compact **`Return / Reverse`** action (visible when the entry is eligible and not already fully reversed/returned) that opens a guarded bottom sheet (`ReturnOrReverseSheet`, reusing `ConfirmSheet` patterns):
  - **Cash ops (`EXPENSE`, `INVESTMENT` cash-only, `WITHDRAWAL`, `INCOME`):** Reversal confirmation sheet with required reason. Blocked with exact available cash message if reversing would make `cash < 0`. *(Note: `CASH_ADJUSTMENT` and `OPENING` remain non-reversible on older entries; stock-only `INVESTMENT` existing-stock reversal additionally checks `currentQty >= addedQty`.)*
  - **Sales (`SALE`):** Line-item return sheet showing each item with its **remaining returnable qty**, a `0..remaining` stepper (supports full or partial return across 1 or more lines), a per-line/sheet disposition toggle (**"Return to stock"** vs. **"Damaged / Loss"**), computed cash refund total, and required reason.
  - **Purchases (`PURCHASE`):** Line-item return sheet showing each item with `maxReturnable = min(remainingOnPurchase, currentStockQty)`. If `currentStockQty == 0` or user attempts to exceed `currentStockQty`, block clearly with the exact remaining stock count (e.g., *"Only 2 pieces currently in stock — cannot return 3."*).
- **Real-World Shop Policy (Enforced in UI Copy & Workflow):**
  - **Opened-box phone buybacks** are recorded as a normal new **`+ Buy` (`Used`)**, **NOT** a `SALE_RETURN`.
  - **Customer exchanges** are recorded as **`SALE_RETURN` + new `+ Sell`** (no separate Exchange tab or screen).

### B2. Append-Only Ledger & Accounting Math (`verifyLedger()` Exact Balance)
Every return appends a new immutable `transactions` row (`type = 'SALE_RETURN'` or `'PURCHASE_RETURN'`) linked to the original via `linked_transaction_id` (non-unique, enabling multiple partial returns), with child `transaction_lines` referencing `original_line_id`.

1. **Older Cash-Op Reversal (`type = 'REVERSAL'`, `reverses_id = originalId`):**
   - Guard: `original` not already reversed; `cash() + inverseCash >= 0`.
   - Appends exact negative contribution (`expense_paisa`, `investment_paisa`, `withdrawal_paisa`, or `other_income_paisa`) and inverse `cash_movements`.
   - `verifyLedger()`: `ΔCash = -c`, `ΔRHS = -c` → **exact match**.

2. **`SALE_RETURN` (qty `q` of original line with unit price `p_s`, remaining snapshotted cost `C_rem` across `q_rem`):**
   - Guard: `1 <= q <= q_rem`; `cash() >= refund` where `refund = q * p_s`.
   - Snapshotted cost to restore: `c = (q == q_rem) ? C_rem : stockCost(C_rem, q_rem, q)` (exact depletion on final returned piece; for Phase C IMEI units, exact `SUM(unit.cost_paisa)`).
   - **Disposition = `RESTOCK` ("Return to stock"):**
     - `cash_movements`: `-refund`
     - `stock_movements`: `+q`, `+c` (updates `product_balances`)
     - `transactions`: `sales_paisa = -refund`, `cogs_paisa = -c`
     - Check: `Δ(Cash + Stock) = -refund + c == ΔProfit = (-refund) - (-c)` → **exact match**.
   - **Disposition = `DAMAGED_LOSS` ("Damaged / Loss"):**
     - `cash_movements`: `-refund`
     - `stock_movements`: **none** (defective item never re-enters sellable stock)
     - `transactions`: `sales_paisa = -refund`, `cogs_paisa = -c`, `stock_loss_paisa = +c`
     - Check: `Δ(Cash + Stock) = -refund + 0 == ΔProfit = (-refund) - (-c) - (+c) = -refund` → **exact match**, and Reports transparently show the defective loss in Stock Loss while net profit over the full buy→sell→damaged-return cycle equals `-c`.

3. **`PURCHASE_RETURN` (qty `q` of original purchase line at unit price `p_b`):**
   - Guard: `1 <= q <= remainingOnPurchase` AND `q <= currentStockQty` (block with exact remaining stock count).
   - Cash refunded by supplier: `refund = q * p_b` (`cash_movements: +refund`).
   - Stock value removed: for `QUANTITY` products, `v_rem = stockCost(currentValue, currentQty, q)` (guarantees `product_balances` satisfies `quantity >= 0`, `value >= 0`, and `quantity == 0 => value == 0`); for Phase C `IMEI` units, `v_rem = SUM(unit.cost_paisa)`.
   - Variance `diff = v_rem - refund` (zero when freight = 0 and no intervening cost change; non-zero if purchase freight was unrefunded or weighted average shifted): booked to `cogs_paisa = diff` (signed cost adjustment) so `Δ(Cash + Stock) = +refund - v_rem == -diff == ΔProfit` → **exact match**.

4. **History, Receipts & Reports Integration:**
   - History filter chips: `SALE_RETURN` appears under **Sales**, `PURCHASE_RETURN` under **Purchases** (via `COALESCE(o.type, t.type)` + type mapping).
   - Transaction numbering: `SR001` (`SALE_RETURN`), `PR001` (`PURCHASE_RETURN`).
   - `TransactionDetail` shows bidirectional links: *"Linked returns (1)"* on original entries and *"View original S014"* on return entries.
   - `ReceiptData` for a sale with returns shows a `"Partially returned"` / `"Returned"` badge (never leaking cost/profit); original sale lines remain immutable.

---

## 4. Phase C (LAST) — IMEI-Based Mobile Stock + 1D Barcode Scanner

### C1. Data Model (`tracking_mode` + `imei_units` + `transaction_imei_links`)
- **`products.tracking_mode`:** `TEXT NOT NULL DEFAULT 'QUANTITY' CHECK(tracking_mode IN ('QUANTITY','IMEI'))`.
  - All 33 existing products automatically remain `'QUANTITY'`.
  - Immutable once any `stock_movements` or `imei_units` row exists for the product.
- **`imei_units` table:**
  - `id TEXT PRIMARY KEY NOT NULL`
  - `product_id TEXT NOT NULL REFERENCES products(id) ON DELETE RESTRICT`
  - `imei1 TEXT NOT NULL` (15 ASCII digits, Luhn-validated in app/command layer)
  - `imei2 TEXT` (nullable; if present, 15 ASCII digits, Luhn-validated, `CHECK(imei2 != imei1)`)
  - `cost_paisa INTEGER NOT NULL CHECK(cost_paisa >= 0)` (exact per-unit landed cost including any proportionally allocated purchase freight)
  - `condition TEXT NOT NULL CHECK(condition IN ('BOX_PACK','USED'))`
  - `pta_status TEXT CHECK((condition='BOX_PACK' AND pta_status IS NULL) OR (condition='USED' AND (pta_status IS NULL OR pta_status IN ('PTA','NON_PTA','JV','PATCH'))))`
  - `status TEXT NOT NULL CHECK(status IN ('IN_STOCK','SOLD','LOST','RETURNED'))`
  - `purchase_tx_id TEXT NOT NULL REFERENCES transactions(id) ON DELETE RESTRICT`
  - `sale_tx_id TEXT REFERENCES transactions(id) ON DELETE RESTRICT` (active sale link; cleared if returned to stock)
  - `notes TEXT` (optional)
  - `created_at_utc TEXT NOT NULL`
- **`transaction_imei_links` table (immutable receipt/audit trail):**
  - `id TEXT PRIMARY KEY NOT NULL`, `transaction_id TEXT NOT NULL`, `line_id TEXT NOT NULL`, `imei_unit_id TEXT NOT NULL`, `event TEXT NOT NULL CHECK(event IN ('IN','OUT','RETURN_RESTOCK','RETURN_DAMAGED','PURCHASE_RETURN','LOST','REVERSAL'))`
  - Ensures historical customer receipts (e.g., `S014`) permanently retain the exact IMEI(s) sold on that receipt even if a phone is later returned to stock and resold on `S029`.
- **Buyback-Safe Uniqueness & Search:**
  - SQLite partial unique indexes on active stock only:
    - `CREATE UNIQUE INDEX imei_active_1 ON imei_units(imei1) WHERE status = 'IN_STOCK'`
    - `CREATE UNIQUE INDEX imei_active_2 ON imei_units(imei2) WHERE status = 'IN_STOCK' AND imei2 IS NOT NULL`
  - Command-level cross-column guard inside the atomic write transaction rejects any incoming `imei1`/`imei2` that matches **either** `imei1` or `imei2` of any `IN_STOCK` row (catches swapped SIM1/SIM2 slots).
  - Previously `SOLD` (or `RETURNED`/`LOST`) phones can be bought back later as a new `USED` row with zero duplicate conflict.
  - Search and barcode lookup match **both** `imei1` and `imei2` (via `imei_units_imei1` and `imei_units_imei2` indexes).
- **Specific-Identification Costing & `verifyLedger()` Extension:**
  - For every `IMEI` product, `verifyLedger()` additionally asserts:
    1. `product_balances.quantity == COUNT(imei_units WHERE product_id = p.id AND status = 'IN_STOCK')`
    2. `product_balances.value_paisa == COALESCE(SUM(imei_units.cost_paisa) WHERE product_id = p.id AND status = 'IN_STOCK', 0)`
  - Sales of IMEI units use exact `SUM(selectedUnits.cost_paisa)` as COGS (not weighted average). Purchase freight is distributed across units via existing `allocateFreight()` so `SUM(unit.cost_paisa) == line.cost_paisa` to the exact paisa.

### C2. UI Flows (Inside Existing `+ Buy`, `+ Sell`, `Stock`, `Receipt` — Minimum Taps)
- **Product Creation (`ProductPage` & `NewTradeProductSheet`):**
  - Add compact 2-way selector: **`Quantity`** (default) | **`IMEI`**. Locked with helper note after first stock movement.
- **`+ Buy` (`TradePage` buy mode for IMEI products):**
  - Never use the word *"Bulk"* — use short **`+ IMEI`** and **`Add more`** labels.
  - **Unlimited quantity** (no 5-phone cap).
  - Select phone model **once**, pick **Condition** (`Box Pack` | `Used`), pick **PTA Status** (`PTA` | `Non-PTA` | `JV` | `Patch` — shown **only** when `Condition == Used`), and enter **Cost per phone** **once** (applied across all scanned units in that line; optional per-unit tap to add `IMEI 2` or note).
  - **Compact IMEI List Layout:**
    - **Pinned summary header:** Model name, condition/PTA badge, unit count, unit cost, subtotal.
    - **Internally scrollable compact list** (capped height so summary & CTA stay pinned): `1. 356938035643809 ✓ ×` (monospace/tabular digits, instant remove `×`, tap row for optional `IMEI 2`).
    - **Pinned bottom bar:** **`+ IMEI`** / **`Add more`** + **`Save Purchase`**.
- **`+ Sell` (`TradePage` sell mode for IMEI products):**
  - **One grouped row per model** inside `TradePage` with an inline **barcode scan icon** + **IMEI chip picker**.
  - **Auto-select when `inStockCount == 1`** (2-tap rush-hour checkout).
  - Scanning any active `imei1` or `imei2` from the top search bar immediately adds that model and selects that exact unit.
  - **Owner-only exact per-unit profit:** Subtle muted hint inside the sell line / `TradeReviewSheet` (e.g., `Cost PKR 82,000 · Profit +PKR 3,000`, respecting the owner's profit-visibility toggle).
- **Customer Receipt (`ReceiptData` & `ReceiptCard`):**
  - Under each IMEI line item, print full 15-digit `IMEI: 356938035643809` (and `IMEI 2` if present) plus `Used · <PTA status>` when `condition == USED` and `pta_status != null`.
  - Still **zero** cost, profit, freight, stock, cash, internal IDs, or notes in `ReceiptData` or PNG/text exports.
- **Stock Tab & Product Detail:**
  - `StockTab` search matches product name, code, and active `imei1`/`imei2`.
  - `ProductDetailPage` for IMEI products lists active `IN_STOCK` units with condition, PTA badge (if `Used`), exact unit cost, and quick `Sell` / `Record stock loss` actions.

### C3. Offline 1D Barcode Scanner (`mobile_scanner` — NO OCR)
- **Package:** `mobile_scanner: ^7.x` (CameraX + bundled Google ML Kit Barcode Scanning on Android). **Drop OCR completely** (no `google_mlkit_text_recognition`).
- **Symbologies:** Whitelist 1D formats used on sealed boxes and `*#06#` screens: `BarcodeFormat.code128` (primary), `code39`, `code93`, `itf`. Reject any non-15-digit or Luhn-invalid read silently so adjacent EAN-13/SKU/serial barcodes on boxes never pollute the scan list.
- **Continuous Scan Loop & Overlay:**
  - `DetectionSpeed.normal` with 1.2s per-barcode cooldown + in-session duplicate guard + active-DB duplicate guard + Luhn checksum validation (`lib/core/imei.dart`) + haptic feedback + green `✓` toast showing running count.
  - Torch toggle for dim shop lighting.
  - **Quick Manual 15-Digit Fallback** button/input directly inside the scanner overlay for `*#06#` screen glare or damaged box labels (with live digit counter `12/15` + Luhn check).
  - Runtime camera permission requested only when tapping scan; denied permission falls back cleanly to manual 15-digit entry.
- **APK Size Impact (`mobile_scanner` on Android `arm64-v8a`):**
  - **Bundled ML Kit (default — RECOMMENDED for 100% offline shops):** Official `mobile_scanner` docs report **+3 to 10 MB** across all ABIs (~2.4 MB ML Kit barcode model + native libs + CameraX). For Smart Khata's `--target-platform android-arm64` release APK, expect **~+3.5 to 6 MB** (typical arm64 delta ~4–5 MB; universal fat APK ~8–10 MB). Works **immediately offline** on first launch with zero Play Services dependency.
  - **Unbundled ML Kit (NOT recommended):** ~**+0.6 MB** APK delta, but requires Google Play Services + internet download on first scan — breaks Smart Khata's 100% offline guarantee.
  - **Toolchain compatibility:** Smart Khata already runs AGP `9.0.1`, Kotlin `2.3.20`, and JVM 17 (`android/settings.gradle.kts`), satisfying `mobile_scanner 7.x` requirements with no Gradle downgrade.

---

## 5. Exact `schemaVersion: 1 → 2` Migration & Backup Safety Plan

### 5.1 Automatic Pre-Migration Safety Backup Snapshot
Executed in `ShopDatabase`'s `databasePath` bootstrapper **immediately after `BackupService.recoverPending(file)` and BEFORE Drift opens the DB or runs `onUpgrade`**:
1. If `smart_khata.sqlite` exists, open read-only via `sqlite3` and inspect `PRAGMA user_version`.
2. If `user_version == 1`:
   - Write an idempotent snapshot into `<db>.backups/pre-v2-migration-<utc-iso>.zip` (exact v1 `VACUUM INTO` + `manifest.json` + SHA-256 format, verified via `BackupService.validateDatabase` against v1 schema).
   - If snapshot creation or verification fails (e.g., insufficient storage), **abort opening before modifying a single byte** of the live v1 database and display a clear storage/recovery error.

### 5.2 Atomic `onUpgrade(m, 1, 2)` Steps
Wrapped inside Drift's migration transaction (SQLite transactional DDL rolls back completely on any error):
```sql
PRAGMA foreign_keys = OFF;

-- 1. Products: default all existing 33 products to QUANTITY
ALTER TABLE products
  ADD COLUMN tracking_mode TEXT NOT NULL DEFAULT 'QUANTITY'
  CHECK(tracking_mode IN ('QUANTITY','IMEI'));

-- 2. Transactions: 12-step rebuild to allow SALE_RETURN / PURCHASE_RETURN & linked_transaction_id
CREATE TABLE transactions_v2 (
  id TEXT PRIMARY KEY NOT NULL,
  operation_id TEXT NOT NULL UNIQUE,
  sequence INTEGER NOT NULL UNIQUE CHECK(sequence>0),
  type TEXT NOT NULL CHECK(type IN (
    'OPENING','PURCHASE','SALE','INVESTMENT','WITHDRAWAL',
    'EXPENSE','INCOME','STOCK_LOSS','CASH_ADJUSTMENT',
    'REVERSAL','SALE_RETURN','PURCHASE_RETURN'
  )),
  posted_at_utc TEXT NOT NULL,
  local_day TEXT NOT NULL,
  total_paisa INTEGER NOT NULL CHECK(total_paisa>=0),
  note TEXT,
  invoice_reference TEXT,
  reverses_id TEXT UNIQUE REFERENCES transactions_v2(id) ON DELETE RESTRICT,
  linked_transaction_id TEXT REFERENCES transactions_v2(id) ON DELETE RESTRICT,
  reversal_reason TEXT,
  sales_paisa INTEGER NOT NULL DEFAULT 0,
  cogs_paisa INTEGER NOT NULL DEFAULT 0,
  other_income_paisa INTEGER NOT NULL DEFAULT 0,
  expense_paisa INTEGER NOT NULL DEFAULT 0,
  stock_loss_paisa INTEGER NOT NULL DEFAULT 0,
  cash_adjustment_paisa INTEGER NOT NULL DEFAULT 0,
  investment_paisa INTEGER NOT NULL DEFAULT 0,
  withdrawal_paisa INTEGER NOT NULL DEFAULT 0,
  CHECK(
    (type='REVERSAL' AND reverses_id IS NOT NULL AND linked_transaction_id IS NULL AND length(trim(reversal_reason))>0) OR
    (type IN ('SALE_RETURN','PURCHASE_RETURN') AND linked_transaction_id IS NOT NULL AND reverses_id IS NULL AND length(trim(reversal_reason))>0) OR
    (type NOT IN ('REVERSAL','SALE_RETURN','PURCHASE_RETURN') AND reverses_id IS NULL AND linked_transaction_id IS NULL AND reversal_reason IS NULL)
  )
);
INSERT INTO transactions_v2 (
  id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,
  note,invoice_reference,reverses_id,linked_transaction_id,reversal_reason,
  sales_paisa,cogs_paisa,other_income_paisa,expense_paisa,stock_loss_paisa,
  cash_adjustment_paisa,investment_paisa,withdrawal_paisa
)
SELECT
  id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,
  note,invoice_reference,reverses_id,NULL,reversal_reason,
  sales_paisa,cogs_paisa,other_income_paisa,expense_paisa,stock_loss_paisa,
  cash_adjustment_paisa,investment_paisa,withdrawal_paisa
FROM transactions;
DROP TABLE transactions;
ALTER TABLE transactions_v2 RENAME TO transactions;
CREATE UNIQUE INDEX one_opening ON transactions(type) WHERE type='OPENING';
CREATE INDEX transaction_day ON transactions(local_day,sequence);
CREATE INDEX transaction_linked ON transactions(linked_transaction_id) WHERE linked_transaction_id IS NOT NULL;

-- 3. Transaction lines: link return lines to original lines + disposition
ALTER TABLE transaction_lines
  ADD COLUMN original_line_id TEXT REFERENCES transaction_lines(id) ON DELETE RESTRICT;
ALTER TABLE transaction_lines
  ADD COLUMN return_disposition TEXT CHECK(return_disposition IS NULL OR return_disposition IN ('RESTOCK','DAMAGED_LOSS'));
CREATE INDEX transaction_lines_original ON transaction_lines(original_line_id) WHERE original_line_id IS NOT NULL;

-- 4. IMEI units & immutable transaction-IMEI audit links
CREATE TABLE imei_units (
  id TEXT PRIMARY KEY NOT NULL,
  product_id TEXT NOT NULL REFERENCES products(id) ON DELETE RESTRICT,
  imei1 TEXT NOT NULL CHECK(length(imei1)=15 AND imei1 GLOB '[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]'),
  imei2 TEXT CHECK(imei2 IS NULL OR (length(imei2)=15 AND imei2 GLOB '[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]' AND imei2 != imei1)),
  cost_paisa INTEGER NOT NULL CHECK(cost_paisa>=0),
  condition TEXT NOT NULL CHECK(condition IN ('BOX_PACK','USED')),
  pta_status TEXT CHECK((condition='BOX_PACK' AND pta_status IS NULL) OR (condition='USED' AND (pta_status IS NULL OR pta_status IN ('PTA','NON_PTA','JV','PATCH')))),
  status TEXT NOT NULL CHECK(status IN ('IN_STOCK','SOLD','LOST','RETURNED')),
  purchase_tx_id TEXT NOT NULL REFERENCES transactions(id) ON DELETE RESTRICT,
  sale_tx_id TEXT REFERENCES transactions(id) ON DELETE RESTRICT,
  notes TEXT,
  created_at_utc TEXT NOT NULL
);
CREATE UNIQUE INDEX imei_active_1 ON imei_units(imei1) WHERE status='IN_STOCK';
CREATE UNIQUE INDEX imei_active_2 ON imei_units(imei2) WHERE status='IN_STOCK' AND imei2 IS NOT NULL;
CREATE INDEX imei_units_product_status ON imei_units(product_id,status);
CREATE INDEX imei_units_imei1 ON imei_units(imei1);
CREATE INDEX imei_units_imei2 ON imei_units(imei2) WHERE imei2 IS NOT NULL;

CREATE TABLE transaction_imei_links (
  id TEXT PRIMARY KEY NOT NULL,
  transaction_id TEXT NOT NULL REFERENCES transactions(id) ON DELETE RESTRICT,
  line_id TEXT NOT NULL REFERENCES transaction_lines(id) ON DELETE RESTRICT,
  imei_unit_id TEXT NOT NULL REFERENCES imei_units(id) ON DELETE RESTRICT,
  event TEXT NOT NULL CHECK(event IN ('IN','OUT','RETURN_RESTOCK','RETURN_DAMAGED','PURCHASE_RETURN','LOST','REVERSAL'))
);
CREATE INDEX tx_imei_tx ON transaction_imei_links(transaction_id);
CREATE INDEX tx_imei_unit ON transaction_imei_links(imei_unit_id);

PRAGMA foreign_keys = ON;
```
Post-DDL checks inside `onUpgrade`: assert `PRAGMA foreign_key_check` is empty, assert `PRAGMA integrity_check == 'ok'`, and run `verifyLedger()` before commit.

### 5.3 Backup / Restore Compatibility (`lib/data/backup_service.dart`)
- New backups export `schemaVersion: 2` in `manifest.json` and validate against v2 `ShopDatabase.schemaStatements`.
- `BackupService.inspect()` accepts **both** `schemaVersion: 2` and legacy `schemaVersion: 1` ZIP backups: v1 archives are validated against the frozen v1 schema fingerprint, upgraded in staging via `1 → 2`, and re-verified with `verifyLedger()` before replacing the live DB.

---

## 6. Verification & Realistic v1 Data Test Plan

1. **Realistic v1 Fixture (33 Products):** Build a deterministic v1 SQLite test fixture mirroring a real shop (33 active + archived products, opening cash & stock, multi-line purchases with freight, multi-line sales, expenses, investments, existing stock added, stock losses, cash adjustments, and v1 latest-entry reversals).
2. **Migration & Safety Tests (`test/migration_v1_to_v2_test.dart`):**
   - Verify pre-migration safety backup snapshot is written and passes v1 `validateDatabase` before any DDL executes.
   - Verify `1 → 2` upgrade keeps identical `cash()`, `stock()`, `totals()`, `product_balances`, transaction count, and defaults all 33 products to `tracking_mode = 'QUANTITY'`.
   - Verify `PRAGMA integrity_check`, `PRAGMA foreign_key_check`, and `verifyLedger()` pass.
   - Fault-inject a failure mid-migration and assert the original v1 DB file remains intact and readable.
   - Verify restoring an archived v1 `.zip` backup into v2 upgrades cleanly and reconciles.
3. **Phase-Specific Automated Tests:**
   - **Phase A:** WCAG AA contrast assertions (light & dark), Home hero alignment & stat-gutter widget tests at 320/360 dp × 100%/200% text scale, `Existing stock added` 1-item & multi-item subtitle tests, `font_weight_test.dart`.
   - **Phase B:** Partial & full `SALE_RETURN` (both `RESTOCK` and `DAMAGED_LOSS`), `PURCHASE_RETURN` stock cap & variance reconciliation, older cash-op reversal cash guard (`>= 0`), stock-only `INVESTMENT` guard, double-return overflow rejection, `verifyLedger()` after every operation.
   - **Phase C:** Luhn validator unit tests, buyback lifecycle (`Buy Box Pack → Sell → Buy back Used` with same IMEI), swapped `imei1`/`imei2` active duplicate guard, exact per-unit COGS & freight allocation across unlimited IMEIs, receipt privacy test (IMEI + PTA shown, zero cost/profit leaked), barcode scanner controller mock tests (duplicate debounce, non-15-digit EAN-13 rejection, manual fallback).
4. **Device Acceptance Gate:** Before shipping to the live shop phone, install an isolated `-PverificationBuild=true` release APK (`android-arm64`), import a sanitized copy of the real v1 shop backup, verify upgrade + backup/restore + real sealed-box & `*#06#` barcode scanning on-device.

---

## 7. Open Edge Cases & Decisions to Confirm Before Implementation

1. **Single `1 → 2` Migration vs. Split `1 → 2 → 3`:** Recommend consolidating Phase B + Phase C DDL into a **single `1 → 2` migration** at Phase B (only one production migration on the shop phone) while keeping IMEI UI/scanner off until Phase C. Confirm preference.
2. **Luhn Strictness on `Used` / `Patch` Phones:** Some patched or non-standard phones in local markets carry 15-digit IMEIs that fail Luhn. Should Luhn failure be a **hard block** everywhere, or **hard block on `Box Pack` + explicit "Use anyway" override on `Used / Patch`**?
3. **`PURCHASE_RETURN` Cost/Freight Variance Bucket:** When returning a `QUANTITY` item whose original purchase had freight (or whose weighted-average cost changed due to a later purchase at a different price), supplier cash refund (`q × unit_price`) can differ slightly from `stockCost()` removed from inventory. Booking that variance to `cogs_paisa` (cost adjustment) keeps `verifyLedger()` exact — confirm whether `cogs_paisa` or `expense_paisa` / `stock_loss_paisa` is preferred on Reports.
4. **Reversing Older Stock-Only `INVESTMENT` (`Existing stock added`):** Cash-only `INVESTMENT` reverses anytime if `cash >= 0`. For older stock-only `Existing stock added`, should reversal be allowed when `currentQty >= addedQty`, or restricted to latest-only?
5. **IMEI Batch Buy with Mixed Costs:** In `+ Buy`, entering cost **once** for a batch of identical `Box Pack` phones is fastest during rush hour; for buying multiple `Used` phones of the same model at different negotiated prices, should the user add a separate line / tap an optional per-unit cost override, or post separate buys?
6. **Android Launcher Icon & Splash Update in Phase A:** Confirm whether Phase A should also update the Android app icon & native launch splash from indigo (`#5A4BDA`/`#4B3FC9`) to Deep Navy (`#1B365D`) via `scripts/generate-branding.cjs`.
