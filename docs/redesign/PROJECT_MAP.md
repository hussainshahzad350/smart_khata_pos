# Smart Khata project map

Static review of the local checkout. References use repository-relative paths and one-based lines. Screen file lengths include blank lines and comments. Layout behavior on a running device is **unverified**.

## 1. Stack and environment

- Flutter 3.44.4 stable and Dart 3.12.2 in the installed SDK cache metadata (`C:/src/flutter/bin/cache/flutter.version.json`). App version 1.1.6+8, Dart constraint ^3.12.2 (`pubspec.yaml`).
- Android namespace and ordinary application ID `com.smartkhata.smart_khata_app`. Flutter Gradle defaults resolve in the installed SDK to min 24, target 36, compile 36 (`android/app/build.gradle.kts:12–32`, SDK `packages/flutter_tools/gradle/src/main/kotlin/FlutterExtension.kt:22–34`). Java and Kotlin JVM 17. Release is non-debuggable AOT but signed with the debug signing configuration. The opt-in Gradle property `verificationBuild=true` changes package suffix to `.verification` and the label. No product flavors declared in the module. Actual installed APK configuration is **unverified**.
- State/DI: `flutter_riverpod ^3.4.3`. Database: `drift ^2.35.2`, `drift_flutter ^0.3.1`, `sqlite3 ^3.5.2`. Routing: Flutter Navigator, MaterialPageRoute and modal routes. Localisation: Flutter text plus English Dart strings and ARB. Sharing: Android platform channels and intents. Fonts/icons: Roboto theme, Material Icons enabled, `cupertino_icons ^1.0.8`; no custom font assets registered.
- Other runtime packages: `path_provider ^2.1.6`, `path ^1.9.1` for locations, `uuid ^4.6.0` for identifiers, `archive ^4.5.2` and `crypto ^3.0.7` for backup packaging and integrity. Dev: Flutter test and integration_test SDK packages, flutter_lints ^6.0.0, drift_dev ^2.35.1, build_runner ^2.15.1.
- Registered assets: `assets/branding/ledger-mark.png` and `splash-mark.png`. Branding directory also has their SVG sources and app-icon PNG/SVG. Native sharing and backup handlers live in `android/app/src/main/kotlin/com/smartkhata/smart_khata_app/{ReceiptSharing,MainActivity}.kt`.

## 2. Folder map

```text
lib/
  main.dart                 Flutter entry point and Riverpod scope
  app/                      Screens, routing, shared UI, query/command adapters
    app.dart                Root, bottom navigation, stock, product and opening
    design.dart             Theme, tokens, shared and legacy UI
    appearance.dart         Theme preference and settings
    backup_page.dart        Backup and restore UI, document channel
    cash_page.dart          Cash commands and loss form
    customer_receipt.dart   Customer receipt, capture and share
    entry_card.dart         Legacy ledger entry presentation
    existing_stock_page.dart  Owner-supplied stock workflow
    feedback_navigation.dart  Navigation feedback observer
    glossary.dart           Shared English ledger terminology
    history_redesign.dart   History filtering, pagination and grouping
    home_redesign.dart      Dashboard and profit visibility
    ledger_events.dart      Shared revision notifier
    ledger_view.dart        Legacy ledger projection and date labels
    receipt.dart            Compatibility export
    redesign_models.dart    Query adapters, command adapters and view models
    redesign_providers.dart Riverpod wiring for queries, details and navigation
    redesign_widgets.dart   Reusable trade and activity widgets
    reports_page.dart       Financial reports and legacy history route
    trade_legacy.dart       Committed ledger lines or stock movements
    trade_page.dart         Sell/Buy draft, product creation and saved route
    trade_review_sheet.dart Shared trade confirmation
    transaction_detail.dart Owner detail and cancellation
    welcome_page.dart       Branding and unopened-shop welcome
  core/                     Checked finance helpers and app metadata
    finance.dart            Money input/output and cost arithmetic
    app_info.dart           App information
  data/                     SQLite schema, ledger operations, backup and trade DTOs
    shop_database.dart      Drift connection, schema, product and trade commands
    shop_database.g.dart    Generated Drift base
    ledger_commands.dart    Cash, stock, cancellation, and reporting extension
    trade.dart              TradeLine and below-cost exception
    backup_service.dart     Backup archive, validation and restore
  l10n/                     English strings and ARB catalog
    redesign_strings.dart   Runtime English constants and interpolation
    app_en.arb              English catalog
```

All four lib directories are flat. `lib/main.dart:5` initializes bindings and runs `ProviderScope(child: SmartKhataApp())`. `lib/app/app.dart:29–78` creates and disposes the database, loads the initial snapshot, and supplies light/dark themes, appearance preference, navigation observer and ShopHome to MaterialApp. ShopHome branches to loading, error, welcome or open-shop UI.

## 3. Architecture

Presentation resides in `lib/app`, along with application adapters in `redesign_models.dart` and providers in `redesign_providers.dart`. Domain rules are split between pure finance functions in `lib/core/finance.dart`, draft mapping in `lib/app/redesign_models.dart:143`, and transactional rules in `lib/data/shop_database.dart:130` and `ledger_commands.dart`. The redesigned flow generally goes widget → query/command adapter → concrete ShopDatabase → SQLite. The adapters still take the concrete database and handle Drift QueryRow; several legacy widgets do likewise.

| Widget/site | Direct database, persistence, or money responsibility |
|---|---|
| ShopHome and snapshot | `lib/app/app.dart:29–47,330–366` constructs RedesignQueries in snapshot and reads DB provider to inject into routes. |
| ProductDetailPage | `lib/app/app.dart:866,893,970,1015,1095` refresh, archive/restore writes, average cost calculation and movement-query callback. |
| ProductPage | `lib/app/app.dart:1226–1284` loads products, parses price, updates or inserts directly. |
| OpeningPage | `lib/app/app.dart:1339,1458–1498` reloads products, parses cost and cash, multiplies/sums opening amounts and invokes openShop in review callback. |
| CashPage | `lib/app/cash_page.dart:40,69–175` reads balances, totals and products; computes adjustment/loss and cash/profit preview, directly posts cash or stock loss, reloads saved figures. |
| ExistingStockPage | `lib/app/existing_stock_page.dart:49,70–119` reloads products, computes cost/stock preview, calls postExistingStock and reads saved balances. |
| ReportsPage | `lib/app/reports_page.dart:10,122–154,225–307` directly queries cash movements and loads products, report, history and balances; computes current equity, owner cash contribution and filtered cash totals. The top-level headerProfit helper has no lib caller. |
| BackupPage | `lib/app/backup_page.dart:53–168` reads last backup directly and calls BackupService for export/restore; native documents API handles file transfer. |
| TradeFlow | `lib/app/trade_page.dart:189–216,265–281` calls mapDraft for line/aggregate previews and parses freight for review. Posting goes through TradeApplication. |
| Receipt view | `lib/app/customer_receipt.dart:78–156` initiates image capture/temp-file write and sharing via ReceiptShare. This is file I/O, outside the ledger. |
| Appearance and profit toggle | `lib/app/appearance.dart:8–50`, `lib/app/home_redesign.dart:12–62` widget actions delegate preference file writes to notifier/store. |

Formatting amounts for display is covered in §9. The opening, cash, and existing-stock review pages take callbacks that close over database operations. Keep their preview semantics and commit guards aligned when changing their presentation.

## 4. Navigation map

Routes are constructed at call sites, with no named route registry found. `lib/app/app.dart:145,330–373` establishes the push helper and tab order **Home → Stock → Cash → History → More**.

- **Startup:** LoadingSkeleton and error → WelcomePage when unopened → OpeningPage → shared ReviewPage → SavedPage. Welcome/branding live in `lib/app/welcome_page.dart`; opening in `lib/app/app.dart:1305`.
- **Home:** HomeRedesign offers Sell and Buy → TradePage with sale flag, Reports → ReportsPage, activity → TransactionDetailScreen, and See all → History (`lib/app/app.dart:637–652`, `lib/app/home_redesign.dart`). Backup reminder links to BackupPage.
- **Stock:** product list/filter → ProductDetailPage, create product → ProductPage, existing stock → ExistingStockPage. Product detail links to edit, sell/buy with product context, stock loss, existing stock and movements; archive uses confirmation (`lib/app/app.dart:400–460,580–614,844–1117`).
- **Cash:** cash entry actions route to CashPage for investment, withdrawal, expense, income or adjustment; loss is also available from product detail. Cash and existing stock push shared ReviewPage/SavedPage (`lib/app/app.dart:465–497`, `lib/app/cash_page.dart:123–179`, `lib/app/existing_stock_page.dart:86–123`).
- **History:** HistoryRedesign → TransactionDetailScreen. Detail can open original/reversal/latest entry, sale receipt or CancelEntrySheet (`lib/app/app.dart:706–712`, `lib/app/transaction_detail.dart:35–158)).
- **More:** Reports, Backup, Settings, Info. Backup can push RestoreReviewPage and show safety-copy picker; reports can open TransactionPage, a detail compatibility alias (`lib/app/app.dart:510–560`, `lib/app/backup_page.dart:135,194,360`, `lib/app/reports_page.dart:20,318,409`).
- **Trade:** TradeFlow → new-product sheet or TradeReviewSheet → replace draft with TradeSavedPage after posting. Sale saved → ReceiptScreen; New sale/purchase replaces saved with another draft; Done requests Home and pops to first route (`lib/app/trade_page.dart:199–232,492–593`). Receipt can share as image or text.

## 5. Theme and design tokens

`lib/app/design.dart:8–317` is the token/theme source. KhataTokens has light compatibility aliases; BuildContext.khata reads the brightness-aware KhataPalette.

| Role | Light | Dark |
|---|---|---|
| Canvas / surface | #F5F6FA / #FFFFFF | #141722 / #202535 |
| Ink / grey | #1F2A44 / #5F6B85 | #EDF0FA / #B8C1D5 |
| Violet / divider, field, border | #5A4BDA / #DDE1EC | #BDB2FF / #41495E |
| Avatar / info | #F5F6FA / #EEEBFF | #2C3245 / #302A4C |
| Positive / tint | #1F7A4D / #E6F3EC | #83DAAD / #193F2E |
| Caution / tint | #B45309 / #FFF2E5 | #FFCE80 / #43331E |
| Error / tint | #BB263D / #FDE8EB | #FFA0B0 / #492332 |

Primary deep #3F34A8, also both ends of the compatibility gradient. Material 3 seed #5A4BDA with primary/secondary violet, onPrimary white/light or deep/dark, onSurface ink, outline border, transparent surface tint. Other scheme roles use Flutter seed defaults. Scaffold canvas, system navigation bar surface, transparent status bar, brightness-specific system icons.

- Roboto; headlineLarge/Medium 28 w600, headlineSmall/titleLarge 20 w600, titleMedium 16 w600, titleSmall 14 w600, bodyLarge/Medium 14 at 1.45, bodySmall 12 at 1.4. Body/display apply ink. App bar title 20 w600, icons 24; navigation label 12 w600 selected / w400 unselected.
- Spacing 8/12/16/24, field inset 4, radius 12, touch 48, input 52, app bar and primary height 56, activity row 60, bottom nav 64, icon circle 40. Product price width 120, activity amount 112, compact line threshold 296, line amount 56, compact field 80, content max 480, receipt 360 at 3× capture, logo 56/splash 72, welcome title 28/splash 24, product name 2 lines, large text threshold 1.3, sheet maximum 85% height.
- App bar/card/filled button elevation 0; app bar scrolled-under 0. Card zero margin with border. Divider thickness 1, space 24, zero indents. Input canvas fill, dense, auto label, 16 all-around padding, focused violet border width 2, labels/hints 14 grey. Filled/outlined minimum 48×48, padding 16 horizontal/14 vertical, radius 12, filled purple/white; outlined violet foreground/border; text buttons minimum 48×48 with 14 w600. List tiles horizontal 16, vertical minimum 8, subtitle 12/1.4. Dialog/menu/sheet surface with transparent tint and radius 12 (sheet top corners only) and drag handle. Bottom nav surface, info indicator, selected violet, unselected grey. Unspecified component elevations/defaults are inherited.
- Occurrence counts outside `design.dart`, across handwritten lib Dart: **0** hex Color constructors, **4** Colors members, **3** fontSize declarations, **1** FontWeight member, **21** EdgeInsets/EdgeInsetsDirectional constructors with raw numeric arguments, **0** BorderRadius constructors with raw numeric arguments. Lexical count, including token-backed fontSize declarations, excluding aliases such as EdgeInsets.zero and generated Dart. Highest combined: app.dart 14 (12 insets), welcome_page.dart 5 (2 colors/2 fontSize/1 weight), backup_page.dart 4 (3 insets/1 color), cash_page.dart 2. Appearance, ExistingStock, Reports and trade_legacy each have one raw inset.

## 6. Shared components inventory

Parameters below list the principal inputs. Declarations are the authoritative signatures.

| Declaration | Purpose / parameters | Call sites |
|---|---|---|
| `lib/app/design.dart:320,344,354` SectionCard, SurfaceCard, FormList | Section surface and compatibility wrapper (child/padding); form list (children) | Home, trade, receipt, product, cash, backup, reports and forms |
| `lib/app/design.dart:367,409,504` PrimaryButton, KhataScaffold, KhataHeaderTabs | Main action (label/callback), page shell (title/body/actions/navigation), tab strip (labels/selection/callback) | Shared saved/review, most route bodies, ShopHome |
| `lib/app/design.dart:544,607,654` AmountText, MoneyRow, MoneyText | Amount/size/color/sign/alignment/currency/decoration, label + amount and style, receipt alias | Home, History activity, stock, reports, trade, detail, receipt |
| `lib/app/design.dart:666,715,838` StatusChip, EntryTile, HistoryCashSummary | Status label/tone, ledger title/subtitle/icon/amount/status/tap, cash amount/range | Receipt/detail/status, EntryCard, History |
| `lib/app/design.dart:872,940,978` StickySummaryBar, InfoBanner, ActionRow | Total/review label/callback/helper; message/tone; icon/title/subtitle/tap | Trade via StickyTotalBar, warning/retry banners, More actions |
| `lib/app/design.dart:1000,1044,1068,1272` EmptyMessage, MetricGrid, ReviewPage, SavedPage | Empty text/action; metric children; amount/facts/warning/confirm callback; SavedReceipt | Empty lists, reports, opening/cash/existing stock confirm and success |
| `lib/app/redesign_widgets.dart:42,64,113` AppSearchField, ProductResultTile, QuantityStepper | Search controller/change; product display and selection; quantity controller/enabled/limit/error/change/step | TradeFlow search, results, cart |
| `lib/app/redesign_widgets.dart:163,251,261` LineItemCard, StickyTotalBar, ConfirmSheet | Name/stock/sale/quantity widget/price widget/total/remove/lastCost; sticky summary alias; title/children/actions | TradeFlow; TradeReviewSheet and CancelEntrySheet |
| `lib/app/redesign_widgets.dart:298,308,325,429` DateGroupHeader, InfoStrip, ActivityTile, LoadingSkeleton | Day label; message/tap; title/subtitle/amount/icon/tap/cancelled; no data inputs | Home and History; Home reminder; Home/History activity; async pages |
| `lib/app/entry_card.dart:67` EntryCard | Ledger row and tap mapped to EntryTile | Legacy report/ledger presentation |
| `lib/app/customer_receipt.dart:18` ReceiptCard | ReceiptData → customer card and share image content | Receipt screen and RepaintBoundary capture |
| `lib/app/welcome_page.dart:6` LedgerMark | Size and inverse branding treatment | Welcome and branded loading |
| `lib/app/app.dart:722` ProductCard | Product data, stock display, tap | Stock list |
| `lib/app/trade_page.dart:593`, `trade_review_sheet.dart:8`, `transaction_detail.dart:165` | Product creation (DB/name), trade confirmation (sale/items/total/freight/callback), cancellation (record and reason) | TradeFlow, TransactionDetailScreen |

Consolidation candidates: EntryTile/EntryCard and ActivityTile, ProductCard and ProductResultTile, ReviewPage and ConfirmSheet content, TradeSavedPage and SavedPage, ProductPage and NewTradeProductSheet field composition. SurfaceCard, MoneyText and StickyTotalBar already wrap shared components. Preserve differing financial semantics and actions when extracting shared presentation.

## 7. Screen inventory

**Bold** counts exceed 300 lines. Shared-file counts apply to the whole file. “—” means no screen-specific provider watch/service identified. Large-text behavior refers to explicit branches or shared responsive components; runtime results remain **unverified**.

| Screen | File and lines | Main widgets | Provider / service | State handling |
|---|---|---|---|---|
| Shell/Stock/Cash menu/More | `lib/app/app.dart` **1518** | ShopHome, NavigationBar, ProductCard, action rows | snapshotProvider; DB injected | Startup loading/error, unopened, product filters and empty |
| Product detail | `lib/app/app.dart` **1518** | ProductDetailPage, metrics, actions | ShopDatabase | Archived, zero stock, action errors |
| Add/edit product | `lib/app/app.dart` **1518** | ProductPage, fields | databaseProvider read; ShopDatabase | Duplicate/archive decision, validation/save failure |
| Opening | `lib/app/app.dart` **1518** | OpeningPage, line fields, ReviewPage | databaseProvider read; openShop | Missing/invalid fields and posting error |
| Info | `lib/app/app.dart` **1518** | InfoPage, display rows | — | Static |
| Branded loading/welcome | `lib/app/welcome_page.dart` 223 | LedgerMark, BrandLoadingPage, WelcomePage | — | Welcome and name input; BrandLoadingPage has no lib call site |
| Home | `lib/app/home_redesign.dart` 252 | Metrics, quick actions, ActivityTile | profitVisibilityProvider; snapshot passed in | Empty activity, hidden profit, responsive metrics |
| History | `lib/app/history_redesign.dart` 256 | Chips, date range, grouped ActivityTile list | redesignQueriesProvider read | Loading, error, empty, filtered empty, pagination; large-text tile |
| Sell / Buy | `lib/app/trade_page.dart` **690** | TradePage/TradeFlow, search, LineItemCard, StickyTotalBar | queries and tradeApplicationProvider read | Load/search empty/error, draft guard, saving, stacked line layout |
| Trade saved / new trade product | `lib/app/trade_page.dart` **690** | TradeSavedPage, NewTradeProductSheet | receiptDataProvider / transactionDetailProvider watched; trade application read | Loading/error, saved, validation and pending |
| Confirm trade | `lib/app/trade_review_sheet.dart` 101 | ConfirmSheet, MoneyRow | callback → trade application | Busy, warning/acknowledge, retry, stacked MoneyRow |
| Transaction detail / cancel | `lib/app/transaction_detail.dart` 247 | Detail, status, CancelEntrySheet | transactionDetailProvider watched; cancellationApplicationProvider read | Loading/error, posted/cancelled, latest eligibility, busy/reason/error |
| Receipt | `lib/app/customer_receipt.dart` 218 | ReceiptCard, capture boundary and share actions | receiptDataProvider watched, receiptShareProvider read | Loading/error/retry, cancelled, sharing; export layout separate |
| Reports / legacy history | `lib/app/reports_page.dart` **443** | Metrics, dates, EntryCard | direct DB | Async loading/error, range/filter, empty ledger |
| Stock movements/ledger detail | `lib/app/trade_legacy.dart` 54 | LedgerDetailPage, FutureBuilder | supplied query callback | Loading/error/empty |
| Cash entry / stock loss | `lib/app/cash_page.dart` 298 | Inputs, review route | direct DB | Validation, guard, posting result |
| Existing stock | `lib/app/existing_stock_page.dart` 199 | Product/quantity/cost fields, review | direct DB | Validation/preview/posting error |
| Appearance settings | `lib/app/appearance.dart` 154 | SettingsPage, theme mode choice | appearanceProvider | System/light/dark and preference feedback |
| Backup / Restore review | `lib/app/backup_page.dart` **429** | BackupPage, RestoreReviewPage, picker | BackupService, BackupDocuments, DB timestamp | Progress/error, missing backup, preview and confirmation |
| Shared review / saved | `lib/app/design.dart` **1353** | ReviewPage, SavedPage | passed confirm callback | Pending, failure/retry, saved facts |

## 8. State and data flow

- `lib/app/app.dart:29–49`: databaseProvider owns ShopDatabase and closes it; snapshotProvider returns business/open status, products, cash, stock, clock and backup status plus HomeSnapshot. ShopHome listens to ledgerRevision (`lib/app/ledger_events.dart`) and invalidates data. Local state holds tabs and filters.
- `lib/app/redesign_providers.dart:6–39`: redesignQueriesProvider is a DB-keyed query adapter; receiptDataProvider and transactionDetailProvider are auto-disposed futures keyed by DB and ID; cancellationApplicationProvider supplies the command adapter; HomeNavigation sends a Home selection request. `lib/app/trade_page.dart:17` supplies the DB-keyed TradeApplication. Draft controllers and UI saving state live in TradeFlow. AppearanceStore/Controller supply ThemeMode; ProfitVisibilityStore/Controller supply bool with persistence; ReceiptShare is an injectable platform/filesystem adapter.
- Models in `lib/app/redesign_models.dart`: ReceiptLine/Data, ActivityItem, HomeSnapshot, DraftInput/SaleDraftView, TransactionDetail. RedesignQueries wraps raw reads; TradeApplication is the posting adapter; CancellationApplication wraps reversal. BackupService handles backup integrity/maintenance. ShopDatabase and LedgerCommands act as the concrete read/write interface. No separately declared Drift DAO or repository interface found in handwritten lib.

| Table (`lib/data/shop_database.dart:475–486`) | Key columns |
|---|---|
| products | id, name, normalized_name, code, category, default_sale_price_paisa, low_stock_threshold, active, created_at_utc |
| transactions | id, operation_id, sequence, type, posted_at_utc, local_day, total_paisa, note, invoice_reference, reverses_id, reversal_reason, contribution paisa columns for sales/COGS/income/expenses/loss/adjustment/investment/withdrawal |
| transaction_lines | id, transaction_id, product_id, quantity, unit_price_paisa, allocated_freight_paisa, revenue_paisa, cost_paisa |
| stock_movements | id, transaction_id, product_id, source_line_id, quantity_delta, value_delta_paisa |
| cash_movements | id, transaction_id, signed_amount_paisa, category, reason |
| product_balances | product_id, quantity, value_paisa |
| settings | singleton id, business_name, currency, time_zone, opening_completed, opening_capital_paisa, last_backup_at_utc |

- **Home:** snapshot → RedesignQueries.home queries Karachi day transaction headers, current product balance sum, cash and six activity entries → HomeSnapshot maps today sales/profit and activity → HomeRedesign renders metrics and groups activity by day (`app.dart:34–47`, `redesign_models.dart:83–125,278–298,413–499`, `home_redesign.dart:84–204`).
- **Sale:** TradeFlow creates stable operation ID and draft from selected products/quantity/price → mapDraft validates and derives preview → TradeReviewSheet confirm → TradeApplication checks operation ID and remaps → ShopDatabase.postTrade validates current balances and handles low-price acknowledgement, posts header/lines, stock depletion and cash receipt atomically → TradeSavedPage → sale receipt (`trade_page.dart:86–232`, `trade_review_sheet.dart:26–53`, `redesign_models.dart:543–587`, `lib/data/shop_database.dart:130–288`).
- **Purchase:** Same flow with cost/freight/invoice fields, purchase cash guard and freight included in preview. Adapter rechecks cash and DB allocates freight into inventory costs, adds stock, records cash out and retains unit price separately (`trade_page.dart:189–216,450–480`, `redesign_models.dart:143–229,543–587`, `lib/core/finance.dart:56`, `lib/data/shop_database.dart:130–288`).
- **Receipt:** sale ID → receiptDataProvider → query reads settings, header, cancellation marker and quantity × unit price lines → ReceiptCard → re-read cancellation state → image capture/temp PNG or generated text → ReceiptShare MethodChannel → Android ACTION_SEND. Number is a type-prefixed sequence rank (`redesign_models.dart:317–375`, `customer_receipt.dart:18–218`, Android `ReceiptSharing.kt:17–49`). Device chooser, destination apps and PNG appearance **unverified**.
- **History/cancellation:** History reads filtered activity by type/date and sequence cursor; joins original type and cash, checks reversals, groups by posting date. Detail queries receipt-like lines, latest eligible ID and reversal links. CancelEntrySheet calls CancellationApplication → cancelLatest validates operation/reason/latest and writes reversal/offset movements in a transaction → revision/provider refresh (`history_redesign.dart:21–110,179–231`, `redesign_models.dart:378–499,592–605`, `transaction_detail.dart:165–247`, `lib/data/ledger_commands.dart:268–353`).

## 9. Money, dates and strings

- `lib/core/finance.dart:2–80`: parseMoney converts to integer paisa; checked/checkedSigned bound BigInt results; money adds PKR, grouping and optional decimals; stockCost apportions inventory value; allocateFreight apportions freight. `lib/app/redesign_widgets.dart:8,459` adds edit-time formatting and comma removal. `lib/app/redesign_models.dart:17` has wholeRupees, used by Home on cash, sales, profit and stock before passing integer paisa to AmountText (home_redesign.dart:89–173). Home activity retains original paisa.
- `lib/app/design.dart:544–663`: AmountText uses money for digits, then lays out currency and sign separately, including a Unicode minus and optional plus; MoneyRow changes row to stack at width <280 or scale >1.3. Home and activity use AmountText; trade uses it for card totals; receipt/detail mix MoneyRow/MoneyText with plain money for unit prices. Cash, opening, existing stock, legacy details and backup/reports contain plain text or amount summaries; plain money bypasses the rich sign/wrap conventions.
- `lib/app/redesign_models.dart:7–16` uses UTC+05:00 for Karachi day and posting time. `lib/app/ledger_view.dart:89–120` renders Today/Yesterday or short calendar dates and reversal context, used for Home/History/report grouping. Receipt (`customer_receipt.dart:44`) and detail (`transaction_detail.dart:86`) render the stored ISO day verbatim; Reports day() builds ISO query bounds (reports_page.dart:76), HistoryCashSummary uses MaterialLocalizations.formatCompactDate (design.dart:845–851), History filter labels also render ISO (`history_redesign.dart:175`), and Backup uses host-local DateTime strings (`backup_page.dart:218,288`).
- `lib/l10n/app_en.arb` is the English catalog. Runtime `lib/l10n/redesign_strings.dart` supplies static constants and manual count == 1 branches for pieces/items/low stock. `lib/app/glossary.dart` carries older labels. No generated locale delegates wired in MaterialApp. English literals remain in navigation/onboarding/product/opening (`app.dart:335–345,1198,1373`), cash, reports, settings, backup, legacy views and in activity composition (`redesign_models.dart:460–484`). Other locales and RTL are **unverified**.

## 10. Tests and health

- `test/` flat suite: foundation/widget/welcome cover boot, core behavior and onboarding; appearance covers persistence and contrast; phase_a/ui_polish/remaining_visuals/redesign_foundations/redesign_layout cover shared visual behavior. Ledger/trade/existing_stock/product_management cover persistence, rules and catalog changes; ledger_widget/trade_widget cover their UI. backup/backup_widget cover backup validation/restore and UI. receipt/redesign_receipt cover receipt boundaries. redesign_models/home/history/sell/buy cover model and feature behavior; redesign/redesign_integration/remaining_flows cover combined paths.
- `integration_test/` flat device suite: foundation, branding, ledger, trade, backup, redesign and ux_audit. Device integration was not run. `tool/` contains acceptance and redesign-device probes. Existing `docs/redesign/validation/` logs are historical.
- Current checkout, 2026-11-12 (Asia/Karachi). `flutter analyze --no-pub` exited 0 with “No issues found!” (112.2 s). `flutter test --no-pub` exited 0 with **149 passed** (1 min 16 s reported by the test runner). Both used the existing dependencies; no dependency install was needed. Pubspec and lockfile SHA-256 values matched before and after.

## 11. Suspected problems

| Item | Source verdict |
|---|---|
| a. Extras / More details | Both use one ExpansionTile. Buy freight and reference fields are adjacent with no separator, then a 12 px gap before note. Reference always floats. Sell starts with reference and shares the same unpadded expansion container. Source confirms tight adjacency on Buy; actual overlap/clipping for either path is **unverified** (`lib/app/trade_page.dart:450–480`, input theme `lib/app/design.dart:196–222`). |
| b. Last cost | Latest recorded **purchase unit price** per product. Query selects `l.unit_price_paisa` where `t.type='PURCHASE'`, orders by `t.sequence DESC` and keeps the first row per product with `putIfAbsent`. No freight addition or reversal filter in this query. Separate average cost is `stockCost(v,q,1)` on ProductDetailPage (`lib/app/redesign_models.dart:301–315`, `trade_page.dart:400`, `redesign_widgets.dart:239–244`, `app.dart:1015`). |
| c. Investment added · 1 item | `postExistingStock` posts an `INVESTMENT` header with stock line(s), without a cash movement. `recordLabel` maps INVESTMENT to `R.investment`, and activity uses `R.items(ls.length)` for this record with lines. Ordinary cash investment uses the same title but has no item line. Exact screenshot/punctuation and the particular user's stored record are **unverified** (`lib/data/ledger_commands.dart:159–215`, `lib/app/redesign_models.dart:455–506`, `lib/l10n/redesign_strings.dart:102,114`). |
| d. Money and dates | Signed ActivityTile produces “PKR +1,400” for positive 140000 paisa. AmountText allows soft wrap, and compact trade line amounts have 56 px, with stacked layout only below 296 px or above 1.3 text scale. ISO date display confirmed on receipt/detail and date filters. Exact line break on a device is **unverified** (`lib/app/redesign_widgets.dart:184–235,372–414`, `lib/app/design.dart:561–602`, §9). |
| e. Confirm sheets | ConfirmSheet defines start/end/bottom padding only and uses SafeArea(top: false). TradeReviewSheet passes a plain “name x quantity” label to MoneyRow with a 3:2 width split on regular layouts and default wrapping. After total/optional banners, children and actions are adjacent in one Column with no dedicated gap; MoneyRow retains 4 px vertical padding. Source confirms constraints; perceived top spacing, orphaned quantity and actual button proximity on device **unverified** (`lib/app/redesign_widgets.dart:261–295`, `trade_review_sheet.dart:84–98`, `design.dart:607–650`, `lib/l10n/redesign_strings.dart:143`). |
| f. Visibility | Customer receipt card/image and text payload contain shop, number, date/time, items, selling prices, total and payment/cancellation status. No cost, profit, freight, inventory value or cash before/after fields in ReceiptData/payload. Owner UI exposes Home profit/stock at cost/cash; ProductDetail average cost/stock value and movements; Buy last cost, entered cost, freight, cash guard and confirmation; owner purchase detail shows recorded unit purchase cost, extended amount and posted total (transaction_detail.dart:96–113); Sell below-cost warning; opening/existing-stock cost and balance previews; Cash stock-loss cost, explicit cash before/after, profit changes and saved balances; Reports costs, profit and capital; LedgerDetailPage recorded cost/freight for transaction-line mode (production reachability of that mode **unverified**). See `lib/app/redesign_models.dart:27–64`, `customer_receipt.dart:18–75,124–153`, `home_redesign.dart:84–175`, `app.dart:1015–1017,1428,1481–1498`, `trade_page.dart:400–465`, `trade_review_sheet.dart:91–96`, `existing_stock_page.dart:80–119`, `cash_page.dart:121–175`, `reports_page.dart:225–307`, `trade_legacy.dart:44–45`. |

## 12. Redesign risk map

- Highest coupling is `lib/app/app.dart` (1518 lines), which owns shell, onboarding, stock, catalogue CRUD and snapshot refresh. `lib/app/design.dart` (1353) mixes tokens and theme with components, legacy review and saved screens. TradeFlow is shared between Sell/Buy and ties controller state, validation, search, review and navigation together. ReceiptCard doubles as a capture surface. ActivityTile and MoneyRow serve multiple surfaces, so changes affect Home, History, trade and detail at once.
- Compatibility candidates for reachability audit: `lib/app/receipt.dart` re-export, KhataTokens aliases/gradient, legacy EntryCard/EntryTile, transaction-line branch of LedgerDetailPage, and ShopHome's historyChips/filter helpers (app.dart:179,235; no call sites in lib). Reports headerProfit (reports_page.dart:10) also has no lib caller. ReportsPage history mode is reachable from Reports (reports_page.dart:318–321). BrandLoadingPage has no production call site in lib. The only production LedgerDetailPage constructor passes the product movements loader (app.dart:1092–1097). Android module TODOs at lines 21 and 36 cover application ID and production signing.
- **1. Tokens and theme:** start with `lib/app/design.dart` and verify appearance modes in `lib/app/appearance.dart`, plus branding use in `welcome_page.dart`. Keep semantic contrast and amount legibility across modes.
- **2. Components:** `lib/app/design.dart`, `redesign_widgets.dart`, `entry_card.dart`, `trade_review_sheet.dart`, `customer_receipt.dart`. Cover money/sign/wrap, line cards, search and stepper, activity, sticky bars and confirm sheets at compact widths and large text.
- **3. Screens:** `lib/app/home_redesign.dart` and shell integration in `app.dart`, then `trade_page.dart`, `history_redesign.dart`, `transaction_detail.dart`, `customer_receipt.dart`; finish stock/product/opening in `app.dart`, `cash_page.dart`, `existing_stock_page.dart`, `reports_page.dart`, `backup_page.dart`, `appearance.dart`, and `welcome_page.dart`. Verify before/after posting, below-cost acknowledgement, retry/idempotency, cancellation and the shared receipt payload at each applicable step.
