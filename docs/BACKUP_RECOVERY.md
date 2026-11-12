# Backup and recovery

Use More → Backup and restore → Create backup. Select a trusted destination in Android's system file picker. A completed write updates the last successful export date. Cancelling the picker leaves that date unchanged. A reminder appears after seven days, or if no export has been completed.

Backup files contain unencrypted business records. Keep a trusted copy away from the phone; an app-private database or a safety copy on the same phone does not protect against losing the device. SHA-256 detects damage, not authenticity.

To restore, choose Restore backup and select an original Smart Khata ZIP file. The app validates it before showing its business name, creation time, entry count, cash and stock. It creates a verified safety copy before asking you to replace current records. Confirming replaces all products, history, settings and balances. Cancelling keeps current records.

Safety backups are retained per ledger in app-private storage. Open Safety backups to export one. Exporting a safety copy does not claim a fresh backup of current records. No backup files are automatically deleted. Keep important exports separately before uninstalling or clearing application data.

## Format version 1

A stored (uncompressed) ZIP contains exactly manifest.json and database.sqlite. The manifest records format version, app version, schema version, creation time in UTC, PKR, Asia/Karachi, database byte length and SHA-256. The archive is limited to 100 MB. Compressed, encrypted, path-bearing, duplicate, additional, corrupt and unsupported-schema entries are rejected. Schema 1 is the only released database format; there is no older released schema to migrate yet.

SQLite VACUUM INTO produces a consistent snapshot including committed WAL-backed writes. Validation checks the SQLite schema fingerprint, integrity, foreign keys, opening records, source-line links, reversal contributions/effects, stock projections, cash and the business reconciliation equation. Posting is blocked during maintenance. The staged incoming database is never used as the live ledger until checks pass.

## Interrupted replacement

Restore retains the current database as a previous file and writes a restore journal before renaming. The incoming database is opened and validated before the journal is removed. On startup, a remaining journal triggers rollback to the previous database before a normal connection opens. A failed validation or safety backup stops replacement. The verified pre-restore ZIP remains available afterward.

If records cannot be opened, the app shows an error and does not silently reset the database. Restart once to retry recovery. Keep existing files and exported backups; do not clear data or reinstall by uninstalling. Escalate for recovery if the error persists. Phase 5 still covers full release acceptance, physical usability/accessibility and the shop pilot.
