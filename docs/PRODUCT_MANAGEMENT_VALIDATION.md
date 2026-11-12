# Product editing and unarchiving: 1.1.3+5

Implemented 7 November 2026 after the owner reported both actions missing.

## Behavior

- Stock → product → pencil (Edit product) opens the current name, code, category, suggested selling price and low-stock threshold. Save changes updates the same product ID. Blank code/category/threshold clear those optional values. Blank threshold disables the alert; zero is a valid threshold.
- Validation excludes the edited product from its own duplicate-code/name checks. Other products, including archived ones, retain their code reservation. Similar names require confirmation. SQL uniqueness also protects against a concurrent code collision.
- Product details refresh immediately after saving. Stock search uses the updated name/code, and new sales use the updated suggested price.
- Stock has All items, Low stock and Archived filters. Archived products remain searchable and show their retained quantity/value with an Archived badge. Open a product and tap Unarchive product to make the same product available again in Buy, Sell and stock-entry forms. Archived products can also be edited while remaining archived.
- Archived detail hides new stock/trade actions until the product is restored. The archive confirmation explains where to find it later. The Archived list omits the Add product floating button.
- At enlarged text sizes, Stock filter buttons wrap and product form labels remain readable. Light/Dark screen references cover 360 dp at normal and 200% text size.

## Accounting and compatibility

Editing changes only catalogue columns. It does not rewrite transaction headers, quantities, stored prices, allocated freight, historical cost, stock movements, cash movements or stock projections. As in the existing schema, transaction views join the current product name; renaming a product therefore changes its displayed name on earlier entries while retaining their posted financial values.

Unarchiving changes only the active flag. It creates no stock, cash, capital or profit. No database schema or backup format changes were needed. Backup/restore checks cover edited archived records and unarchiving the restored product with its stock intact. Catalogue writes honor the existing backup maintenance lock.

## Evidence

Regression coverage is in `test/product_management_test.dart`, `test/backup_test.dart` and `test/remaining_visuals_test.dart`. Final test, analysis and release evidence is in `docs/verification/product-management-release.json`; local logs use the `tmp/product-management-` prefix.

The final full suite passed all 115 tests, including comparison against 66 golden references without updating them in that run. The 12 new references cover Archived list, archived details and Edit product at Light/Dark × 100%/200% text. The existing Stock references were updated for the third filter and its enlarged-text wrapping.

`flutter --no-version-check analyze --no-pub` reported no issues. The final test and analysis logs are `tmp/product-management-final-tests.log` and `tmp/product-management-analysis-final.log`. Build using `flutter --no-version-check build apk --release --target-platform android-arm64`; keep its normal release plugin-registration step enabled.

APK: `output/android/smart-khata-1.1.3-release.apk`, using the existing signing certificate. After the owner reconnected the Vivo V2025 on 7 November 2026, `adb install -r` succeeded, upgrading 1.1.2+4 to 1.1.3+5. The original first-install time remained 1 November 2026 20:08:51. The app launched successfully into the existing shop. The Archived filter, Edit product button and edit form populated with current values were inspected on the phone. The form was left without saving; no owner records were edited, archived, restored or posted during this check. USB stay-awake was enabled as requested.
