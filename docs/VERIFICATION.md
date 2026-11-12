# Phase 1 verification — 15 October 2026

Toolchain: Flutter 3.44.4, Dart 3.12.2, Android Studio JDK 21, Android SDK platforms 35/36, Build-Tools 36.0.0.

## Results

- Drift generation: passed.
- Static analysis: passed, no issues (final reporting-only harness check also run).
- Unit/widget suite: 11 tests passed. The four affected setup/layout widget tests passed again after the real-device scrolling correction.
- Ordinary Android debug APK: build passed, exit 0. Package com.smartkhata.smart_khata_app; min SDK 24, target SDK 36; arm64-v8a, armeabi-v7a and x86_64.
- Vivo V20 / V2025, Android 13 / API 33: installation and launch passed.
- Standalone device integration test: passed. It entered 40,000 cash plus 20 mice at cost 500, reviewed opening capital 50,000, saved, closed/reopened the real Drift Flutter database, and verified cash 40,000, stock 10,000, one opening entry and 20 pieces displayed.
- The device test used a uniquely named isolated database. The normal app was restored with install -r; no application data was cleared.
- Home and Stock test screenshots were exported and visually checked for readable amounts and intact layout. Automated layout checks also cover all five tabs and opening setup at 360 dp / 200% text.

On-device result: docs/verification/phase1-vivo-v20.json (passed true, no failures). Screens: docs/previews/phase1-home.png and phase1-stock.png. The separate initial-home screenshot shows the owner's normal preview, not the isolated test fixture.

## Tested behavior

Integer money parsing and bounds; signed/grouped formatting including the signed integer minimum; weighted costing and exact stock depletion; freight remainder allocation; actual existing-shop opening; persistence after reopening a file-backed database; duplicate submission deduplication; second opening rejection; invalid opening rejection; injected failure after cash insert with full rollback and corrected retry; duplicate code rejection; archival retaining stock value; no automatic suggested-capital posting.

## Preview artifact

output/android/smart-khata-phase1-debug.apk — 158,501,596 bytes.

SHA-256: CA90B1D17193E5D374073B83EA9977CFF06079FEE234B287BAFD5E3E589E3F4F.

This is the ordinary app entry point, preserved separately from the device-test APK. Use sample records until backup/restore is implemented and verified.

## Device-runner limitation and workaround

The Vivo masks the Dart VM-service URL in logcat with asterisks. The standard flutter test launcher then waits for a URL it cannot discover, leaving its injected test launcher white. The standalone test APK writes its pass/fail report inside app-private documents, avoiding log-based discovery. See docs/ANDROID_SETUP.md and scripts/run-phase1-device-test.ps1. The initial standalone attempt exposed a test-scrolling issue, which was corrected and passed on rerun.

## Remaining release checks

This does not claim PRD AT01-AT10 completion. Purchases/sales, reversals, reports and recovery belong to later milestones. Full forced-termination, physical cash/stock reconciliation, performance, TalkBack, recovery and the seven-day pilot remain required before live adoption.

## Phase 2 implementation — 15 October 2026

Purchase and sale commands and screens are implemented without changing schema version 1. Multi-product entries merge equal-price duplicate products, allocate freight exactly, validate cash/stock, preserve historical COGS, and require explicit zero/below-cost sale confirmation. Every posting uses an operation ID and one database transaction, followed by business-position reconciliation. Home shows today's sales and recorded profit; Stock and History open read-only ledger detail.

Validation: All 18 unit/widget tests passed in the final full-suite run. Static analysis passed. Tests cover the 43,500 cash / 7,500 stock / 1,000 profit sample, weighted cost, depletion, historical cost, retries, overspending/overselling, archival, loss sale acknowledgement, freight and rollback at the cash write. Physical Phase 2 verification passed on Vivo V20: purchase and sale entered through the screens, expected balances checked, database reopened, and stock movement detail checked. Result: docs/verification/phase2-vivo-v20.json; visually checked sample screenshot: docs/previews/phase2-home.png. The normal app was restored using install -r without clearing data. Cash operations, reversals/reports and backup/restore remain later milestones.


Normal Phase 2 artifact: output/android/smart-khata-phase2-debug.apk (arm64, 84,283,594 bytes).
SHA-256: 207E389AD31BF6C241F74056F825A930D530FBC9A7AA4DDD83FA02E1F7FF0850.
Native test runner: scripts/run-phase2-device-test.ps1 -DeviceId 4cd3434d. Test binaries are separate from normal app artifacts.

## Phase 3 implementation

Cash operations, stock losses, latest-effective cancellation and inclusive local-day reports/history filters are implemented. All financial writes remain atomic and idempotent. Reversals invert stored effects and retain the original records. Reconciliation checks cash, inventory projections and the business equation after posting. The sample finishes with cash 42,800, stock 7,500, net profit 800 and business position 50,300.

Validation: all 29 tests passed; static analysis is clean. Added eight service tests and three widget tests covering capital/profit separation, shortages/surpluses, losses, cancellation chains, permanent opening, duplicate cancellation protection, reversal-day reporting, type/product filters, interrupted-reversal rollback, seeded mixed command unwind, expense review, cancellation UI and 360dp/doubled-text report/history layouts. Native Phase 3 validation passed on Vivo V20. The test entered expense 200 and withdrawal 500 through the screens, verified cash 42,800 / stock 7,500 / profit 800, cancelled the withdrawal through History, verified cash 43,300 with unchanged profit, opened Reports and reopened the database. Report: docs/verification/phase3-vivo-v20.json. Sample screenshot: docs/previews/phase3-report.png. The normal APK was restored with install -r and no data clear.


Normal Phase 3 APK: output/android/smart-khata-phase3-debug.apk (arm64, 104,330,042 bytes).
SHA-256: FEAE86FFEB1F574649133CC2D79E16496F9CAEF731332B4DC22D648715743A2A.
Native runner: scripts/run-phase3-device-test.ps1 -DeviceId 4cd3434d. Backup/restore and full release acceptance remain pending.

## V4 visual redesign — 16 October 2026

Shared light-theme surfaces, tabs, forms, receipts, Saved pages, reports and backup/restore screens now follow the owner's v4 brief. Static analysis is clean; all 40 regression tests pass, including populated 360 dp / 200% text layouts and atomic rejection after a draft's available cash changes.

The isolated Vivo V20 / Android 13 visual integration test passed with no framework exceptions. It captured all five tabs, Review, Saved and four enlarged-text views; verified system Back returns Home; checked exact reversal balances and ledger reconciliation; and inspected a verified backup. The normal app is restored with install -r, preserving the owner's database. No fixture transactions were posted to the owner's ledger. See V4_VALIDATION.md, V4_SCREENSHOTS.md and verification/v4-vivo-v20.json for evidence and release limits.

## Dark mode and consistent banners — 16 October 2026

All 45 tests pass and static analysis is clean. New appearance persistence, system-theme tracking, save failure, dark color contrast, equal banner heights and dark Reports scrolling checks pass. The expanded isolated Vivo run passed with no rendering exceptions and produced 29 light/dark/large-text captures. Settings, main tabs, Reports, invalid expense, Review/Saved and system Back were exercised alongside ledger/reversal/backup verification. Normal app and original screen-awake setting were restored. Evidence: APPEARANCE_VALIDATION.md, APPEARANCE_SCREENSHOTS.md and verification/appearance-vivo-v20.json.

Banner correction verified: the reduced 160 dp / 256 dp background band stays behind overlapping foreground cards, with fixed tabs restored. All 45 tests and static analysis pass. The refreshed isolated Vivo run passed without framework exceptions; its 29 captures and device report replace the earlier appearance evidence. Normal app and original phone screen setting were restored without clearing records.
