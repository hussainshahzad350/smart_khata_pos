# Smart Khata

Offline Android stock and cash app for a new or existing shop.

The revised plan's Phases A-D are implemented: branding, daily trade flow, latest-entry Undo, simplified stock/cash/history/reports, and backup sharing. Version 1.1.3+5 adds product editing and unarchiving, using the existing signing key. See [product management validation](docs/PRODUCT_MANAGEMENT_VALIDATION.md), [existing-stock validation](docs/EXISTING_STOCK_VALIDATION.md), [UI polish validation](docs/UI_POLISH_VALIDATION.md), and [previous completion verification](docs/COMPLETION_VALIDATION.md) for changes, checks and earlier device timings.

The manual TalkBack/usability checks and [seven-trading-day shop pilot](docs/PILOT_CHECKLIST.md) remain. The current build is for the owner's sample/testing stage.

## Setup

Version 1.1.6+8 adds itemized sale/purchase receipts, shorter labels, right-aligned amounts and separate stock/cash owner contributions. See [receipt validation](docs/RECEIPT_VALIDATION.md), [usability polish validation](docs/USABILITY_POLISH_VALIDATION.md) and [previous design clarity validation](docs/DESIGN_CLARITY_VALIDATION.md).

Appearance: More → Settings → Appearance supports Light, Dark and System, saved on this device. Screens use the compact shared theme and simplified report groups. See [follow-up validation](docs/APPEARANCE_VALIDATION.md).

Toolchain used: Flutter 3.44.4 stable, Dart 3.12.2; Android SDK platforms 35 and 36 / build tools 36.0.0; Android Studio JDK 21. Dependencies are resolved in pubspec.lock. Android minimum remains the Flutter template default pending the actual target phone.

```
flutter pub get
flutter pub run build_runner build
flutter analyze
flutter test
flutter run
```

Android licenses must be reviewed using `flutter doctor --android-licenses` by the developer. Connect an Android phone or start an emulator for device checks.

## First use

1. On Welcome, optionally enter the shop name, then choose Set up my shop; or Restore backup.
2. Enter the actual available cash. Add products for existing stock and enter their actual quantities and unit costs.
3. Review and confirm. Opening capital equals cash plus inventory cost, recorded once. No starting amount is silently posted.
4. Restart and check the balances. Export a backup to a destination outside the phone and retain independent pilot records.

If existing stock was skipped, open Stock → Stock options (three dots) → Add existing stock. Select or create a product, enter only the missing quantity and original cost, then review and confirm. The same action is available in product details. This increases stock and owner capital, leaving cash and profit unchanged. Use Buy for new cash purchases.

To edit a product, open it in Stock and tap the pencil button. Name, code, category, suggested selling price and low-stock alert are editable. To restore an archived product, open Stock → Archived → product → Unarchive product. Stock quantity, inventory cost and previous financial entries are retained.


## Architecture

Riverpod owns dependency loading; Flutter forms hold temporary input only. ShopDatabase owns validation and atomic SQL transactions through Drift/SQLite. Posted amounts are integer paisa. Wide integer intermediates handle weighted costs and proportional freight. Stock balances are a rebuildable projection of movements. Business cash is calculated from the ledger.

See docs/PLAN.md and the original Smart_Khata_Complete_Documentation.pdf for scope and acceptance gates.

## Android foundation integration test

Run flutter test integration_test/foundation_test.dart -d emulator-5554 after an emulator or phone is available. The test uses a uniquely named app-private database and exercises the real Drift Flutter opener, opening review, saving, database close/reopen and persisted stock. It does not use the production database name.

On this host the emulator boots with Vulkan disabled: emulator -avd Medium_Phone_API_36.1 -no-window -no-audio -no-snapshot -gpu swiftshader_indirect -feature -Vulkan. This is a local test workaround, not an application requirement.






