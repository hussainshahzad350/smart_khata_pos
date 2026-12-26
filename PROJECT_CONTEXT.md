# Smart Khata POS — Project Context

> Persistent onboarding reference for autonomous and scheduled runs.
> Last audited: 2026-12-26 (`main` @ `128f161`).

## 1. Overview & Stack

- **Product:** Offline, single-device Android stock, sales, purchase, and cash ledger app for a computer-accessories shop (`Smart Khata`, package `smart_khata_app`, version `1.1.6+8`, Android ID `com.smartkhata.smart_khata_app`).
- **Business Constraints (Hard Invariants):**
  - Currency: **PKR** stored strictly as **integer paisa** (`int` / `BigInt` intermediates in `lib/core/finance.dart`); never `double`.
  - Quantities: whole pieces only; full immediate cash payment only (no credit, no cloud sync, no ordinary customer returns in v1).
  - Time zone: **Asia/Karachi (UTC+05:00)** for local day bucketing and rollover.
  - Accounting: weighted average inventory cost, proportional purchase freight allocation, immutable append-only ledger, exact-inverse latest-entry-only cancellation, rebuildable `product_balances` projection, and ledger-derived cash balance.
  - Customer receipts (`ReceiptData`) must **never** contain cost, profit, freight, stock, cash balance, internal IDs, or notes.
- **Stack:**
  - **Languages:** Dart (`sdk: ^3.12.2`; repo pinned on Flutter `3.44.4` / Dart `3.12.2`, cloud VM has Flutter `3.50.0` / Dart `3.14.0`), Kotlin (Android platform channels, JVM 17), Python 3 (string/audit scripts), Node.js (branding asset generator), PowerShell (Windows device test scripts).
  - **Framework & Libraries:** Flutter (Material 3), `flutter_riverpod ^3.4.3`, `drift ^2.35.2` + `drift_flutter ^0.3.1` + `sqlite3 ^3.5.2`, `path_provider`, `uuid`, `archive`, `crypto`, `path`. Dev: `flutter_lints ^6.0.0`, `drift_dev`, `build_runner`, `flutter_test`, `integration_test`.
  - **Database:** Local SQLite via Drift (`ShopDatabase`, `schemaVersion = 1`) with 7 raw-SQL tables (`products`, `transactions`, `transaction_lines`, `stock_movements`, `cash_movements`, `product_balances`, `settings`).
  - **External APIs / Cloud:** None (100% offline). Native Android bridges via `MethodChannel`:
    - `smart_khata/backup_documents` (`MainActivity.kt` — SAF export/import, FileProvider share)
    - `smart_khata/receipt_share` (`ReceiptSharing.kt` — PNG/text `ACTION_SEND` share)
  - **Environment / Build Variables:** None required at runtime (`dotenv` not used). Build-time Gradle property: `-PverificationBuild=true` (switches Android application ID to `.verification`). Standard SDK env vars: `ANDROID_HOME`, `JAVA_HOME`.

## 2. Architecture & Key Paths

```text
lib/
  main.dart                       Entry point (ProviderScope -> SmartKhataApp)
  core/
    finance.dart                  Integer paisa parsing/formatting, weighted cost, freight allocation
    display_dates.dart            Consistent readable date formatting
    app_info.dart                 Hardcoded version/build metadata (1.1.6+8)
  data/
    shop_database.dart            Drift DB, schema v1 SQL, product CRUD, opening, atomic postTrade
    ledger_commands.dart          part file: cash ops, existing stock, cancellation, reports, reconciliation
    backup_service.dart           VACUUM INTO ZIP backup, SHA-256 manifest, journalled restore
    trade.dart                    TradeLine DTO & below-cost exception
  l10n/
    app_en.arb                    English catalog (source of truth for redesigned strings)
    redesign_strings.dart         Generated static `R` constants (via tool/generate_redesign_strings.py)
  app/
    app.dart                      Monolithic shell (1,523 LOC): tabs, Stock, Product CRUD, Opening, Info
    design.dart + design/         Tokens (`VisualTokens`, `AppTokens`, `KhataPalette`), theme, shared components
    home_redesign.dart            Redesigned v1 Home (hero card, profit eye toggle, dated activity)
    history_redesign.dart         Redesigned History (filters, date range, 50-row keyset pagination)
    trade_page.dart               Redesigned Sell/Buy flows, inline search, saved screen, new product sheet
    trade_review_sheet.dart       Guarded confirmation bottom sheet
    customer_receipt.dart         Light-only ReceiptCard, 3x PNG RepaintBoundary export, native share
    transaction_detail.dart       Owner transaction detail & reason-required latest cancellation
    redesign_models.dart          Immutable view models + RedesignQueries/TradeApplication/CancellationApplication
    redesign_providers.dart       Riverpod providers for redesigned flows
    redesign_widgets.dart         Trade/activity UI widgets
    cash_page.dart                Legacy-styled cash ops & stock loss (direct DB access)
    existing_stock_page.dart      Legacy-styled owner-supplied existing stock (direct DB access)
    reports_page.dart             Legacy-styled financial reports (direct DB access)
    backup_page.dart              Backup/restore UI & native document channel
    appearance.dart               Light/Dark/System device preference & Settings
    welcome_page.dart             Unopened-shop onboarding & LedgerMark
android/app/
  build.gradle.kts                Android config (NOTE: still uses debug signingConfig for release)
  src/main/kotlin/.../            MainActivity.kt, ReceiptSharing.kt
docs/
  PLAN.md                         Original Phases 0-5 ledger & delivery plan
  PILOT_CHECKLIST.md              Remaining manual 7-trading-day shop pilot checklist
  redesign/BUILD_SPEC_V1.md       Latest visual spec (v1.1: Splash, Home, Sell/Buy, Receipt)
  redesign/SMART_KHATA_REDESIGN_SPEC.md  Redesign spec v1.2 (Home, Sell, Buy, Receipt, History, Detail)
  redesign/PROJECT_MAP.md         Detailed static codebase inventory
```

## 3. Coding Conventions & Guardrails

- **Commit Style:** Conventional Commits (`feat(scope): ...`, `fix(scope): ...`, `refactor(design): ...`, `style(ui): ...`, `chore: ...`). Recent commits are small, focused, one concern per commit.
- **Design Tokens & Typography:**
  - Never hardcode colors, raw font sizes, or `FontWeight.w600` in `lib/`. `test/font_weight_test.dart` explicitly fails if any file in `lib/` contains `FontWeight.w600` (use `AppTokens.weightRegular`, `AppTokens.weightMedium`, `AppTokens.weightBold`).
  - Use directional layout APIs (`EdgeInsetsDirectional`, `PositionedDirectional`) for future RTL readiness.
  - All monetary amounts must use integer paisa, `AmountText` / `MoneyRow` / `finance.dart`, never wrap (`softWrap: false`), and never display `.00`.
  - Contrast >= 4.5:1 in both Light and Dark themes; tap targets >= 48x48 dp; verify 320–360 dp widths at 100% and 200% text scale.
- **Strings:** Regenerate `lib/l10n/redesign_strings.dart` via `python3 tool/generate_redesign_strings.py` after editing `lib/l10n/app_en.arb`.
- **Ledger Safety:** Never alter `schemaVersion = 1` SQL, accounting formulas, weighted average costing, freight allocation, or backup manifest format without explicit owner approval. Never leak cost/profit/stock/cash into `ReceiptData`.

## 4. Current Status Summary

- **Complete:** Core offline ledger (Phases 1–4: opening, catalog CRUD/archive, multi-line Buy/Sell with freight & COGS, cash ops, stock loss, latest-entry reversal, reports, ZIP backup/restore); Redesign v1.2 + Build Spec v1.1 for Splash, Home, Sell, Buy, Receipt (PNG/text share), History, and Transaction Detail; `design/` modular extraction; standardized font weight tokens.
- **Half-Built / Split Architecture:**
  - **UI Split:** Home, Sell/Buy, Receipt, History, Detail use the new v1 visual system + Riverpod query/command adapters; Stock, Product CRUD, Opening, Cash, Existing Stock, Reports, Backup, and Settings still use legacy styling (`SurfaceCard`, `ReviewPage`, `SavedPage`, `EntryCard`) and call `ShopDatabase` directly.
  - **Monolithic Files:** `lib/app/app.dart` (1,523 LOC) bundles shell, Stock, Product detail/CRUD, Opening, and Info; unused/legacy code remains (`BrandLoadingPage`, `headerProfit`, `historyChips`, `KhataTokens.gradient`, `lib/app/receipt.dart` shim).
  - **Repo Hygiene & CI:** No `.github/workflows/` CI exists yet; all device test scripts under `scripts/` are Windows PowerShell (`.ps1`). (`test/failures/` stale diffs removed and gitignored in `chore/cloud-ci-fixes`.)
- **Missing / Release Blockers:**
  - Production Android release signing keystore (`android/app/build.gradle.kts` currently signs `release` with `debug` keys, lines 21 & 36 TODOs).
  - Manual TalkBack accessibility check, 20-second timed sale check, and 7-trading-day shop pilot (`docs/PILOT_CHECKLIST.md`).
  - Optional Settings fields from spec (`Shop phone`, `Receipt footer text`) not yet added.
- **Known Environment / Verification Notes (on Linux / Flutter 3.50.0 / Dart 3.14.0):**
  1. `flutter pub get --enforce-lockfile` exits 65 because 6 SDK-pinned packages differ from the Flutter 3.44.4 lockfile (`clock`, `matcher`, `meta`, `stack_trace`, `test_api`, `vector_math`). On fresh Linux VMs, run `flutter pub get` to populate `.dart_tool/package_config.json`, then restore `pubspec.lock` and `analysis_options.yaml` (`git checkout -- pubspec.lock analysis_options.yaml`) before running `--no-pub` checks.
  2. `flutter analyze --no-pub`: **0 errors, 0 warnings**, 73 `info` (`deprecated_member_use` on `package:flutter/material.dart` from Flutter 3.47+; intentional — do not migrate yet).
  3. `flutter test --no-pub`: **185 passed, 92 failed** — all 92 failures are Windows-vs-Linux FreeType pixel diffs in `matchesGoldenFile` across the 5 golden test files (`design_split_golden_test.dart`, `phase_a_test.dart`, `redesign_receipt_test.dart`, `remaining_visuals_test.dart`, `visual_v1_golden_test.dart`). Do NOT overwrite golden PNGs on Linux.

## 5. Setup & Verification Commands

```bash
# 1. Populate .dart_tool/ without modifying committed lockfile/config on Flutter 3.50.0
flutter pub get && git checkout -- pubspec.lock analysis_options.yaml

# 2. Code generation (Drift DB & English redesign strings)
dart run build_runner build --delete-conflicting-outputs
python3 tool/generate_redesign_strings.py

# 3. Static analysis & formatting check
flutter analyze --no-pub
dart format --output=none --set-exit-if-changed lib test integration_test tool

# 4. Run tests (unit + widget + golden)
flutter test --no-pub
# Update goldens ONLY on Windows after explicit owner approval:
# flutter test --update-goldens

# 5. Build Android APK
flutter build apk --release --target-platform android-arm64
# Isolated verification build (.verification package ID):
flutter build apk --release --target-platform android-arm64 -PverificationBuild=true

# 6. Run device integration tests (requires connected Android device/emulator)
flutter test integration_test/foundation_test.dart -d <device-id>
```

## 6. PROTECTED_PATHS & Multi-Agent Team

See `.agents/PROJECT_GUARDRAILS.md` for full repo-specific rules and `.agents/README.md` for mobile usage instructions.

- **Protected Paths (require explicit user approval before any edit):**
  - `lib/core/finance.dart`
  - `lib/data/`
  - `android/app/build.gradle.kts`
  - `pubspec.lock`
  - `test/goldens/**`
- **Reusable Agent Definitions:** `.agents/agents/{project-manager,ui-ux-worker,developer-worker,tooling-ci-worker,independent-verifier}.md`

