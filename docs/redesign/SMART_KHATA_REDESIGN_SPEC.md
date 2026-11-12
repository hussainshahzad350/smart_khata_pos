# Smart Khata Redesign Spec v1.2

Scope: Home, Sell, Buy, Receipt (new), History and Transaction detail.
Date: 7 November 2026. Owner: Shahzad Hussain.
Place this file at `docs/redesign/SMART_KHATA_REDESIGN_SPEC.md` in the repo.

---

## 0. Context and hard constraints

Smart Khata is an offline, single-device Flutter Android app for a computer-accessories shop (stock, purchases, sales, cash). Stack: Flutter, Riverpod, Drift/SQLite. English UI, PKR, whole-piece quantities, cash-only transactions.

This is a UI/UX and presentation redesign. Do NOT change:
- ledger rules, costing (weighted average), freight allocation, reversal rules, reconciliation, backup/restore;
- database schema (unless section 9 says a migration is unavoidable; if so, stop and report first);
- the existing theme palette, light and dark themes. Use existing tokens only.

Out of scope: Stock, Cash, More, Reports, Settings, Backup screens. Leave them working as they are.

Precedence: if this spec conflicts with the older planning PDFs or an installed `smart-khata-ux` skill (old blue palette, "Purchase/Sale" button wording, review screens full of technical lines), this spec wins.

## 1. Owner decisions (apply everywhere)

1. **Technical details live in the backend.** The UI shows results, never mechanics. Never show: average cost, freight allocation per item, cost of goods, profit on a sale, cash before/after, stock-impact lines, or "technical" helper sentences.
2. **Keep only guards that prevent mistakes:** hard errors (not enough stock, not enough cash), the below-cost confirmation, and cancellation confirmation with a reason.
3. **History and Receipt are separate things.** History is the owner's record list. A Receipt is a customer-facing shareable card.
4. **Receipt never shows** profit, cost, stock availability, cash balance, internal IDs, or notes.
5. **No wasted space.** Compact, scannable screens; more content visible without scrolling.
6. Home profit has a small eye button to hide or show it.
7. Activity lists are grouped under date headers so old entries are never mistaken for today's.

## 2. Global UI rules

**Tokens.** Colors, spacing, radii and text styles come from the existing theme/token files. No hardcoded colors, font sizes or numbers inside widgets. If a token is missing, add it to the token file, not the widget.

**Spacing.** Screen padding 16. Gaps between sections 12 to 16 (not 24). Card padding 16. Type uses two weights only (regular and semibold). No empty boxes, no fixed heights on text containers.

**Touch.** All tap targets at least 48x48 dp. Inputs at least 48 dp tall; 56 dp for primary money fields.

**Money format (one formatter, used everywhere).**
- Thousands separators always (1,250).
- No ".00": show paisa only when non-zero (PKR 983.88).
- Inputs format as you type: digits plus one decimal point, max 2 decimals, numeric keyboard.
- Home summary rounds to whole rupees for display only (half up). Ledger values stay exact paisa.
- "PKR" prefix is smaller than the number, baseline-aligned.
- Money is integer paisa in domain and data layers. Never `double`.

**Plurals.** Use localisation plural rules (ICU in ARB): "1 piece", "2 pieces", "1 item", "3 items". Never "1 pieces".

**States.** Every screen defines loading (skeleton, not blank), empty, error (plain message + Retry), and large-text behaviour (works at 200% scale in light and dark themes, nothing clipped).

**Accessibility.** Contrast 4.5:1 for normal text. Icon-only buttons have labels. Each list row reads as one sentence for TalkBack. Do not use color alone for status. Use directional APIs (`EdgeInsetsDirectional`) so RTL can come later.

**Interaction safety.** Disable Confirm while saving. Keep entered data after an error. Create the operation ID when a draft starts and reuse it on retry. Show success only after the commit.

**Shared components to build or extract** (single implementation each; all screens reuse them):
`MoneyText`, `AppSearchField`, `ProductResultTile`, `LineItemCard` (Sell and Buy variants), `QuantityStepper`, `StickyTotalBar`, `ConfirmSheet`, `ActivityTile`, `DateGroupHeader`, `InfoStrip`, `StatusChip`, `ReceiptCard`.

## 3. Home

Layout, 360 dp reference, top to bottom:

1. **App bar, 56 dp.** Title = business name. No subtitle, no icons.
2. **Info strip, 40 dp, only when needed**, one at a time. Priority: backup overdue (7+ days), then low stock. Tap opens Backup, or Stock filtered to low stock.
3. **Summary card** (padding 16, radius 12, border, no shadow):
   - "Cash available" caption, then the PKR amount directly below it, large, left-aligned.
   - Divider.
   - Two columns: "Sales today" and "Profit today". A small eye icon button beside the Profit label (48 dp tap area, adds no height) hides or shows the profit value only. When hidden, the value shows dots. The choice is remembered across restarts (default: shown).
   - Row: "Stock at cost" left, value right.
   - Tapping the card opens Reports for today.
4. **Sell (filled) and Buy (outlined)**, 56 dp tall, equal width, 12 dp gap, icon plus label.
5. **"Recent activity"** header with "See all" (opens History).
6. **Activity list grouped by date.** Small date headers (Today, Yesterday, then "5 Nov"), then rows of 60 dp. Latest 6 rows across groups. If nothing happened today, the first header is the latest day with activity.

Row anatomy (`ActivityTile`, shared with History): 40 dp tinted icon circle, title, subtitle (items and time), trailing amount (green "+" money in, dark "-" money out, none for stock-only). Whole row is tappable and opens that record's Transaction detail (section 7).

| Record | Title | Subtitle | Amount |
|---|---|---|---|
| Sale, one item | Sale | VGA Cable China x 1, 3:42 PM | +PKR 250 |
| Sale, several | Sale | Airpod AIR 6 + 1 more, 3:42 PM | +PKR 2,750 |
| Purchase | Purchase | 2 items, 11:28 AM | -PKR 1,800 |
| Expense | Expense, Transport | note, 10:05 AM | -PKR 200 |
| Owner withdrawal | Owner withdrawal | 9:15 AM | -PKR 500 |
| Investment | Investment added | 9:00 AM | +PKR amount |
| Other income | Other income | time | +PKR amount |
| Stock loss | Stock loss | USB Mouse x 1, 4:10 PM | none |
| Cash adjustment | Cash adjustment | Counted cash, 8:30 PM | +/-PKR amount |
| Opening setup | Opening stock | 12 items, 7 Nov | none |
| Cancellation | Sale cancelled | Reverses 3:42 PM sale | -PKR amount |

A cancelled original keeps its row with a small "Cancelled" caption. Opening postings collapse into one row.

**Data (Asia/Karachi local day).** Cash = ledger sum (never stored). Stock at cost = sum of product balances. Sales today = today's sales; reversals count on the day they are posted. Profit today = net recorded profit for today, same formula as Reports. Refresh on app resume, at day rollover, and after any posting. Home only reads.

**States.** Loading: skeleton card plus 4 skeleton rows. Empty: "No activity yet. Record your first sale or purchase." Error: "Couldn't load your shop figures." with Retry.

**Space target.** At least 5 activity rows visible on a 360x800 dp phone with no info strip.

## 4. Sell workflow

### 4.1 Sell screen
- App bar: back arrow, "Sell".
- **One search field only.** Typing shows results inline below it (replaces the old search field plus Choose product button plus dialog). Result row (`ProductResultTile`): name, default price, "In stock 3" (or "Low stock" tag); out-of-stock products shown disabled with "Out of stock". Tapping a result adds a line with quantity 1 and the default price, clears the search, and closes the keyboard.
- **Recently used**: one horizontally scrollable row of chips, shown only while the sale has no items. Tapping a chip adds the line the same way. Once an item exists, the chip row is hidden.
- When empty, one short hint: "Search or tap a recent item to start."
- **Line item card** (`LineItemCard`, about 88 dp):
  - Row 1: product name (up to 2 lines), "In stock N" in secondary text, trash icon button (48 dp) on the right.
  - Row 2: compact `QuantityStepper` (minus, tap-to-type number, plus), price field (PKR, prefilled, formatted), line total right-aligned. At large text scale the line total moves to its own row.
  - Plus is disabled at the stock limit. Typing more than stock shows an inline error: "Only 2 pieces in stock".
  - Removing a line shows a snackbar with Undo.
- Do NOT show "Cash available" on Sell.
- Optional "More details" (invoice reference, note) as a collapsed row at the end of the list, with enough bottom padding to clear the sticky bar.
- **Sticky bottom bar** (`StickyTotalBar`): Total on the left, "Review sale" button on the right. When disabled, one specific line says why: "Add a product", "Enter price for Airpod AIR 6", or "Fix quantity for ...".

### 4.2 Confirm sale sheet (compact, replaces the old review sheet)
- Title "Confirm sale". Items as `name x qty` with line amount. One Total row ("Collect PKR 2,750"). No subtotal, no duplicate totals, no profit, no cash before/after.
- If any price is below cost or zero: an amber note "Some prices are below cost" with "Continue anyway" (explicit confirmation required by the ledger rules). Never show the cost amount.
- Buttons: "Confirm sale" (filled), "Back to edit" (text).
- Saving state disables both buttons. On failure: "Sale wasn't saved. Your details are still here." with Retry.

### 4.3 Sale saved screen (Receipt entry point)
Shown after a successful commit (replaces Sell in the stack):
- Success header "Sale saved".
- The `ReceiptCard` preview (section 6).
- Buttons: **Share receipt** (filled), **New sale** (outlined), **Done** (text, returns to Home).

## 5. Buy workflow

### 5.1 Buy screen
Same structure and shared components as Sell, with these differences:
- App bar title "Buy".
- Line item: cost field replaces price field. Cost is required and greater than zero (no prefill). Helper text under the field: "Last cost PKR 1,200" when a previous cost exists. Product row shows "In stock N" (not "available").
- **Extras** (one collapsed row): freight (optional, PKR), invoice reference, note. Freight is a single field for the whole purchase. NEVER show per-item freight or any allocation in the UI; the backend allocates it.
- Search with no matching product offers "Add 'xyz' as new product", which opens a small sheet (name, optional code, category, default sale price) using the existing product creation service, then adds the line.
- **Cash guard:** if the total exceeds available cash, the bottom bar shows "Not enough cash. Available PKR 13,147" and the button is disabled. The posting service still re-checks inside the write transaction and returns the same message. Otherwise cash is not shown.
- Sticky bar disabled reasons: "Add a product", "Enter cost for Airpod ANC Original".
- Confirm sheet "Confirm purchase": items with line amounts, a Freight row only when freight is above zero, one Total row ("Pay PKR 1,800"). No cash before/after, no stock or average-cost lines, no helper sentences.
- Purchase saved screen: "Purchase saved", short items summary, **New purchase** and **Done**. No receipt for purchases.

## 6. Receipt (new, customer-facing)

A receipt is generated from a posted sale. It is a card image, not a screen of the History list.

**Entry points:** the Sale saved screen, and "View receipt" on a sale's Transaction detail. Both open `ReceiptScreen(transactionId)`: the card centered on a neutral background, with **Share** and **Share as text** buttons and a back arrow.

**Card content (nothing else):**
- Shop name (large); optional shop phone if set in Settings (see below).
- "Receipt S001", date and time.
- Items: name, quantity x unit price, line amount.
- Total.
- "Paid in cash".
- Footer: "Thank you".

**Never on the card:** profit, cost, stock or availability, cash balance, internal IDs or operation IDs, invoice reference, notes.

**Rendering and sharing:**
- The card always renders in a light style (white background, dark text), regardless of app theme, so the shared image is consistent.
- Capture via `RepaintBoundary` to PNG, fixed logical width 360 dp, pixel ratio 3. Height grows with items.
- Share through the system share sheet (WhatsApp or any app). Reuse the app's existing file-share mechanism used by backup export. Only if none exists, add a single dependency (`share_plus`), verify compatibility with the pinned Flutter/Dart versions first, and report it.
- "Share as text" sends a plain-text version of the same content.
- Temporary image files go in app cache and are deleted after sharing.

**Cancelled sales:** the card shows a clear "Cancelled" mark, and Share is disabled.

**Receipt number:** display as `S` plus a zero-padded per-type counter (S001). Derive it deterministically from posting order of original sale entries (entries are immutable and never deleted). Do not add a column unless unavoidable (see section 9).

**Safety by design:** `ReceiptData` is a dedicated immutable class containing only the customer-safe fields above. It must not have cost, profit, or stock fields at all, so a leak is impossible by type.

**Optional, only if time allows:** Settings fields "Shop phone" and "Receipt footer text". If skipped, the card uses shop name only.

## 7. History redesign

History is the owner's record list. It has no receipt content.

### 7.1 History list
- App bar: "History" with a calendar icon button for a date range.
- Filter chips in one scrollable row: All, Sales, Purchases, Cash, Stock. (Cash = expense, other income, investment, withdrawal, adjustment. Stock = losses and opening.)
- List grouped under date headers with `ActivityTile` rows (same component as Home). Ordered by posting sequence, newest first. Lazy pagination (50 per page), stable ordering.
- States: loading skeleton, empty ("No records yet"), filtered-empty ("Nothing matches these filters" with a Clear filters button).

### 7.2 Transaction detail (owner view)
Opened from History and Home rows.
- Header: type and number (for example "Sale S001"), date and time, status chip: Posted or Cancelled.
- Items: name, quantity x unit price, line amount. Total. Payment ("Cash"). Invoice reference and note if present.
- Buttons by situation:
  - Sale: **View receipt** (filled).
  - **Cancel entry** (destructive text button), only when the entry is the latest effective original; otherwise hidden. Opening postings never show it.
- If cancellation is not possible, show one plain line: "Only the latest entry can be cancelled. Cancel P002 first." with a link to that entry.
- Not shown anywhere on this screen: cost, profit, stock levels. (Profit and cost totals live only in Reports.)
- A cancelled entry shows a link to its reversal record, and the reversal links back.

### 7.3 Cancel flow
Bottom sheet: title "Cancel this sale?" (or purchase, expense, etc.), required reason field, one plain sentence of consequence ("The sale will be reversed and the items returned to stock."), buttons "Cancel entry" (destructive) and "Keep". Use the existing cancellation service (exact reversal); do not change its logic. On success, show a snackbar "Entry cancelled" and refresh Home and History.

## 8. Strings (centralise in localisation files)

Home: Cash available, Sales today, Profit today, Stock at cost, Sell, Buy, Recent activity, See all, "No activity yet. Record your first sale or purchase.", "Backup overdue. Last backup {n} days ago", "{count, plural, =1{1 item} other{{count} items}} low on stock".
Sell/Buy: "Search products", "Search or tap a recent item to start.", "Recently used", "In stock {n}", "Out of stock", "Only {n} {pieces} in stock", "Review sale", "Review purchase", "Confirm sale", "Confirm purchase", "Back to edit", "Collect PKR {x}", "Pay PKR {x}", "Not enough cash. Available PKR {x}", "Some prices are below cost", "Continue anyway", "Sale saved", "Purchase saved", "Share receipt", "New sale", "New purchase", "Done", "Last cost PKR {x}", "Extras".
History: History, All, Sales, Purchases, Cash, Stock, "No records yet", "Nothing matches these filters", Clear filters, Posted, Cancelled, View receipt, Cancel entry, Keep, "Entry cancelled".

## 9. Data and architecture rules

- Presentation calls application services through Riverpod providers; widgets never compute money or write stock/cash.
- View models (immutable, display-ready): `HomeSnapshot`, `ActivityItem`, `SaleDraftView`, `ReceiptData`, `TransactionDetail`. Mapping from ledger to view models is unit-tested.
- Backend-only calculations (average cost, freight allocation, COGS, profit contributions) stay inside the posting service and are not exposed to the UI layer except where Reports already needs them.
- Receipt display numbers and activity grouping are derived by queries. If a persisted receipt number turns out to be unavoidable, STOP and report before adding a migration.
- Keep `const` constructors, sliver lists for long lists, keys by transaction ID, and scoped providers (`select`) to avoid whole-screen rebuilds.

## 10. Implementation plan for Codex (one prompt, checkpointed)

Work in milestones. After each: run `flutter analyze` and the tests, fix problems, commit with the message shown, then continue. If blocked or if a decision is not covered here, stop and report.

0. **Read and plan.** Read this spec, `AGENTS.md`, the theme/tokens, existing Home/Sell/Buy/History code and shared widgets. Output a short plan with files to touch. (No commit.)
1. **Foundations.** Money formatter, plural strings, shared components from section 2, tests. Commit: `feat(ui): shared components and money formatting`.
2. **Home.** Section 3, `HomeSnapshot`, eye toggle with persisted preference, date grouping. Commit: `feat(home): compact summary and dated activity`.
3. **Sell.** Section 4 including Sale saved screen (receipt preview can use a placeholder until step 5). Commit: `feat(sell): inline search, compact lines, saved screen`.
4. **Buy.** Section 5. Commit: `feat(buy): compact purchase flow`.
5. **Receipt.** Section 6, `ReceiptData`, `ReceiptCard`, `ReceiptScreen`, image export and share. Wire it into Sale saved and detail. Commit: `feat(receipt): shareable sale receipt`.
6. **History and detail.** Section 7. Commit: `feat(history): filtered dated list and transaction detail`.
7. **QA pass.** Walk all acceptance items below, fix gaps, update the README or docs with notes. Commit: `chore: redesign QA fixes`.

## 11. Acceptance checklist

**Global**
1. No hardcoded colors, sizes or text styles in the new or changed widgets.
2. Money formatting identical everywhere; no "1 pieces"; no ".00".
3. 200% text scale and dark theme: no clipping, all actions reachable.
4. `flutter analyze` clean; no new warnings.

**Home**
5. Cash, stock, sales and profit match the ledger after sale, purchase, expense, withdrawal and cancellation.
6. Activity grouped under date headers; every row has a time; opening stock is one row.
7. Eye button hides only the profit value and keeps its state after restart.
8. At least 5 rows visible on 360x800 dp.

**Sell**
9. One search field; adding a product takes one tap; quantity 1 and default price prefilled.
10. Quantity above stock is blocked with the inline message; out-of-stock items cannot be added.
11. Below-cost or zero price requires explicit "Continue anyway"; no cost figure is shown.
12. Confirm sheet has no profit, no cash before/after, no duplicate totals.
13. Double-tapping Confirm creates exactly one sale.

**Buy**
14. No per-item freight and no technical lines anywhere; freight appears only as a single row when above zero.
15. Total above cash is blocked with the exact message, and the service also rejects it.
16. New product can be added from the search without leaving the flow.

**Receipt**
17. Card contains only the fields in section 6; `ReceiptData` has no cost, profit or stock fields.
18. Image shares via the system share sheet; text share works; cancelled sale disables sharing.
19. Receipt renders identically in light and dark app themes.

**History**
20. List and detail contain no receipt layout; filters and date range work; pagination is stable.
21. Cancel entry appears only for the latest effective original; reason is required; cancelling twice is impossible.
22. Detail never shows cost or profit.

**Tests required**
- Unit: money formatter, plural strings, activity grouping and date headers, `HomeSnapshot` mapping, `ReceiptData` builder, receipt-number derivation.
- Midnight boundary: entries at 23:59 and 00:01 Asia/Karachi land on the correct days.
- Widget/golden: `ReceiptCard` at 360 dp with 1 and 6 items; `LineItemCard` at 200% text scale.
- Integration (in-memory Drift): sell, buy, cancel, and the double-submit case.

## 12. Assumptions made (change before running if you disagree)

1. Profit today is **net** recorded profit (matches Reports).
2. Home shows **whole rupees**; detail screens show paisa only when non-zero.
3. Buttons say **Sell** and **Buy**; records say Sale and Purchase.
4. A **minimal confirm sheet** remains for Sell and Buy because money moves and the ledger rules require a summary. It can be removed later in favour of save-with-undo.
5. "Last cost" helper on Buy is kept as a typo guard.
6. Purchases get no receipt.
7. Shop phone and footer text for receipts are optional extras.
