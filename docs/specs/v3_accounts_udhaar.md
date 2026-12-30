# Smart Khata v3 Technical Specification — Accounts & Udhaar

- **Status:** Read-only design spec (no code modified)
- **Baseline:** `main` @ commit `ab18e91` (`Merge pull request #10 from hussainshahzad350/fix/v2-polish-wave2-copy-ui`)
- **Current Schema / App:** `schemaVersion = 2`, app version `1.1.6+8` ([`pubspec.yaml`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/pubspec.yaml#L19))
- **Protected Paths (untouched by this spec):** `android/app/build.gradle.kts`, `lib/core/finance.dart`, `lib/data/**`, `pubspec.lock`, `test/goldens/**`

---

## 1. Data Model & Migration (`schemaVersion` 2 -> 3)

All monetary amounts remain integer paisa (`INTEGER`), dates remain UTC ISO-8601 (`posted_at_utc`) + Karachi local day (`local_day`, `UTC+5`), and all writes stay inside `ShopDatabase.transaction(...)` with `verifyLedger()` at the end of every command.

### 1.1 Unified `accounts` Table

One contact record serves both customers and suppliers (no separate `customers` / `suppliers` tables). A contact's role at any moment is derived from their trades and balance sign.

```sql
CREATE TABLE accounts (
  id TEXT PRIMARY KEY NOT NULL,
  name TEXT NOT NULL CHECK(length(trim(name))>0),
  normalized_name TEXT NOT NULL,
  phone TEXT,
  note TEXT,
  active INTEGER NOT NULL CHECK(active IN (0,1)),
  created_at_utc TEXT NOT NULL,
  updated_at_utc TEXT NOT NULL
);
CREATE INDEX accounts_search ON accounts(normalized_name);
CREATE INDEX accounts_phone ON accounts(phone) WHERE phone IS NOT NULL;
```

| Column | Type | Required | Notes |
| --- | --- | --- | --- |
| `id` | `TEXT PK` | Yes | UUID v4 |
| `name` | `TEXT` | Yes | Trimmed non-empty display name |
| `normalized_name` | `TEXT` | Yes | `normalize(name)` ([`shop_database.dart:873`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/data/shop_database.dart#L873)) for search and duplicate warnings |
| `phone` | `TEXT NULL` | No | Raw trimmed input or normalized Pakistan digits; `NULL` when blank |
| `note` | `TEXT NULL` | No | Owner-only free-text memo (never exported to customer Statement Image) |
| `active` | `INTEGER` | Yes | `1` active, `0` archived (hidden from pickers; ledger and history preserved) |
| `created_at_utc` | `TEXT` | Yes | UTC ISO-8601 creation timestamp |
| `updated_at_utc` | `TEXT` | Yes | UTC ISO-8601 timestamp updated on contact edit / archive / unarchive |

### 1.2 Auditable `account_movements` Table (No Mutable Balance Column)

Account balance is **never** stored as a mutable column on `accounts`. Like `cash_movements` and `stock_movements`, it is derived from immutable rows in `account_movements`:

```sql
CREATE TABLE account_movements (
  id TEXT PRIMARY KEY NOT NULL,
  transaction_id TEXT NOT NULL REFERENCES transactions(id) ON DELETE RESTRICT,
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
  signed_amount_paisa INTEGER NOT NULL CHECK(signed_amount_paisa!=0),
  category TEXT NOT NULL,
  reason TEXT
);
CREATE INDEX account_mov_account ON account_movements(account_id, transaction_id);
CREATE INDEX account_mov_tx ON account_movements(transaction_id);
```

**Sign convention (consistent across the entire app and DB):**
- **Positive (`+`)** = **Receivable** (*they owe the shop* / "Lena hai").
- **Negative (`-`)** = **Payable** (*shop owes them* / "Dena hai").
- Account balance = `COALESCE(SUM(signed_amount_paisa), 0)` for `account_id`.
- Shop-wide net account balance = `COALESCE(SUM(signed_amount_paisa), 0)` across all rows.
- Shop-wide **Receivables** = sum of positive per-account balances; **Payables** = absolute sum of negative per-account balances.

### 1.3 Opening Balance as an Auditable Ledger Entry

When a user adds an account with a non-zero opening balance:
- A `transactions` row is inserted with `type = 'ACCOUNT_OPENING'`, `account_id = <id>`, `total_paisa = abs(amount)`, `paid_paisa = 0`, `note = <optional>`.
- An `account_movements` row is inserted with `signed_amount_paisa = +amount` (they owe shop) or `-amount` (shop owes them), `category = 'ACCOUNT_OPENING'`.
- **No `cash_movements` row** and **no `stock_movements` row** are created.
- To keep **Profit** and **Owner funds (`Cash added` / `Cash taken`)** clean without polluting existing report rows, add one signed contribution column to `transactions`: `account_opening_paisa INTEGER NOT NULL DEFAULT 0` (set to `+amount` for opening receivable, `-amount` for opening payable).

### 1.4 `transactions` Table Extensions (v2 -> v3 Rebuild)

Following the exact v1 -> v2 rebuild pattern in [`_migrateV1ToV2`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/data/shop_database.dart#L81-L151), `transactions` is rebuilt so `sqlite_master` matches a fresh v3 DB byte-for-byte:

| New / Updated Element | Definition | Default / Rule |
| --- | --- | --- |
| `type` CHECK enum | Adds `'ACCOUNT_OPENING'`, `'RECEIVE'`, `'PAY'` | Keeps all 12 v2 types intact |
| `account_id` | `TEXT NULL REFERENCES accounts(id) ON DELETE RESTRICT` | `NULL` for Walk-in trades and non-account cash/stock entries |
| `paid_paisa` | `INTEGER NOT NULL DEFAULT 0 CHECK(paid_paisa>=0)` | Actual cash moved on a `SALE` / `PURCHASE` / `SALE_RETURN` / `PURCHASE_RETURN` at posting time; for Walk-in trades equals `total_paisa` |
| `account_opening_paisa` | `INTEGER NOT NULL DEFAULT 0` | Signed equity offset for `ACCOUNT_OPENING` only (negated on its `REVERSAL`) |
| Index `transaction_account` | `CREATE INDEX transaction_account ON transactions(account_id) WHERE account_id IS NOT NULL` | Fast account history lookups |

**`CHECK` constraints on `transactions`:**
- Existing reversal/return linkage rules stay unchanged (`REVERSAL` uses `reverses_id`; `SALE_RETURN`/`PURCHASE_RETURN` use `linked_transaction_id`).
- `ACCOUNT_OPENING`, `RECEIVE`, `PAY` require `account_id IS NOT NULL`, `reverses_id IS NULL`, `linked_transaction_id IS NULL`, `reversal_reason IS NULL`.
- `paid_paisa <= total_paisa` (also enforced in Dart with explicit user-facing errors).
- For `SALE` and `PURCHASE`, if `account_id IS NULL`, then `paid_paisa == total_paisa` (Walk-in is always full cash).

**Backfill during v2 -> v3 migration:**
- All existing v2 rows get `account_id = NULL`, `account_opening_paisa = 0`.
- For existing v2 rows with `type IN ('SALE','PURCHASE','SALE_RETURN','PURCHASE_RETURN')`, `paid_paisa = total_paisa` (because v2 was 100% full cash). All other v2 rows get `paid_paisa = 0`.
- `products`, `transaction_lines`, `stock_movements`, `cash_movements`, `product_balances`, `settings`, `imei_units`, and `transaction_imei_links` keep identical DDL.

### 1.5 Pre-Migration Safety Backup (v2 -> v3)

[`BackupService.ensurePreMigrationBackup`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/data/backup_service.dart#L101-L194) is called automatically in [`ShopDatabase`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/data/shop_database.dart#L29-L35) before Drift opens the file. Today it short-circuits on `if (userVersion != 1) return null;`.

For v3, generalize it to handle any `userVersion < targetSchemaVersion`:
1. Open live DB read-only and read `PRAGMA user_version`.
2. If `userVersion == 3` (or file does not exist), return `null`.
3. If `userVersion` is `1` or `2`:
   - `VACUUM INTO` a temp `.sqlite` snapshot inside `<db>.backups/`.
   - Validate snapshot read-only with `validateDatabase(snapshot, expectedSchemaVersion: userVersion)`.
   - Enforce `maxArchiveBytes - 65536` (100 MB limit).
   - Encode stored ZIP `pre-v3-migration-<utc-stamp>.zip` with `manifest.json` (`schemaVersion: userVersion`, SHA-256 checksum).
   - Re-parse and re-validate the written ZIP end-to-end against `expectedSchemaVersion: userVersion`.
   - Delete temp `.sqlite` files in `finally`. On any failure, delete the incomplete ZIP and throw `StateError` **without touching the live DB**.
4. Only after step 3 returns a verified archive does Drift execute `_migrateV2ToV3()` (or chained `_migrateV1ToV2()` -> `_migrateV2ToV3()` if upgrading straight from v1).

### 1.6 Backup / Restore v3 Validation Rules

Update [`BackupService`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/data/backup_service.dart#L54-L753):
- Export writes `schemaVersion = 3`.
- `_parseArchive` accepts `schemaVersion` in `{1, 2, 3}` (same 100 MB cap, stored ZIP, exact 2 entries `manifest.json` + `database.sqlite`, CRC32 + SHA-256, `currency == 'PKR'`, `timeZone == 'Asia/Karachi'`).
- **Frozen schema fingerprints** in `ShopDatabase`: keep `schemaStatementsV1`, freeze current `_schema` as `schemaStatementsV2`, and expose new v3 DDL as `schemaStatements`.
- **`inspect(File archiveFile)` chained staging upgrade:**
  - `schemaVersion == 1`: validate as v1 -> open `_SnapshotDatabase` (runs `1 -> 2 -> 3` in staging) -> validate as v3.
  - `schemaVersion == 2`: validate as v2 -> open `_SnapshotDatabase` (runs `2 -> 3` in staging) -> validate as v3.
  - `schemaVersion == 3`: validate directly as v3.
  - Never alter the live DB until user confirms after the mandatory safety backup in `restore()`.
- **`_validateV3Accounts(raw, history, byId)`** (runs when `userVersion >= 3`):
  1. For every `account_movements` row, verify referenced `transaction_id` and `account_id` exist (also covered by `PRAGMA foreign_key_check`).
  2. For every `SALE`, `PURCHASE`, `SALE_RETURN`, `PURCHASE_RETURN`:
     - If `account_id IS NULL`: `paid_paisa == total_paisa` and zero `account_movements` rows.
     - If `account_id IS NOT NULL`: `0 <= paid_paisa <= total_paisa`, cash movement sum matches `+paid_paisa` (`SALE`/`PURCHASE_RETURN`) or `-paid_paisa` (`PURCHASE`/`SALE_RETURN`), and `account_movements` sum matches the exact unpaid remainder (`+(total - paid)` for `SALE`, `-(total - paid)` for `PURCHASE`, `-(total - paid)` for `SALE_RETURN`, `+(total - paid)` for `PURCHASE_RETURN`).
  3. For every `RECEIVE`: `account_id IS NOT NULL`, `total_paisa > 0`, `paid_paisa == 0`, `cash_movements` sum = `+total_paisa`, `account_movements` sum = `-total_paisa`, all profit/equity contribution columns = `0`.
  4. For every `PAY`: `account_id IS NOT NULL`, `total_paisa > 0`, `paid_paisa == 0`, `cash_movements` sum = `-total_paisa`, `account_movements` sum = `+total_paisa`, all profit/equity contribution columns = `0`.
  5. For every `ACCOUNT_OPENING`: `account_id IS NOT NULL`, `total_paisa > 0`, `paid_paisa == 0`, zero `cash_movements`, zero `stock_movements`, `account_movements` sum = `account_opening_paisa`, `abs(account_opening_paisa) == total_paisa`.
  6. For every `REVERSAL`: net `account_movements` sum across `(origId, revId)` grouped by `account_id` equals `0`, and `original['account_opening_paisa'] + reversal['account_opening_paisa'] == 0`.
  7. Business equation includes `net_account_balance` and `account_opening_paisa` (Section 2.5).

---

## 2. Accounting & Ledger Invariants

### 2.1 Core Principle

- **Profit** is recognized on the **trade date** (when `SALE` or `SALE_RETURN` is posted), regardless of how much cash is paid now.
- **Cash** moves only when money physically enters or leaves the drawer (`paid_paisa` on trades/returns, or `total_paisa` on `RECEIVE`/`PAY`).
- `RECEIVE`, `PAY`, and `ACCOUNT_OPENING` **never** touch `sales_paisa`, `cogs_paisa`, `expense_paisa`, `other_income_paisa`, `stock_loss_paisa`, or `cash_adjustment_paisa`. Profit is never double-counted.

### 2.2 Sell & Buy Math (Example: PKR 10,000 trade, Cost PKR 7,000)

| Flow | `account_id` | `paid_paisa` | `cash_movements` | `account_movements` | Profit Impact |
| --- | --- | --- | --- | --- | --- |
| **Sell — Walk-in / Full cash** | `NULL` | `10,000` | `+10,000` | *(none)* | `+3,000` |
| **Sell — Partial udhaar** | Ali | `4,000` | `+4,000` | `+6,000` (Ali owes) | `+3,000` |
| **Sell — Full udhaar** | Ali | `0` | *(none)* | `+10,000` (Ali owes) | `+3,000` |
| **Buy — Walk-in / Full cash** | `NULL` | `10,000` | `-10,000` | *(none)* | `0` |
| **Buy — Partial udhaar** | Bilal | `3,000` | `-3,000` | `-7,000` (we owe) | `0` |
| **Buy — Full udhaar** | Bilal | `0` | *(none)* | `-10,000` (we owe) | `0` |
| **Receive from Ali** | Ali | `0` | `+6,000` | `-6,000` (clears debt) | `0` |
| **Pay to Bilal** | Bilal | `0` | `-7,000` | `+7,000` (clears debt) | `0` |

**Cash sufficiency guard:**
- For `PURCHASE`, check `paid_paisa <= await cash()` (not `total <= await cash()` as in [`shop_database.dart:271`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/data/shop_database.dart#L271)). Full udhaar purchases work even when drawer cash is PKR 0.
- For `PAY`, check `amount <= await cash()`.
- For `RECEIVE`, allow any `amount > 0`. (If a customer overpays beyond what they owe, the balance flips negative — treated as an advance/credit — with a clear inline confirmation warning in UI.)

### 2.3 Return Math on Unpaid & Partially Paid Udhaar Trades

**Locked decision (for B2):**
- **Walk-in return (`original.account_id IS NULL`):** always refunds cash (`credit_reduction = 0`, `cash_refund = totalRefund`, identical to v2).
- **Account-linked return (`original.account_id IS NOT NULL`):** shopkeeper chooses via a 2-option toggle:
  - **"Adjust account balance"** *(default when an open balance exists in that direction)* — reduces the account balance first; refunds cash from drawer only for any excess beyond the open balance.
  - **"Refund cash"** — refunds full `totalRefund` in cash from the drawer (drawer sufficiency check applies on `SALE_RETURN`); leaves account balance unchanged.

We use the **Running Account Balance** model (no per-invoice aging or settlement-allocation table):

- **Walk-in return (`original.account_id IS NULL`):**
  - `credit_reduction = 0`, `cash_refund = totalRefund` (identical to v2).
- **Account `SALE_RETURN` (`original.account_id IS NOT NULL`, return value `R`):**
  - If **"Adjust account balance"**: `credit_reduction = R`, `cash_refund = 0` (lowers account balance by `R`, allowing advance/store credit when `R` exceeds open balance; leaves drawer cash untouched).
  - If **"Refund cash"**: `credit_reduction = 0`, `cash_refund = R`.
  - Check `cash_refund <= await cash()` (drawer guard replaces `totalRefund > balance` at [`ledger_commands.dart:990`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/data/ledger_commands.dart#L990)).
  - Post `account_movements`: `-credit_reduction` (if `> 0`).
  - Post `cash_movements`: `-cash_refund` (if `> 0`).
  - Store `paid_paisa = cash_refund`, `account_id = original.account_id` on the `SALE_RETURN` header.
- **Account `PURCHASE_RETURN` (`original.account_id IS NOT NULL`, return value `R`):**
  - If **"Adjust account balance"**: `credit_reduction = R`, `cash_refund = 0` (reduces payable by `R`, allowing supplier advance when `R` exceeds open payable; leaves drawer cash untouched).
  - If **"Refund cash"**: `credit_reduction = 0`, `cash_refund = R`.
  - Post `account_movements`: `+credit_reduction` (if `> 0`).
  - Post `cash_movements`: `+cash_refund` (if `> 0`).
  - Store `paid_paisa = cash_refund`, `account_id = original.account_id` on the `PURCHASE_RETURN` header.

**Worked examples (`SALE` PKR 10,000 to Ali, `paid_now` = PKR 4,000, Ali owes PKR 6,000):**
1. Ali returns PKR 3,000 (no later `RECEIVE`): `B_pos = 6,000` -> balance drops by `3,000` (Ali owes `3,000`), cash refund = `0`.
2. Ali returns PKR 8,000 (no later `RECEIVE`): `B_pos = 6,000` -> balance drops by `6,000` (Ali owes `0`), cash refund = `2,000` from drawer.
3. Ali paid PKR 6,000 via `RECEIVE` (`B_pos = 0`), then returns PKR 3,000: balance unchanged (`0`), cash refund = `3,000` from drawer.

**Edge case — Profit / Stock math on returns:** Unchanged from v2 (`sales_paisa = -R`, `cogs_paisa = -restoredCost`, `stock_loss_paisa` if `DAMAGED_LOSS`). Only the cash vs account split changes.

### 2.4 Reversal Rules

| Entry Type | Method | Rules & Edge Cases |
| --- | --- | --- |
| `SALE` / `PURCHASE` (udhaar) | `cancelLatest` ([`ledger_commands.dart:382`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/data/ledger_commands.dart#L382)) | Still requires no unreversed linked returns and must be latest effective entry. Reverses `cash_movements` (only `paid_paisa`), `stock_movements`, `imei_units`, and `account_movements` (`-(total - paid)`). If reversing a `SALE` requires cash out (`paid_paisa > drawer cash`), blocks with `Not enough cash`. |
| `SALE_RETURN` / `PURCHASE_RETURN` (udhaar) | `cancelLatest` | Reverses `cash_movements` (`cash_refund`), `stock_movements`, `imei_units`, and `account_movements` (`credit_reduction`). Must be cancelled before cancelling the parent trade. |
| `RECEIVE` / `PAY` | `reverseEntry` ([`ledger_commands.dart:606`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/data/ledger_commands.dart#L606)) | Reversible even if not latest (no stock rows). Appends exact inverse `cash_movements` and `account_movements`. Reversing `RECEIVE` checks `total_paisa <= await cash()`. |
| `ACCOUNT_OPENING` | `reverseEntry` | Reversible even if not latest. Appends inverse `account_movements` and negates `account_opening_paisa`. No cash or stock effect. |

**Edge case — Reversing after later settlement:** If a `SALE` was later settled by a `RECEIVE`, `cancelLatest` naturally forces the user to reverse the `RECEIVE` first because the `RECEIVE` has a higher `sequence` number. Non-latest `RECEIVE`/`PAY` entries can be reversed directly; the UI shows a warning if reversing a settlement pushes the account balance back up.

### 2.5 `verifyLedger()` & Reports Updates

**Updated fundamental equation** (replaces [`ledger_commands.dart:1494-1501`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/data/ledger_commands.dart#L1494-L1501) and [`backup_service.dart:499-507`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/data/backup_service.dart#L499-L507)):

```text
cash + stock + net_account_balance
  == opening_capital_paisa
   + account_opening_paisa
   + investment_paisa
   - withdrawal_paisa
   + profit
```

- `cash` and `stock` must remain `>= 0`.
- `net_account_balance` **may be negative** (when total Payables exceed total Receivables). Individual accounts may also be negative (supplier payable or customer advance).
- `verifyLedger()` also checks: for every `REVERSAL`, net `account_movements` across `(origId, revId)` per `account_id` is `0`.

**Reports ([`lib/app/reports_page.dart`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/app/reports_page.dart)):**
- **`Profit` card** (`reports_page.dart:264-289`): formula unchanged (`sales - cogs + other_income - expense - stock_loss + cash_adjustment`). Add optional footnote caption: `Credit sales count on the sale date.`
- **`Current shop value` card** (`reports_page.dart:306-323`): currently shows `Cash + stock at cost (live)`. In v3, update value and breakdown lines to:
  - `Cash` (live drawer balance)
  - `Stock at cost` (live inventory cost)
  - `Receivables` (`+`, sum of positive account balances, subtitle `Customers owe you`)
  - `Payables` (`−`, sum of negative account balances, subtitle `You owe suppliers`)
  - `Current shop value` = `cash + stock + receivables - payables` (live net worth)
  This prevents udhaar sales from artificially shrinking shop value while keeping `Cash` strictly physical drawer cash.

### 2.6 Invoice, Line Item & IMEI Linkage

Every udhaar `SALE`, `PURCHASE`, `SALE_RETURN`, and `PURCHASE_RETURN` reuses the exact existing `transactions`, `transaction_lines`, `stock_movements`, `imei_units`, and `transaction_imei_links` tables. Invoice numbers (`S001`, `P001`, `SR001`, `PR001`) continue to be computed in [`redesign_models.dart:719-720`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/app/redesign_models.dart#L719-L720); new prefixes are `RC` (`RECEIVE`), `PY` (`PAY`), `AO` (`ACCOUNT_OPENING`).

---

## 3. UI, Flows & Navigation

### 3.1 Navigation (5-Tab Bar Unchanged)

Keep the 5 tabs in [`lib/app/app.dart:252-281`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/app/app.dart#L252-L281) unchanged: `Home`, `Stock`, `Cash`, `History`, `More`.

- **`More` tab** ([`lib/app/more_tab.dart`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/app/more_tab.dart)): add `Accounts` row above `Reports` (with live subtitle summary, e.g. `Receivables PKR 12,000 · Payables PKR 5,000` or `Customers and suppliers`).
- **`Home` quick actions** ([`lib/app/home_redesign.dart:497-530`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/app/home_redesign.dart#L497-L530)):
  - Row 1 (unchanged): `Sell` (primary filled) + `Buy` (outlined), 48dp height, 12dp gap.
  - Row 2 (new, 8dp below Row 1): compact secondary pair `Receive` (`Icons.south_west_rounded`) + `Pay` (`Icons.north_east_rounded`), 48dp height (`AppTokens.touch`), outlined/tonal neutral style (`p.surface` / `p.divider` border, `p.green` / `p.amber` icon tints) so `Sell` / `Buy` remain visually dominant.
  - **320dp & large-text (`textScale > 1.3`) fit:**
    - Normal text (`<= 1.3x`): 2 equal `Expanded` buttons (`~138dp` each at 320dp with 16dp outer padding + 12dp gap); icon `18dp` + `6dp` gap + `Flexible(Text(..., maxLines: 1, overflow: TextOverflow.ellipsis))` — matches `_HomeAction` ([`home_redesign.dart:565-581`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/app/home_redesign.dart#L565-L581)).
    - Large text (`> 1.3x`): stack `Receive` and `Pay` vertically (full width, 48dp minHeight) so labels never truncate or collide at 200% font scale.

### 3.2 Adding an Account (Manual + Android System Contact Picker)

Two entry points, both opening the same `AddAccountSheet`:
1. `More -> Accounts -> + Add account`
2. Inline `+ New` button inside the `Sell` / `Buy` account picker sheet.

**Fields in `AddAccountSheet`:**
- `Name` (required, non-empty)
- `Phone` (optional, numeric/phone keyboard)
- `Note` (optional, multiline)
- `Opening balance` (optional; amount field + segmented choice: `None` / `They owe me` / `I owe them`, defaulting to `None`).
- **`Pick from contacts` button** (Android only): fills `Name` and `Phone` from a single chosen contact; user can edit before saving.
- **No WhatsApp contact import.**

**Android Contact Picker approach (Day 1, Zero New Plugins, Zero `READ_CONTACTS` Permission):**
- Add a dedicated Kotlin helper `android/app/src/main/kotlin/com/smartkhata/smart_khata_app/ContactPicker.kt` wired into [`MainActivity.kt`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/android/app/src/main/kotlin/com/smartkhata/smart_khata_app/MainActivity.kt#L21-L24) (exact same pattern as [`ReceiptSharing.kt`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/android/app/src/main/kotlin/com/smartkhata/smart_khata_app/ReceiptSharing.kt#L12-L64)).
- MethodChannel: `smart_khata/contact_picker`, method `pickPhoneContact`.
- Intent: `Intent(Intent.ACTION_PICK, ContactsContract.CommonDataKinds.Phone.CONTENT_URI)`.
- In `onActivityResult(requestCode = 7104)`: query only `DISPLAY_NAME` and `NUMBER` from the returned single-row `data.data` URI via `contentResolver.query(...)`, which Android temporarily grants read access to without `READ_CONTACTS`.
- **Manifest impact:** **Zero** `<uses-permission>` added (`READ_CONTACTS` is NOT requested). No `pubspec.yaml` / `pubspec.lock` change.
- **Graceful failure:** catch `ActivityNotFoundException` (no contacts app) and return `null` or typed error `UNAVAILABLE` so manual entry always works.

### 3.3 Sell / Buy Screen Account & `Paid now` Flow

In [`TradeFlow`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/app/trade_page.dart#L112) and [`TradeReviewSheet`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/app/trade_review_sheet.dart#L9):
- Default account chip/row: **`Walk-in (Cash sale)`** / **`Walk-in (Cash purchase)`**. Existing 1-tap cash flow is unchanged.
- Tapping the chip opens a searchable account picker sheet with active accounts (showing live balance pill), `Walk-in`, and inline **`+ New`**.
- When an account is selected:
  - Show a **`Paid now`** numeric input pre-filled with the trade `total` (so accidental credit never happens; owner taps `0` / clears for full udhaar, or enters a partial amount).
  - Show quick pills: `Full cash`, `Full udhaar (0)`.
  - Show derived summary row: `On account: PKR <total - paid>` (positive/receivable tone on Sell, caution/payable tone on Buy).
  - Validate `0 <= paid <= total` (and on Buy, `paid <= availableCash`).
- `TradeSavedPage` ([`trade_page.dart:2036`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/app/trade_page.dart#L2036)) displays `Paid now`, `On account`, and a `View account` action when linked to an account.

### 3.4 Visual Guardrails Checklist

- Deep Navy `#1B365D` (`AppTokens.primary`) via [`tokens.dart`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/app/design/tokens.dart#L118) and `context.khata`.
- **0 `FontWeight.w600`** in `lib/` (verified 0 hits on `ab18e91`; use `AppTokens.weightRegular` / `weightMedium` / `weightBold`).
- **0 `"bulk"`** in `lib/` (verified 0 hits on `ab18e91`).
- **RTL-safe chevrons** on all new rows (`Directionality.of(context) == TextDirection.rtl ? Icons.chevron_left : Icons.chevron_right`, matching [`chips_rows.dart:204-205`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/app/design/components/chips_rows.dart#L204-L205)). Note: existing `more_tab.dart:78` and `home_redesign.dart:315,353` still use hardcoded `Icons.chevron_right` and can be cleaned up in the UI batch.
- **48dp touch targets** (`AppTokens.touch`) on all buttons, picker rows, and icon buttons.

---

## 4. Customer-Safe WhatsApp Sharing (No PDF Engine Yet)

### 4.1 One-Tap `wa.me` Polite Reminder

- Shown/enabled on Account Detail **only when `account.phone` normalizes to a valid phone number**.
- **Pakistan phone normalization** (new helper `lib/core/phone.dart`):
  | Input | Normalized (`wa.me` digits) | Valid? |
  | --- | --- | --- |
  | `0300 1234567` | `923001234567` | Yes |
  | `+92-300-1234567` | `923001234567` | Yes |
  | `00923001234567` | `923001234567` | Yes |
  | `3001234567` | `923001234567` | Yes |
  | `923001234567` | `923001234567` | Yes |
  | `042-1234567` (landline) | `92421234567` (accept 10–13 digits starting `92`) or flag invalid | Warn |
  | `12345` | `null` | No (button disabled/hidden) |
- **Pre-filled text template (polite, plain):**
  - Receivable (`balance > 0`): `Assalam-o-Alaikum {name}, your current balance at {shopName} is {money(balance)}. Thank you.`
  - Payable (`balance < 0`): `Assalam-o-Alaikum {name}, our current payable balance with {shopName} is {money(-balance)}. Thank you.`
- **Android launch:** add `"openWhatsApp"` to [`ReceiptSharing.kt`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/android/app/src/main/kotlin/com/smartkhata/smart_khata_app/ReceiptSharing.kt) (using `Intent(Intent.ACTION_VIEW, Uri.parse("https://wa.me/$digits?text=${Uri.encode(text)}"))`). Zero new plugins. If `ActivityNotFoundException` occurs, fall back to `ReceiptShare.text(text)`.

### 4.2 Statement Image (PNG via `ReceiptCard` Engine)

Reuse the exact `RepaintBoundary` -> `toImage(pixelRatio: AppTokens.receiptRatio)` -> `ReceiptShare.temporaryPng` -> `FileProvider` pipeline in [`lib/app/customer_receipt.dart:303-375`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/app/customer_receipt.dart#L303-L375):
- New `StatementCard` widget wrapped in `Theme(data: khataLightTheme())` with fixed `width: AppTokens.receiptWidth` (360dp).
- Shows: shop name, account name, generated date, last **10–15** linked effective entries (short date, label like `Sale S012` / `Received RC003` / `Return SR001`, signed impact), and net balance pill (`Due to shop` / `We owe you` / `Settled`).
- Footer: `Statement by Smart Khata` with `BrandMark(size: 14)`.

### 4.3 Customer Privacy Checklist (Mandatory on Statement Image & `wa.me` Text)

| Field | Allowed on Statement Image? | Reason |
| --- | --- | --- |
| Shop name, account name, date | Yes | Identifies statement |
| Invoice label (`S012`), entry type, amount, net balance | Yes | Core balance statement |
| Item cost / purchase cost / COGS | **NEVER** | Supplier pricing leak |
| Profit / margin | **NEVER** | Internal business metric |
| Freight / allocated freight | **NEVER** | Internal landing cost |
| Stock count / remaining qty | **NEVER** | Internal inventory |
| Cash drawer balance | **NEVER** | Internal liquidity |
| Internal UUIDs / `operation_id` / `sequence` | **NEVER** | Internal DB keys |
| Private `account.note` or `transaction.note` | **NEVER** | May contain private owner remarks |

---

## 5. Quick Side-Check on 4 Live Screenshot Findings (Read-Only Diagnosis)

| # | Screen | Root Cause on `main` @ `ab18e91` | Exact File / Line |
| --- | --- | --- | --- |
| 1 | **Backup and restore** | The string `"Backups are unencrypted ZIP files, limited to 100 MB. A checksum detects damage, not authenticity..."` sits inside `const ExpansionTile(title: Text('Details'), children: [...])`. It was not removed or relocated during Wave 2 polish. | [`lib/app/backup_page.dart:482-492`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/app/backup_page.dart#L482-L492) (text at line `488`) |
| 2 | **Return items** | `const InfoBanner(R.saleReturnPolicyHint)` renders unconditionally whenever `_isSale` is `true` — it does not check whether the sale contains IMEI-tracked phone lines, and it was not moved behind `InfoButton` ([`buttons.dart:119`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/app/design/components/buttons.dart#L119)). | [`lib/app/transaction_detail.dart:1009-1012`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/app/transaction_detail.dart#L1009-L1012); string in [`app_en.arb:163`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/l10n/app_en.arb#L163) & [`redesign_strings.dart:164`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/l10n/redesign_strings.dart#L164) |
| 3 | **Settings (`Shop name`)** | `Shop name` is currently a read-only `ListTile`. Making it editable only requires `UPDATE settings SET business_name=? WHERE id=1` (plus `notifyLedgerChanged()` / invalidating `snapshotProvider`). All readers fetch it live: `app.dart:48,58` (`snapshotProvider`), `redesign_models.dart:854,868` (`receipt()`), `backup_page.dart:107,119`, `backup_service.dart:380,385`. **Currency** (`PKR`) and **Time zone** (`Asia/Karachi`) stay locked by SQL `CHECK` constraints (`shop_database.dart:937`) and backup manifest validation (`backup_service.dart:280-281`). | [`lib/app/appearance.dart:134-151`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/app/appearance.dart#L134-L151); [`shop_database.dart:937`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/data/shop_database.dart#L937); [`backup_service.dart:280-281`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/data/backup_service.dart#L280-L281) |
| 4 | **Line-item lists (`Purchase P001` etc.)** | Repeating rows call both `MoneyRow(..., rowCurrency: true)` (`PKR <lineTotal>`) and `UnitPriceText(...)` (which internally uses `AmountText` with default `currency: 'PKR'`, printing `<qty> × PKR <unitPrice>`). Same `PKR` repetition appears in other trade/receipt row lists. | Primary: [`lib/app/transaction_detail.dart:274-283`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/app/transaction_detail.dart#L274-L283) (also lines `369, 381, 398, 1074, 1081, 1227, 1235, 1245`), [`lib/app/design/components/money.dart:14,107-125,137`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/app/design/components/money.dart#L107-L125). Also in: [`lib/app/customer_receipt.dart:237,254`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/app/customer_receipt.dart#L237-L254), [`lib/app/trade_page.dart:1190,1576,1602,2126,2135`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/app/trade_page.dart#L1190), [`lib/app/trade_review_sheet.dart:114,123,169`](file:///home/antigravity/hussainshahzad350/smart_khata_pos/lib/app/trade_review_sheet.dart#L114-L169). |

---

## 6. Phased Implementation Plan (6 Small Batches)

| Batch | Scope | Files Touched | Tests to Add / Update | Parallel-Safe? |
| --- | --- | --- | --- | --- |
| **B1** | Schema v3, migration `2 -> 3`, pre-migration safety backup, v1/v2/v3 restore validation | `lib/data/shop_database.dart`, `lib/data/backup_service.dart`, `lib/data/ledger_commands.dart` (minimal `verifyLedger` equation update) | New `test/migration_v2_to_v3_test.dart` (mirroring `test/migration_v1_to_v2_test.dart`), update backup/restore tests | Sequential (foundation) |
| **B2** | Account CRUD, `ACCOUNT_OPENING`, `RECEIVE`/`PAY`, udhaar `postTrade` & return math, `cancelLatest`/`reverseEntry` rules | `lib/data/account_commands.dart` (new part file or extension on `ShopDatabase`), `lib/data/ledger_commands.dart`, `lib/data/shop_database.dart` | New `test/accounts_udhaar_ledger_test.dart` (full/partial/zero cash, overpay, returns after settlement, reversals, IMEI linkage) | After B1 |
| **B3** | Pure helpers + Android platform channels (Pakistan phone normalization + `ContactPicker.kt` + `openWhatsApp` in `ReceiptSharing.kt`) | `lib/core/phone.dart`, `android/.../ContactPicker.kt`, `android/.../MainActivity.kt`, `android/.../ReceiptSharing.kt` | New `test/phone_normalization_test.dart` | **Parallel with B2** (non-overlapping files) |
| **B4** | Accounts UI (`More -> Accounts`, list/search/archive, `AddAccountSheet`, Account detail, `Receive`/`Pay` sheet, `Home` quick buttons) | `lib/app/accounts_page.dart`, `lib/app/account_detail_page.dart`, `lib/app/add_account_sheet.dart`, `lib/app/more_tab.dart`, `lib/app/home_redesign.dart`, `lib/app/app.dart`, `lib/app/redesign_providers.dart`, `lib/l10n/app_en.arb`, `lib/l10n/redesign_strings.dart` | New `test/accounts_ui_test.dart` (320dp + 200% text scale, RTL chevrons, `ContactPicker` mock) | After B2 + B3 |
| **B5** | Sell/Buy account picker + `Paid now` + `TradeSavedPage` + Reports `Receivables`/`Payables` + Transaction detail updates | `lib/app/trade_page.dart`, `lib/app/trade_review_sheet.dart`, `lib/app/reports_page.dart`, `lib/app/transaction_detail.dart`, `lib/app/redesign_models.dart`, `lib/app/entry_card.dart`, `lib/app/ledger_view.dart` | Update trade/report widget tests + new udhaar trade UI test | After B2 (partial overlap on `redesign_strings.dart` — serialize string edits or merge cleanly) |
| **B6** | Customer-safe WhatsApp `wa.me` + `StatementCard` PNG export (+ optional polish fixes for Findings 1–4 from Section 5) | `lib/app/statement_card.dart`, `lib/app/account_detail_page.dart`, optionally `lib/app/backup_page.dart`, `lib/app/appearance.dart`, `lib/app/design/components/money.dart` | New `test/statement_privacy_test.dart` (asserts zero cost/profit/freight/stock/cash/UUID/note leakage) | After B3 + B4 |

---

## 7. Open Questions & Decisions to Confirm Before B1

1. **Running balance vs per-invoice settlement allocation:** This spec uses the simpler **Running Account Balance** model (no settlement-to-invoice link table). Confirm we do *not* need per-invoice aging/due dates in v3.
2. **Customer overpayment / advance:** When a customer pays more than their current receivable balance via `RECEIVE`, should the app allow a negative balance (advance credit) with a warning, or cap `RECEIVE` at the current balance?
3. **Finding 1 (`Backup and restore` Details):** Should the `100 MB` / checksum text remain hidden inside the collapsed `Details` `ExpansionTile`, or be trimmed/rewritten completely?
4. **Finding 4 (`PKR` repetition):** Should `UnitPriceText` drop `PKR` when used inside a card that already shows `PKR` on the row total (e.g. `2 × 45,000` with `PKR 90,000` right-aligned)?
5. **Protected path approval:** Implementing B1 and B2 requires modifying `lib/data/**` (currently in the protected paths list). Explicit approval is required before starting B1.
