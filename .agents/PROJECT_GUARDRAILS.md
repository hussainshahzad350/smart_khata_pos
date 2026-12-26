# Project Guardrails — `smart_khata_pos`

> Project-specific safety rules read at startup by all reusable agents in `.agents/agents/`.
> Agents MUST treat every path below as read-only unless the user explicitly waives a specific path in the current prompt.

## PROTECTED_PATHS

Do NOT edit, delete, or overwrite any of the following without explicit user approval:

- `lib/core/finance.dart` — Integer-paisa parsing/formatting, `BigInt` checked arithmetic, weighted average cost, and proportional freight allocation.
- `lib/data/` — Drift/SQLite `ShopDatabase` (`schemaVersion = 1`), `ledger_commands.dart`, `backup_service.dart`, `trade.dart`, and generated `shop_database.g.dart` (all accounting, posting, reversal, and backup manifest invariants).
- `android/app/build.gradle.kts` — Android `applicationId` (`com.smartkhata.smart_khata_app`) and release signing config (changing either breaks in-place upgrades on the shop phone).
- `pubspec.lock` — Dependency lockfile pinned to Flutter `3.44.4` / Dart `3.12.2`. Do not commit lockfile bumps unless explicitly approved.
- `test/goldens/**` — Approved Windows-rendered golden master PNGs. Never run `--update-goldens` or overwrite golden PNGs on Linux.

## Hard Rules (This Repository)

1. **Keep `package:flutter/material.dart`:** Do NOT migrate imports to `package:material_ui/material_ui.dart` yet. Flutter 3.47+ `deprecated_member_use` infos are expected and acceptable.
2. **Design System & Typography:**
   - Zero hardcoded colors, raw font sizes, or `FontWeight.w600` anywhere in `lib/` (`test/font_weight_test.dart` enforces no `FontWeight.w600`; use `AppTokens.weightRegular`, `AppTokens.weightMedium`, `AppTokens.weightBold`).
   - Use directional layout APIs (`EdgeInsetsDirectional`, `PositionedDirectional`) for future RTL readiness.
   - Maintain >= 4.5:1 contrast in Light and Dark themes, >= 48x48 dp tap targets, non-wrapping `AmountText` without `.00`, and zero overflow at 320–360 dp and 200% text scale.
3. **Customer Receipt Privacy:** `ReceiptData` and receipt exports must NEVER expose cost, profit, freight, stock availability, cash balances, internal IDs, or private notes.
4. **Accounting Invariants:** Preserve PKR integer-paisa math (never `double`), Asia/Karachi (`UTC+05:00`) local day bucketing, whole-piece quantities, cash-only trades, and latest-entry-only exact-inverse cancellation.
5. **Strings & Codegen:** When adding or changing redesigned strings in `lib/l10n/app_en.arb`, regenerate `lib/l10n/redesign_strings.dart` via `python3 tool/generate_redesign_strings.py`.
6. **Git Hygiene & Branching:**
   - Always work on a dedicated feature/chore branch. NEVER commit to or push to `main`.
   - Never force-push or delete files outside your assigned scope.
   - Keep `test/failures/` gitignored; never commit generated golden diff images.
   - On Linux/Flutter 3.50.0 VMs, if `flutter pub get` is run to populate `.dart_tool/package_config.json`, immediately restore `pubspec.lock` and `analysis_options.yaml` (`git checkout -- pubspec.lock analysis_options.yaml`) so they stay clean.

## Approval Gates (Stop & Ask Owner First)

- Database schema changes (`schemaVersion` bump) or backup manifest format changes
- Production Android keystore / signing config or `applicationId` updates
- Upgrading Flutter SDK constraints, `pubspec.lock`, or migrating `package:flutter/material.dart`
- Overwriting or re-baselining `test/goldens/**`
- Pushing to `main`, merging PRs, or building/installing release APKs for the shop phone

---

## Reusing This File in Another Repository

When copying `.agents/` into another Git project:
1. Keep `.agents/agents/*.md` **unchanged** — they are 100% project-agnostic.
2. Replace **only** this file (`.agents/PROJECT_GUARDRAILS.md`) with that repository's protected paths and hard rules:
   - **Protected Paths examples:** auth/RBAC middleware (`src/auth/`), billing/payments (`src/billing/`), DB migrations (`prisma/migrations/`, `sql/migrations/`), lockfiles (`package-lock.json`, `pnpm-lock.yaml`, `poetry.lock`), infra/deploy configs (`terraform/`, `.github/workflows/deploy*.yml`), and visual snapshot masters.
   - **Hard Rules examples:** style/lint invariants, framework version pins, API backwards-compatibility rules, and secret/env-var handling rules.
3. Ensure the target repo has a `PROJECT_CONTEXT.md` at the repo root with its exact setup, lint, type-check, and test commands.
