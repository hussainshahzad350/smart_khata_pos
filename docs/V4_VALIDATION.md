# Smart Khata v4 redesign validation

This records the initial v4 delivery. The subsequent dark-mode, banner consistency and Reports update is covered by [appearance validation](APPEARANCE_VALIDATION.md).

Reference: Smart_Khata_App_Flow_v4.pdf (16 October 2026), overridden by the owner's pasted redesign brief. This is a presentation change on the existing Riverpod/Drift app. No database reset, live sample posting, schema migration, ledger calculation change, operation-ID change or backup-format change was introduced for the redesign.

## Implemented

Shared light-theme tokens and components: violet gradient bands, neutral canvas, white surfaces, 20 dp cards, 14 dp fields, tabular money with a smaller currency label, neutral icon holders, consistent forms, menus, sheets, banners, receipt review and Saved routes. Light card shadow is #18253F at 4%, blur 10, offset (0,2), spread 0. History has no shadow and uses a #D5DDEB 1 dp border and 12 dp gaps. Primary actions use a subtle shadow-free gradient.

Home combines cash, stock at cost and Shop value, with separate today's sales/all-time profit, primary New sale, secondary New purchase and recent activity. Stock has all/low-stock tabs, search, status and product detail. Cash groups owner money, expenses, other income and cash tools. History groups by posting day and displays signed actual cash movements, distinct icons, cancellations and filtered Net cash movement. More groups backup status, reports, read-only settings and About.

Purchase, sale, opening, cash and cancellation use a receipt Review followed by Saved only after the original atomic command succeeds. System Back from Saved returns Home. Errors keep drafts and appear beside confirmation. Purchase/sale availability is displayed before Review and still rechecked inside the atomic ledger command. Below-cost/zero sales retain explicit confirmation. Cash-count calculations already matched the brief; shortages reduce profit, surpluses increase profit and zero difference posts nothing. Reports call this Cash differences.

Backup/restore keeps validation, verified safety copy, failure-stop and recoverable swap behavior. The replacement warning is now a separate themed page reached only after validation and safety copy.

## Verification status

Static analysis is clean and all 40 regression tests pass. Coverage includes atomic stock/cash checks, duplicate-operation protection, historical cost, cancellation, backup validation/recovery, draft retention after a failed confirmation, and populated tabs at 360 dp with 200% text and scrolling.

The standalone integration test passed on the connected Vivo V20 (V2025, Android 13), with no recorded Flutter rendering exceptions. It exercised purchase Review and Saved, system Back returning Home, exact reversal balances, ledger reconciliation and backup inspection. Evidence: [device report](verification/v4-vivo-v20.json). The [screenshot gallery](V4_SCREENSHOTS.md) contains Home, Stock, Cash, History, More, Review and Saved, plus four 360 dp / 200% text captures.

Screenshots use a uniquely named isolated test database; illustrative records are never inserted into the owner's ledger. The runner restores the normal app using install -r, preserving application data, and restores the phone's original screen-awake setting. The installed preview is output/android/smart-khata-v4-debug.apk; its checksum is recorded in output/android/SHA256SUMS.

## Deliberate differences and release limits

Light theme only; optional dark mode was not added. Bundled Material outlined icons are used rather than downloading a new Material Symbols font. The saved check is static, with no mandatory animation. Action labels use sentence case. Existing mandatory category/reason inputs are retained where the backend requires them; no financial rules were relaxed to reproduce optional wording in a drawing. Settings exposes the existing configuration read-only; catalogue editing and future credit/cloud features were not added. Accessible reflow and scrolling take priority over fixed drawing heights, especially at 200% text.

Full TalkBack/manual pilot, production signing and long-term performance/recovery acceptance remain separate release work. Android system-picker styling belongs to Android; the surrounding app screens use the new theme.
