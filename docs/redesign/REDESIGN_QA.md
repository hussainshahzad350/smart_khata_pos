# Smart Khata redesign QA

Final device verification: 11 November 2026 (Asia/Karachi).

Implemented against `SMART_KHATA_REDESIGN_SPEC.md` v1.2. All six pages of the supplied mockup PDF were read and visually inspected. No `AGENTS.md` was present in the repository or checked parent locations.

## Milestones and commits

0. Read and plan: completed.
1. Foundations: completed. Shared components, integer-paisa formatting/input, English ARB messages and plural accessors.
2. Home: completed. Compact summary, persistent profit visibility, dated activity, resume/midnight refresh.
3. Sell: completed. Inline search, recent products, compact lines, guarded confirmation and saved screen.
4. Buy: completed. Blank required cost, last-cost hint, Extras, inline product creation and cash guard.
5. Receipt: completed. Customer-safe data, light-only card, PNG/text sharing and cancellation protection.
6. History and detail: completed. Filters/date range, 50-record keyset pagination, safe detail and reason-required cancellation.
7. QA: completed after the final checks recorded below.

No commits were created, as requested.

## Validation

- Final full Flutter suite: **149 passed, 0 failed**. Eight new test files contain 33 new tests; existing UI/golden expectations were updated for the replacement flows.
- `flutter analyze --no-pub`: **No issues found**; no warnings or errors.
- Android release/arm64 verification build: **passed**.
- Physical phone: **Vivo V2025**, 1080x2400, density 440. Flutter viewport approximately 393x849 logical pixels. The separate `com.smartkhata.smart_khata_app.verification` package used sample records; the shop application's package and records were not accessed.
- Phone captures: Home, Sell, Confirm sale, Buy, History, Transaction detail and Receipt in both themes at 100% and 200% text size: **28 captures**, with **zero Flutter framework errors**. Saved screens at 200% in both themes are additionally covered by widget tests.
- Android image chooser opened and decoded the receipt preview. The text chooser contained the receipt number, total, payment and footer, without private fixture fields. Both choosers were dismissed without selecting a recipient.
- Receipt tests assert PNG signature, **1080-pixel width** (360 logical pixels at 3x), cache cleanup and cancelled-sale sharing protection.
- Receipt cards with one and six items are golden-tested at 360 logical pixels and 100%/200% text size. Pixel output is identical across light/dark app themes.
- The 360x800 Home space test uses Roboto, a realistic item/time subtitle and a cancelled row; five full activity rows fit without an info strip.
- In-memory Drift integration checks cover purchases, sales, expenses, withdrawals, cancellation, concurrent retries and double-tapping Confirm. Home figures are checked against ledger balances and Reports after postings and reversals.
- Midnight tests cover 23:59 and 00:01 Asia/Karachi, day headers and inclusive date filtering.

Evidence: `validation/analyze.txt`, `validation/tests.txt`, `validation/android-build.txt`, and `../previews/redesign/device/result.json` (the capture files themselves are under `docs/previews/redesign/device`).

## Acceptance items

1. **Pass** — new presentation uses existing palette/typography and named layout tokens; no palette replacement.
2. **Pass** — common integer-paisa formatter, grouped inputs, no zero-only fraction on display, English ICU plurals.
3. **Pass** — light/dark and 200% widget/golden checks, scrolling actions and physical-phone captures.
4. **Pass** — analyzer clean.
5. **Pass** — Home/Reports/ledger consistency after buy, sell, expense, withdrawal and cancellation.
6. **Pass** — dated activity with times; opening posting is one row; reversal retains its own posting position/day.
7. **Pass** — profit-only eye toggle, default shown, persisted outside the ledger; disk round-trip and new-store tests, plus a tap near the lower edge of the 48dp target.
8. **Pass** — five full rows at 360x800 without an info strip, with realistic text and a cancellation caption.
9. **Pass** — one inline search; one-tap add with quantity one and default selling price.
10. **Pass** — disabled out-of-stock results, stock-limited plus and inline plural stock error.
11. **Pass** — zero/below-cost prices require explicit Continue anyway; no cost figure in sale confirmation.
12. **Pass** — compact sale sheet has one collection total and no profit/cash-before/cash-after.
13. **Pass** — double-tapping Confirm creates one sale.
14. **Pass** — purchase freight is one optional field/confirmation row; no allocation or technical cost lines.
15. **Pass** — exact cash-guard wording in UI and posting service, including a changed-balance failure after review.
16. **Pass** — product creation within Buy search, then a selected line with blank required cost.
17. **Pass** — ReceiptData/ReceiptLine contain only customer fields; receipt builder accepts original sales only.
18. **Pass** — image/text system choosers checked on Android; cancellation disables sharing; temporary PNG cleanup tested.
19. **Pass** — receipt light/dark pixel equality at both tested item counts and text scales.
20. **Pass** — separate list/detail/receipt, working filters/date queries and stable 50-row keyset pages.
21. **Pass** — only latest effective original offers cancellation; reason required; repeated taps cannot post twice; reversal links.
22. **Pass** — all Transaction detail entry points use the safe view without cost/profit/stock availability.

## Files changed

Production:

- `lib/app/app.dart` — Home/History wiring, refresh and Done-to-Home navigation.
- `lib/app/design.dart` — additional named layout tokens only; existing palettes/themes retained.
- `lib/app/trade_page.dart` — shared Sell/Buy draft, product sheet and saved flows.
- `lib/app/trade_review_sheet.dart` — minimal guarded confirmation.
- `lib/app/receipt.dart` — compatibility exports for customer-safe receipt types/widgets.
- `lib/app/reports_page.dart` — **only** the old Transaction detail/cancellation classes and their imports replaced with a compatibility adapter. The ReportsPage implementation was retained verbatim.
- `lib/data/shop_database.dart` — insufficient-purchase-cash error wording only; posting rules and schema unchanged.
- `android/app/src/main/kotlin/com/smartkhata/smart_khata_app/MainActivity.kt` — isolated receipt sharing bridge registration/result handling.
- `android/app/src/main/res/xml/backup_paths.xml` — receipt-cache path added to the existing FileProvider.

Existing tests updated:

- `test/product_management_test.dart`
- `test/redesign_layout_test.dart`
- `test/redesign_test.dart`
- `test/remaining_flows_test.dart`
- `test/remaining_visuals_test.dart`
- `test/trade_widget_test.dart`
- `test/ui_polish_test.dart`
- `test/receipt_test.dart`
- `test/ledger_widget_test.dart`
- `test/existing_stock_test.dart`
- Home/History/Sell/confirmation goldens under `test/goldens/remaining_*`.

## Files added

Production:

- `lib/app/redesign_widgets.dart`
- `lib/app/redesign_models.dart`
- `lib/app/redesign_providers.dart`
- `lib/app/home_redesign.dart`
- `lib/app/history_redesign.dart`
- `lib/app/customer_receipt.dart`
- `lib/app/transaction_detail.dart`
- `lib/app/trade_legacy.dart` — unchanged existing stock-ledger detail extracted from the old trade file; its public export is preserved.
- `lib/l10n/app_en.arb`
- `lib/l10n/redesign_strings.dart`
- `android/app/src/main/kotlin/com/smartkhata/smart_khata_app/ReceiptSharing.kt`

Tests/tools/evidence:

- `test/redesign_foundations_test.dart`
- `test/redesign_models_test.dart`
- `test/redesign_home_test.dart`
- `test/redesign_sell_test.dart`
- `test/redesign_buy_test.dart`
- `test/redesign_receipt_test.dart`
- `test/redesign_history_test.dart`
- `test/redesign_integration_test.dart`
- Four `test/goldens/redesign_receipt_*.png` card references.
- Eight `test/goldens/remaining_*_detail_*.png` owner-detail references.
- `tool/generate_redesign_strings.py` — standard-library-only English ARB accessor generator.
- `tool/redesign_device_probe.dart` — gated release-only verification entry point, refusing the shop application ID.
- `docs/previews/redesign/device/*.png`, `result.json`, `share-verification.json`.
- This report and `docs/redesign/validation/*` logs.

## Decisions, dependencies and limits

- **No dependencies added.** Existing path/cache support and Android FileProvider/system sharing were reused. Backup export/restore behavior was not changed.
- Per your direction, no localization packages or commits were added. English ARB plural accessors are generated without a localization runtime dependency.
- Your confirmed first-backup rule: show the reminder immediately if no backup has ever been made; otherwise show it when the last backup is at least seven days old.
- You approved routing the old Reports-to-Transaction-detail entry through the new detail and updating its tests. The Reports screen implementation remains unchanged (normalized source SHA-256: `1d38f39eeb84ea17207da6b55528ecaf8c427e361864d64558dc20c529353253`).
- Shop phone and configurable receipt footer were omitted as permitted optional extras; Settings was left unchanged.
- Cards grow naturally for touch targets and large text; no fixed 88dp text container is imposed. The info strip respects the global 48dp touch minimum.
- No ledger, costing, allocation, reversal, reconciliation, schema or backup-format changes. Stock, Cash, More, Settings and Backup screen implementations were preserved.
- Recipient delivery was not attempted; verification stops at the Android system chooser. No open questions remain.
