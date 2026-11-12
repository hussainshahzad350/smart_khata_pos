# Existing stock after setup: 1.1.2+4

The owner approved a way to record existing inventory omitted during first-time setup. This update continues without the phone, as requested.

## Behavior

Open Stock → Stock options (three dots) → Add existing stock, or use Add existing stock in product details. Select an active product or create one in the form. Enter a positive whole quantity, its original cost per piece (zero is allowed), and an optional note. Enter only pieces missing from the app's records.

Review shows quantity, cost, added stock value, owner capital increase, stock value after posting and identical cash before/after. Back to edit retains the draft. Confirmation records stock movements and an owner investment atomically. Cash and profit do not change. Later sales use the combined weighted inventory cost without changing earlier sale costs.

History labels the entry Existing stock added and shows product quantities. Entry detail shows the stock/capital contribution and no cash change. The normal latest-effective-entry cancellation rule applies, reversing exact quantities, costs and investment. Create replacement after cancellation opens the existing-stock form.

The feature uses the existing INVESTMENT type with transaction lines and stock movements. It does not change the schema, opening capital, earlier postings or backup format. Reports include the stock contribution under owner investment. New purchases continue through Buy and reduce cash.

## Verification

Validated 1 November 2026: the full Flutter suite passed all 102 tests against 54 golden references, without updating references in the final run. Logs: `tmp/existing-stock-final-tests.log` and `tmp/existing-stock-visual-check.log`.

`flutter --no-version-check analyze --no-pub` reported no issues. Log: `tmp/existing-stock-analysis-final.log`. Dependencies were resolved from the local cache before the Android release build; no dependency upgrades were requested.

Tests cover unchanged cash/profit, capital reconciliation, weighted costs, retry idempotency, exact cancellation and cancellation order, invalid/archived products, overflow, transaction rollback after an injected failure, zero-cost quantities, backup inspection/restoration, Stock navigation, review before saving, draft retention, new-product creation at normal and 200% text, and the replacement route.

Final test and analysis results, APK signature and file hash are recorded in `docs/verification/existing-stock-release.json`. Test/build logs are under `tmp/existing-stock-*`.

Release artifact: `output/android/smart-khata-1.1.2-release.apk`. Build with `flutter --no-version-check build apk --release --target-platform android-arm64`. Use Flutter's normal release build dependency step: a standalone development `pub get` followed by `build --no-pub` can leave `integration_test` in the generated Android registrant, causing Java compilation to fail. The normal release build regenerates that file for release.

Visual references cover the form and review in Light/Dark at 100%/200% text, 360 dp wide. Phone installation and native keyboard checks remain pending; no owner data was cleared or posted during this work.
