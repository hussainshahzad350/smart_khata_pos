# Implementation plan and decisions

Source: Smart_Khata_Complete_Documentation.pdf v1.0, 15 October 2026. Follow its Phase 0-5 sequence; do not expand into cloud, credit or ordinary returns.

## Confirmed baseline — 15 October 2026

- Flutter Android, offline, one device, English, PKR, whole-piece stock, full immediate cash payment.
- Support both new businesses and existing shops: opening actual cash plus optional existing stock at stated cost.
- Opening capital = actual cash + opening inventory value; no automatic PKR 50,000 posting.
- Service income, when later implemented, is optional other income separate from accessory sales. No unrecorded historical activity is invented.
- Preserve the PDF schema refinements: source_line_id on movements, signed report contributions, reversals without copied source lines.
- Use Riverpod and Drift from the project TRD. These explicit project choices override the general Flutter skill defaults.
- Target shop phone: Vivo V20 (confirmed by owner). ADB confirmed Android 13 (API 33), with arm64-v8a support. The app currently targets API 24 minimum; physical-device behavior remains to be verified.

## Phase 0 — baseline

Confirmed scope above. Naming uses snake_case SQL and the transaction types from the schema. Sample sequence: cash 50,000; purchase 20 mice at 500; sell 5 at 700; expense 200; withdraw 500. Expected final cash 42,800, inventory 7,500, profit 800, position 50,300.

## Phase 1 — foundation (complete)

- [x] Flutter Android scaffold and locked dependency resolution.
- [x] Integer paisa, weighted cost, freight allocation utilities.
- [x] Version 1 local schema with foreign keys, source lines and report columns.
- [x] Atomic one-time opening posting and operation-ID retry protection.
- [x] Catalogue creation, duplicate name warning, unique code, search, low stock filter, archival.
- [x] Existing stock entry and explicit opening balance review.
- [x] Shared blue/neutral theme and five navigation destinations.
- [x] Static analysis passed; all 11 automated tests passed (opening persistence/retries, rollback after cash insert, code uniqueness, archival, money/cost/freight, setup and opening form at 360 dp / 200% text).
- [x] Android APK built, installed and launched on Vivo V20 / Android 13. On-device setup and database-close/reopen integration test passed; normal app restored with its data preserved.
- [x] Automated layout checks: all five navigation destinations and opening form at 360 dp / 200% text. Physical-device visual and TalkBack review remain pending.

Phase 1 stores opening balances in the same atomic commit as movements. Stock projection must be checked/rebuilt against ledger before restore in Phase 4. Other posting types are schema-ready but intentionally have no command/UI implementation yet.

## Phase 2 — purchases, sales and stock (complete)

Multi-line purchase/freight and sale; cash/stock validation; warning confirmation for zero/below-cost prices; historical COGS; product movement detail; validate 43,500 cash / 7,500 stock / 1,000 gross profit. Re-estimate afterward.

## Phase 3 — cash, corrections and reports (complete)

Investment, income, expense, withdrawal, cash adjustment and stock loss. Latest-effective-original cancellation with exact inverses. Date filters and signed report contributions. Validate the final sample and mixed reconciliation.

## Phase 4 — recovery

Versioned export manifest/checksum; staged validation; pre-restore safety backup; recoverable replacement; migration checks and seven-day reminder.

## Phase 5 — acceptance and pilot

AT01-AT10; interruptions and repeated submission; physical-device usability/accessibility; 2,000-product / 20,000-entry performance measurement; signed APK with external signing key; seven-trading-day shop pilot. No real balances until recovery passes.



## Current resume checkpoint

See docs/ANDROID_SETUP.md. Emulator boot and SDK archive checksum are verified. The earlier approval-service blocker is resolved: Build-Tools 36.0.0 is installed. Phase 1 Android build and on-device integration checks passed. The normal preview is installed on Vivo V20. Phase 2 purchase/sale implementation and Vivo verification passed. Phase 3 cash operations, corrections and reports are implemented and verified on Vivo V20. Phase 4 backup and recovery is next.





## Phase 2 progress

Implemented atomic purchase/sale posting, freight allocation, full-payment entry/review screens, cash/stock checks, low-price acknowledgement, immutable COGS, Home sales/profit and ledger detail. Financial and UI tests pass. Normal APK build, static analysis, all 18 tests and isolated purchase/sale/reopen verification on Vivo V20 passed. The normal Phase 2 app was restored without clearing data. No schema change or application-data reset is required.


## Phase 3 progress — 15 October 2026

Implemented investment, withdrawal, operating expense, optional other income, actual cash count adjustment, and stock loss with weighted historical cost. Category/reason and explicit effect reviews are required. Owner capital is separate from profit. Opening remains permanent.

Cancellation appends exact inverse movements and signed contributions, with original source-line references and no copied reversal lines. Eligibility is checked atomically against the latest effective original, ignoring prior reversals. History supports inclusive local-day, type and product filters; reports separate sales, COGS, gross/net profit, income, expenses, losses, adjustments, investments and withdrawals. A device clock warning appears if the reporting day predates the previous posting. Phase 2 freight remainder ties now consistently use product ID, as specified.

The full 29-test suite passed, including the final sample, mixed-sequence unwind, failures during cancellation, historical cost restoration, reversal-day reports, cash review/cancellation widgets and enlarged-text report layouts. Native cash-entry, cancellation, report and database-reopen verification passed on Vivo V20. The normal Phase 3 APK is installed. Schema version remains 1; no app data reset is used.


## Current visual brief — 16 October 2026

The owner's pasted v4 redesign brief supersedes older visual instructions. Light-theme redesign is complete across existing tabs, transaction flows, tools, review/saved and error states. The schema, financial commands, existing records and backup format are preserved. Static analysis, all 40 regression tests and the isolated Vivo V20 visual/navigation run passed. See docs/V4_VALIDATION.md and docs/V4_SCREENSHOTS.md for delivery evidence, deliberate visual differences and remaining release acceptance work.

## Appearance follow-up — 16 October 2026

Completed Light/Dark/System selection with device-local persistence, shared banner heights across every screen including Saved, and Reports grouped/styled with the common tabs and cards. Static analysis is clean, all 45 tests pass, and the isolated Vivo V20 run passed without rendering exceptions. The normal updated APK is installed with existing shop data preserved. See APPEARANCE_VALIDATION.md and APPEARANCE_SCREENSHOTS.md for evidence.

Owner's banner correction: keep the gradient behind the foreground cards and controls, remove the opaque page sheet, retain fixed tabs and reduce the shared banner by 24 dp (160 dp normal / 256 dp enlarged text, plus safe inset). History's summary uses a bordered foreground card for readability. Financial behavior remains unchanged.
