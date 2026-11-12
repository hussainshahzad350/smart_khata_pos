# Short labels and receipts — 1.1.6+8

## Changes

- Home and History use “Stock only” for existing-stock additions and “No payment” for other zero-cash activity.
- Stock uses “Unit price”. Home recent activity omits posting times; History retains them.
- Monetary summaries and list amounts align to the right edge. Label/value rows stack at enlarged text sizes.
- Sale and purchase details now show a receipt with shop name, actual reference, posting date, payment status, item names, quantities, unit prices, right-aligned line totals, subtotal, freight and final payment. Internal stock costs and freight allocation remain available under Accounting details.
- Sale/purchase review uses the same item layout. Confirm and Back to edit remain visible below the scrolling content.
- Reports separates stock contributions, cash contributions and withdrawals under Owner funds. The stock split respects the selected date range and reversal posting dates. No stored record or schema changes.

## Explanation of the owner's PKR 4,800

Read from the installed phone's existing-stock entry details:

- T007: 3 Power Cable Branded × PKR 200 = PKR 600.
- T006: 9 VGA Cable Branded × PKR 300 = PKR 2,700.
- T004: 10 VGA Cable China × PKR 150 = PKR 1,500.

These total PKR 4,800 of existing inventory added at cost, with zero cash and profit effect. Reports now labels this amount Stock added.

## Validation

- Long-receipt tests cover 31 products, exact item/freight totals, scrollability and accounting details at normal and 200% text.
- Owner-stock report test covers separation from cash contributions and exact cancellation-day filtering.
- Existing regression coverage now checks that Home recent activity omits times.
- Added sale and purchase receipt screenshot references for light/dark and normal/200% text.
- Final full regression run passed all 118 tests against the updated screenshot references, without updating them again. No missed-tap warnings or test exceptions were reported.
- Final code analysis reported no issues. The long-receipt tests also open Accounting details after scrolling and confirm the expanded content is present.
- Release build succeeded. Signature verified and matches the existing app's certificate.
- Updated the original package `com.smartkhata.smart_khata_app` in place to 1.1.6+8. Its first-install timestamp remains 1 November 2026 at 20:08:51; update timestamp is 7 November 2026 at 22:46:14. The separately installed `.verification` package was not used for this update.
- Verified the original Al-Fajar Mobiles shop on the phone: cash PKR 13,047, stock PKR 42,699.37 and 32 products remain. No owner records were saved during checks.
- Reopened purchase P002: 30 product lines; subtotal PKR 37,103 plus freight PKR 3,000 equals the original PKR 40,103 total. Verified the actual sale S005 receipt for PKR 250.
- Verified short labels, no times in Home activity, right-aligned amounts and Stock added PKR 4,800 in the all-dates report. Returned the original app to Home.
- All 10 native checks passed. [Release evidence](verification/receipt-release.json).

## Evidence

- Before device captures: `output/receipt-before-1.1.6/`
- After device captures: `output/receipt-1.1.6/`
- Code analysis: `tmp/receipt-analysis.log`
- Final tests: `tmp/receipt-tests.log`
- Build: `tmp/receipt-build.log`
