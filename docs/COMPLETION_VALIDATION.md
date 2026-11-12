# Revised-plan completion and release verification

Validated on 25 October 2026. This follows the approved Phase A foundation and implements the revised plan's Phases B, C and D. Phase E automated, optimized-device and compatible-update checks are recorded below; its manual usability/accessibility gates and Phase F's real shop pilot remain open.

## Delivered behavior

- Home shows Cash available, Stock value, today's Sales and Profit, equal Sell/Buy actions, and five recent events. Total worth is in Reports.
- Buy and Sell have product search, recently used products, quantity steppers, a sticky total and Review action. Invoice/reference and note live under More details. The review sheet shows the total and cash before/after, preserves the draft on Back or errors, and blocks repeated confirmation while saving.
- A saved trade returns to Home with latest-entry Undo. Undo uses the same linked reversal rules as cancellation: it restores exact stored values and refuses an entry once a newer effective posting exists. Zero/below-cost sale prices still require explicit acknowledgement.
- Stock rows show name, quantity/status and sale price. Costs stay in details. Empty stock disables Sell with Buy first. Stock loss is available from product details.
- Cash separates Money in, Money out and Count cash, with the standard expense categories available directly.
- History shows each cancelled pair as one struck original with a Cancelled chip, while preserving both postings in storage and details. Date headings appear once. Reversals outside the original date range still contribute the correct cash correction. Main history lists load 50 rows at a time.
- Reports has one range control and Profit hero, followed by Sales, Costs and Owner money. Zero rows are hidden; empty ranges explain that no activity exists. Current total worth is explicitly current, independent of the selected report period.
- Backup has a single reminder, collapsible technical details, verified restore and its existing safety-copy gate. A successful Android Save updates the backup date and opens Share backup. Cancelling Save leaves that date unchanged. Merely opening a chooser does not claim a completed external transfer.

The ledger schema and integer-paisa accounting rules remain unchanged. The update uses version 1.1.0+2 and the existing signing key, as explicitly requested.

## Automated evidence

`flutter analyze`: no issues. The final Flutter suite contains 75 passing tests, including financial, recovery, posting retry/rollback, Undo, history filtering and UI checks. There are 38 golden reference images. The new populated-screen matrix covers Home, Stock, Cash, History, Reports, Sell and trade review at 360 dp, in Light and Dark, at 100% and 200% text scale.

Acceptance coverage:

- AT01: the specified investment/purchase/sale/expense/withdrawal cycle reconciles cash, stock and profit in ledger tests and on the phone.
- AT02: weighted average and exact depletion are checked in trade tests.
- AT03: buying ten at 400 plus 500 freight costs 4,500, leaves cash 45,500 from 50,000, and consumes 450 cost on the next single-unit sale.
- AT04: overselling and insufficient-cash purchases leave no partial entries, checked in automated tests and on the phone.
- AT05: later purchases retain earlier sale costs and profit.
- AT06: linked cancellation/Undo restores exact balances; repeated or stale cancellation is rejected.
- AT07: stock loss, personal withdrawal and signed cash differences are reconciled independently of profit.
- AT08: duplicate operation IDs are idempotent; an injected SQL failure rolls back the header, stock and cash, and the same operation can retry. A real Android process kill precisely during a pending commit has not been claimed as tested.
- AT09: backup restores into a fresh database and survives reopen; corrupt, incompatible and unsafe archives preserve the existing records. The phone also passed a real Drift/Android restore. An owner-controlled off-phone copy remains a pilot action.
- AT10: mixed cash/stock postings and reversals pass full ledger reconciliation.

Core coverage is in foundation_test.dart, trade_test.dart, ledger_test.dart and backup_test.dart. Revised workflow coverage is in remaining_flows_test.dart, remaining_visuals_test.dart and backup_widget_test.dart.

## Vivo V20 performance and native backup check

Evidence: [phone report](verification/completion-vivo-v20.json). The probe uses its own Android application ID, runtime-checked before creating records. It requires Dart release mode and runs against real app-private SQLite through the Android opener. It never seeds the owner's app database. The temporary verification app was removed after collecting evidence.

Dataset: 2,000 products and 20,000 postings before measurement: opening, 10,000 sales and 9,999 purchases, including real transaction lines, stock/cash movements and stock projections. The ledger reconciled before measurement.

- Product loading plus name/code matching: 16, 34, 15, 15 and 19 ms. Maximum 34 ms; target below 1,000 ms.
- Actual single-product sale posting, including full reconciliation: 470, 520 and 450 ms. Maximum 520 ms; target below 2,000 ms.
- Sample financial cycle: cash Rs42,800, stock value Rs7,500, profit Rs800; exact loss reversal, invalid-posting atomicity, duplicate retry and fresh-database recovery passed.
- Native Android Share backup chooser opened successfully with a FileProvider URI. The chooser was dismissed without selecting a recipient. This proves native handoff, not remote delivery.

These timings measure loading/matching and posting, not the owner's end-to-end time to type and complete a sale. Android's final update cold activity launch was 2,377 ms and includes native startup.

## Compatible installed APK

[APK and installation evidence](verification/completion-release.json). File: output/android/smart-khata-1.1.0-release.apk, 20,921,671 bytes, ARM64 optimized release, Android debuggable=false.

SHA-256: `582291003F2350BFCD64209AFCD7EDD2D6B4FCEC3B74ECFD5BDEA124850235CD`.

The signing certificate matches Phase A. Android accepted `adb install -r`, upgrading 1.0.0+1 to 1.1.0+2 without clearing app data. First installation time remained 15 October 2026 22:04:02. The installed app launches to Welcome because the owner ledger was already empty after the previously authorized sample-data reset. The large performance fixture was kept in the separate verification package.

This build keeps the current development signing key by the owner's explicit choice. It does not claim a newly provisioned production keystore.

## Remaining owner acceptance

Use [the seven-trading-day pilot checklist](PILOT_CHECKLIST.md). The remaining gates are TalkBack on the actual phone, a trained owner's single-product sale within 20 seconds, an externally retained backup, and seven actual trading-day reconciliations against paper cash and stock records. Physical counts and elapsed trading days cannot be completed by automated fixtures. The app remains in sample/testing use until the owner accepts those checks.

[Installed welcome screen](previews/completion/installed-device.png) and [populated Home from the isolated performance fixture](previews/completion/home-device.png) were inspected directly. The shared-chooser capture is retained locally under previews/completion for native evidence; it is not part of the public screenshot gallery.
