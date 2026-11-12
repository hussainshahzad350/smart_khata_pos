# UI follow-up: 1.1.1+3

Completed 30 October 2026. The owner approved these changes after reviewing the revised UI/UX suggestions. Final delivery proceeds without the phone at the owner's request; installation and native verification of this update remain pending.

## Changes

- Money displays whole rupees without `.00`, while keeping actual paisa: `PKR 1,250`, `PKR 1,250.50`, `PKR 1,250.01`. Stored integer-paisa amounts and accounting calculations are unchanged.
- Trade-save Undo explicitly expires after five seconds. Flutter's action snackbars otherwise default to persistent; this update sets `persist: false`. Switching tabs or opening/leaving a route dismisses existing feedback.
- Home combines cash, stock value and today's profit in one card, with compact sales and grouped recent activity. Section spacing, equal Sell/Buy actions and five recent entries remain.
- Home and History show product names and quantities for trades. Up to two products appear in the list, followed by the number of additional products. Transaction details retain all lines.
- Older transactions explain why cancellation is unavailable and link to the latest entry. Cancellation rules and linked reversals are unchanged.
- Purchase freight is collapsed initially. Entered freight persists when folded, appears in the collapsed summary and remains included in the total.
- Skipping the optional Welcome name opens a dedicated setup route. Back returns to Welcome. Setup uses floating field labels and additional space around the existing-stock control; review actions remain separate at enlarged text sizes.

## Checks

- `flutter test --reporter expanded`: 88 tests passed. Log: `tmp/ui-polish-final-tests.log`.
- `flutter analyze`: no issues. Log: `tmp/ui-polish-analyze.log`.
- 46 golden images, including eight new setup/review references. The screen matrix covers Light/Dark and 100%/200% text at 360 dp. The final test run passed against the saved references without updating them.
- Regression checks cover Undo timing and dismissal on tabs/routes, product quantities and multi-product summaries, older-entry cancellation guidance, retained/invalid freight, and skipping the Welcome name with non-overlapping setup controls.
- No owner database reset or sample posting was performed for this update. Automated fixtures use isolated databases.

## Release

APK: `output/android/smart-khata-1.1.1-release.apk`. Package, version, signing certificate and hash are recorded in [release evidence](verification/ui-polish-release.json). Build log: `tmp/ui-polish-release-build.log`.

This update is not claimed as installed or verified on the phone. Native first-time setup, keyboard behavior and Undo should be checked on the device when it is available. Previous release device performance results are recorded separately and were not rerun for this update.

Preview references: [Home](../test/goldens/remaining_home_light-100.png), [setup](../test/goldens/polish_opening_light-100.png), [setup at 200% text](../test/goldens/polish_opening_light-200.png).
