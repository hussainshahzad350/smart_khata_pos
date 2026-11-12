# Dark mode, shared banners and Reports

Requested follow-up, 16 October 2026.

## Changes

More → Settings → Appearance offers Light, Dark and System. Light remains the initial default. The choice is saved on this device in application support storage, separately from the shop database and ledger backups. System tracks Android's appearance. A failed preference save leaves the current choice intact and shows a retry message.

Both themes share semantic colors across cards, fields, dialogs, menus, sheets, navigation, transaction forms, Review, Saved, backup/restore and errors. Dark mode uses a dark neutral canvas, raised surfaces, readable secondary text, brighter semantic money/status colors and a deeper violet gradient. Primary button labels remain white; cash out remains neutral and cash in green with explicit signs/labels.

All screens use the same reduced banner geometry: 160 dp plus the top safe inset, growing consistently to 256 dp plus the inset at enlarged text. The body starts 48 dp before the band ends on every page. The gradient stays behind the cards and controls; there is no opaque page sheet covering it. Optional subtitles, back buttons and tabs no longer change banner height. Saved uses this same shared scaffold. Header tabs retain their original fixed foreground selection and wrapping behavior. History's date and movement summary has its own bordered foreground card so text stays readable over the background band.

Reports uses the same header tabs, left-aligned summary, card spacing, colors and navigation rows as the main tabs. Its figures are grouped into Sales and profit, Income and costs, and Owner money. Existing date filtering and calculations are retained.

## Verification

Static analysis is clean. All 45 tests pass, including existing financial, reversal, backup and recovery tests. New checks cover saved appearance, invalid preference fallback, System changes, save failure, equal banner heights, dark Reports scrolling at 360 dp / 200% text, Saved system Back, and normal-text contrast for dark semantic colors and primary labels.

The isolated Vivo V20 / Android 13 integration run passed with no recorded Flutter rendering exceptions. It exercised the Settings theme switch, all main tabs, Reports, an invalid expense, purchase Review/Saved and system Back, plus the existing exact-reversal/ledger/backup checks. It exported 29 captures across both themes, including 360 dp / 200% text. [Screenshot gallery](APPEARANCE_SCREENSHOTS.md) · [Device report](verification/appearance-vivo-v20.json).

The normal updated app was restored using install -r, with the owner's database and appearance preference preserved. The phone's original screen-awake setting was restored. The installed APK is output/android/smart-khata-v4-debug.apk (105,159,987 bytes). SHA-256: 12E2F6520216E1E5E50F2F417D118AE3FDEF2D4BCB99DA15B8E045FDBFDE85A5.

## Limits

Android's own document picker follows Android styling. Full TalkBack/manual shop pilot, production signing and long-term release acceptance remain separate work. No ledger schema, posting rules or backup format changed for this follow-up; no sample entries are posted to the owner's ledger.
