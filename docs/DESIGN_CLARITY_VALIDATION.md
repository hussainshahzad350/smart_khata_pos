# Design clarity update — 1.1.4+6

Based on live screenshots of the installed app on the connected Vivo V2025, captured on 7 November 2026.

## Changes

- Activity rows with no cash movement display “No cash change” instead of a zero money amount, including grouped Home activity.
- Stock cards label the default selling price “Selling price / each” and use “In stock” for the normal stock status.
- Sell and Buy use “Choose product” for selecting an existing product. Catalogue creation still uses “Add product”.
- Reports keeps owner investment/withdrawals in the selected date range and displays current shop value in a separate card. The card explains that this is cash plus stock at cost, regardless of the selected range, and remains visible at zero value.
- Amount widgets now use PKR consistently with forms, receipts and text summaries. Integer-paisa storage and money calculations are unchanged.
- App version is 1.1.4+6. No database schema changes.

## Validation

- The first full test run passed all 115 tests while refreshing the affected screenshot references.
- Visual review covered updated stock cards at 360 dp with normal and 200% text and reports with 200% text. Stock content remains scrollable past the floating Add product button.
- The final analysis reports no issues. Removed three unused imports and added braces in the existing device-audit helper; its sale picker navigation now uses the revised button label.
- Final regression run: all 115 tests passed against the updated screenshot references without updating them again.
- Release APK built successfully after regenerating plugin files without concurrent test execution. Signature verified and certificate matches 1.1.3.
- Installed on the Vivo as an in-place update: version 1.1.4, build 6. First-install timestamp remained 1 November 2026 at 20:08:51; update timestamp is 7 November 2026 at 21:39:44.
- Captured and reviewed the installed Home, Stock, Reports and Sell screens. Also captured Cash, History, More and Buy. All 12 checks against the phone's visible labels passed.
- Displayed cash (PKR 13,047), stock value (PKR 42,699.37), 32 products and current shop value (PKR 55,746.37) match the before-update screens. No financial records were entered or saved during verification. Returned the app to Home.
- Release details: [design-clarity-release.json](verification/design-clarity-release.json).

## References

- Before: `output/design-review-live-2026-11-07/`
- After: `output/design-clarity-1.1.4/`
- Analysis: `tmp/design-clarity-analysis.log`
- Tests: `tmp/design-clarity-tests.log`
- Build: `tmp/design-clarity-build.log`
