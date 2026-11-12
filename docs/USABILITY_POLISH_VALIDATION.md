# Usability improvements — 1.1.5+7

## Changes

- Stock cards use compact padding and two aligned rows at normal text size. Long names wrap, unit prices remain labelled, and large text uses a vertical layout. Product gaps and the stock summary are tighter without reducing text size.
- Add product sits in a dedicated action area above navigation. The product list ends above that area; the button does not overlap stock rows.
- At enlarged text sizes, Home shows available cash followed immediately by Sell and Buy. Stock value, today's profit and today's sales follow below.
- Both History entry points show cash change with its active date range and explain that totals follow dates and filters, including opening cash when shown.
- Reports shows sales, item costs and expenses in a visible calculation. Nonzero other income, stock losses and signed cash differences appear in the same calculation, ending with net profit. Owner contributions remain separate.
- Version is 1.1.5+7. No changes to financial calculations, stored records or database schema.

## Checks

- The first full run passed 115 tests while refreshing the visual references.
- Added layout assertions that Sell and Buy are reachable without scrolling at 360 dp / 200% text, and Add product stays outside the stock list viewport.
- Code analysis reported no issues.
- Final regression run passed all 115 tests against the updated references without updating them again. Final analysis reported no issues.
- Reviewed normal and 200% text previews in light and dark mode, including Home action placement, compact stock, the separate action area, History and the profit calculation.
- Built and installed release 1.1.5+7 on the Vivo V2025 using the same signing certificate as the previous release. Signature verification passed. First-install timestamp remains 1 November 2026 at 20:08:51; updated 7 November 2026 at 21:53:48.
- Native stock screenshots show four complete cards. The first product card is 234 physical pixels tall, down from 330, at unchanged phone settings. The native list viewport ends above Add product.
- Native visible balances and catalogue count match before the update: cash PKR 13,047; stock PKR 42,699.37; today's profit PKR 0; 32 products.
- Reviewed Reports for Today and All dates. The all-dates calculation visibly reconciles PKR 3,150 sales minus PKR 2,203.63 item costs and zero expenses to PKR 946.37 net profit; owner investment is shown separately.
- No records were saved during native checks. Returned the app to Home. [Release evidence](verification/usability-polish-release.json).

## Evidence

- Before: `output/usability-polish-before-1.1.5/`
- After: `output/usability-polish-1.1.5/`
- Analysis: `tmp/usability-polish-analysis.log`
- Final tests: `tmp/usability-polish-tests.log`
- Release build: `tmp/usability-polish-build.log`
