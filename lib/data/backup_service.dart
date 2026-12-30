import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sql;
import 'package:uuid/uuid.dart';

import '../core/app_info.dart';
import 'shop_database.dart';

// Each validation/upgrade connection owns its distinct staging file and executor.
class _SnapshotDatabase extends ShopDatabase {
  _SnapshotDatabase(File file) : super.testing(NativeDatabase(file));
}

/// A validated, private backup ready for Android's document export.
class BackupArtifact {
  const BackupArtifact(this.file, this.createdAt);
  final File file;
  final DateTime createdAt;
}

/// A validated staged database, held apart from current shop records.
class RestorePreview {
  const RestorePreview(
    this.file,
    this.createdAt,
    this.business,
    this.cash,
    this.stock,
    this.entries,
  );
  final File file;
  final String createdAt;
  final String business;
  final int cash;
  final int stock;
  final int entries;
}

class _ParsedArchive {
  const _ParsedArchive({
    required this.schemaVersion,
    required this.createdAtUtc,
    required this.databaseBytes,
  });
  final int schemaVersion;
  final String createdAtUtc;
  final List<int> databaseBytes;
}

/// Stored ZIP backups (v3 export, v1+v2+v3 restore) and a journalled, recoverable file replacement.
class BackupService {
  BackupService(this.db, this.target, {this.onRestoreCheckpoint});
  final ShopDatabase db;
  final File target;

  /// Test fault injection; production leaves this unset.
  final Future<void> Function(String stage)? onRestoreCheckpoint;

  /// The UI must create a new connection after any attempted file swap.
  bool connectionClosed = false;
  static const maxArchiveBytes = 100 * 1024 * 1024;
  static const _format = 1;
  static const _currentSchemaVersion = 3;
  static const _contributionFields = [
    'sales_paisa',
    'cogs_paisa',
    'other_income_paisa',
    'expense_paisa',
    'stock_loss_paisa',
    'cash_adjustment_paisa',
    'investment_paisa',
    'withdrawal_paisa',
  ];

  File get _journal => File('${target.path}.restore.json');
  File get _previous => File('${target.path}.previous');
  File get _incoming => File('${target.path}.incoming');

  /// Each ledger keeps its safety copies apart from test or other databases.
  Directory get backupDirectory => _backupDirectoryFor(target);

  static Directory _backupDirectoryFor(File target) => Directory(
    p.join(target.parent.path, '${p.basename(target.path)}.backups'),
  );

  File _work(String suffix) {
    backupDirectory.createSync(recursive: true);
    return File(
      p.join(backupDirectory.path, 'backup-${const Uuid().v4()}.$suffix'),
    );
  }

  /// Creates and verifies a safety ZIP snapshot before any schema upgrade to v3.
  ///
  /// Returns the verified archive file if [target] has `user_version` in `1..2`,
  /// or null if [target] does not exist or is already at schema v3. On any backup
  /// or verification error, throws [StateError] without altering a single byte
  /// of [target].
  static Future<File?> ensurePreMigrationBackup(
    File target, {
    Future<void> Function()? onBeforeWrite,
  }) async {
    if (!await target.exists()) return null;
    final int userVersion;
    try {
      final probe = sql.sqlite3.open(target.path, mode: sql.OpenMode.readOnly);
      try {
        userVersion =
            probe.select('PRAGMA user_version').single.values.single as int;
      } finally {
        probe.close();
      }
    } catch (error) {
      throw StateError(
        'Could not inspect database before migration; live file was not modified. ($error)',
      );
    }
    if (userVersion < 1 || userVersion >= _currentSchemaVersion) return null;

    final backupDir = _backupDirectoryFor(target);
    File? snapshot;
    File? archiveFile;
    File? verifyStaged;
    try {
      await onBeforeWrite?.call();
      await backupDir.create(recursive: true);
      final created = DateTime.now().toUtc();
      final stamp = created
          .toIso8601String()
          .replaceAll(':', '-')
          .replaceAll('.', '-');
      snapshot = File(
        p.join(
          backupDir.path,
          'pre-v$_currentSchemaVersion-migration-$stamp-${const Uuid().v4()}.sqlite',
        ),
      );
      archiveFile = File(
        p.join(
          backupDir.path,
          'pre-v$_currentSchemaVersion-migration-$stamp.zip',
        ),
      );
      final source = sql.sqlite3.open(target.path, mode: sql.OpenMode.readOnly);
      try {
        source.execute('VACUUM INTO ?', [snapshot.path]);
      } finally {
        source.close();
      }
      await validateDatabase(snapshot, expectedSchemaVersion: userVersion);
      final bytes = await snapshot.readAsBytes();
      if (bytes.length > maxArchiveBytes - 65536) {
        throw const FormatException(
          'Database exceeds the 100 MB backup limit.',
        );
      }
      final encoded = _encodeArchive(
        bytes: bytes,
        created: created,
        schemaVersion: userVersion,
      );
      await archiveFile.writeAsBytes(encoded, flush: true);

      // Re-verify the written ZIP archive end-to-end before allowing migration.
      final parsed = await _parseArchive(archiveFile);
      if (parsed.schemaVersion != userVersion) {
        throw const FormatException('Pre-migration backup manifest mismatch.');
      }
      verifyStaged = File(
        p.join(backupDir.path, 'verify-${const Uuid().v4()}.sqlite'),
      );
      await verifyStaged.writeAsBytes(parsed.databaseBytes, flush: true);
      await validateDatabase(verifyStaged, expectedSchemaVersion: userVersion);
      return archiveFile;
    } catch (error) {
      if (archiveFile != null && await archiveFile.exists()) {
        try {
          await archiveFile.delete();
        } on FileSystemException {
          // Best-effort cleanup of failed snapshot.
        }
      }
      throw StateError(
        'Pre-migration safety backup failed; database was not modified. ($error)',
      );
    } finally {
      for (final temp in [snapshot, verifyStaged]) {
        if (temp != null && await temp.exists()) {
          try {
            await temp.delete();
          } on FileSystemException {
            // Best-effort cleanup.
          }
        }
      }
    }
  }

  static List<int> _encodeArchive({
    required List<int> bytes,
    required DateTime created,
    required int schemaVersion,
  }) {
    final manifest = utf8.encode(
      jsonEncode({
        'formatVersion': _format,
        'appVersion': AppInfo.fullVersion,
        'schemaVersion': schemaVersion,
        'createdAtUtc': created.toIso8601String(),
        'currency': 'PKR',
        'timeZone': 'Asia/Karachi',
        'databaseBytes': bytes.length,
        'sha256': sha256.convert(bytes).toString(),
      }),
    );
    final archive = Archive()
      ..add(
        ArchiveFile.bytes('manifest.json', manifest)
          ..compression = CompressionType.none,
      )
      ..add(
        ArchiveFile.bytes('database.sqlite', bytes)
          ..compression = CompressionType.none,
      );
    return ZipEncoder().encodeBytes(archive);
  }

  static Future<_ParsedArchive> _parseArchive(File archiveFile) async {
    final size = await archiveFile.length();
    if (size <= 0 || size > maxArchiveBytes) {
      throw const FormatException('Backup must be no larger than 100 MB.');
    }
    final bytes = await archiveFile.readAsBytes();
    final directory = ZipDirectory()..read(InputMemoryStream(bytes));
    final headers = directory.fileHeaders;
    if (headers.length != 2 ||
        headers.map((h) => h.filename).toSet().length != 2 ||
        headers.any(
          (h) =>
              !{'manifest.json', 'database.sqlite'}.contains(h.filename) ||
              h.compressionMethod != 0 ||
              h.compressedSize != h.uncompressedSize ||
              h.uncompressedSize < 0 ||
              h.uncompressedSize > maxArchiveBytes ||
              h.generalPurposeBitFlag & 1 != 0 ||
              (h.externalFileAttributes >> 16) & 0xf000 == 0xa000,
        )) {
      throw const FormatException(
        'Unsupported backup structure. Choose an original Smart Khata backup.',
      );
    }
    // Inspect local headers as well as the central directory before reading content.
    for (final header in headers) {
      final local = header.file!;
      if (local.filename != header.filename ||
          local.compressionMethod != CompressionType.none ||
          local.uncompressedSize != header.uncompressedSize) {
        throw const FormatException('Backup headers do not match.');
      }
    }
    if (headers
            .firstWhere((h) => h.filename == 'manifest.json')
            .uncompressedSize >
        16384) {
      throw const FormatException('Invalid manifest size.');
    }
    final archive = ZipDecoder().decodeBytes(bytes);
    for (final header in headers) {
      final content = archive.find(header.filename)!.content;
      if (content.length != header.uncompressedSize ||
          getCrc32(content) != header.crc32) {
        throw const FormatException('Backup entry is corrupt.');
      }
    }
    final manifestBytes = archive.find('manifest.json')!.content;
    final raw = jsonDecode(utf8.decode(manifestBytes));
    final schemaVersion = raw is Map<String, dynamic>
        ? raw['schemaVersion']
        : null;
    if (raw is! Map<String, dynamic> ||
        raw['formatVersion'] != _format ||
        (schemaVersion != 1 &&
            schemaVersion != 2 &&
            schemaVersion != _currentSchemaVersion) ||
        raw['currency'] != 'PKR' ||
        raw['timeZone'] != 'Asia/Karachi' ||
        raw['appVersion'] is! String ||
        raw['createdAtUtc'] is! String ||
        DateTime.tryParse(raw['createdAtUtc'] as String) == null) {
      throw const FormatException(
        'Unsupported backup version, currency, time zone or manifest.',
      );
    }
    final databaseBytes = archive.find('database.sqlite')!.content;
    if (databaseBytes.length != raw['databaseBytes'] ||
        sha256.convert(databaseBytes).toString() != raw['sha256']) {
      throw const FormatException('Backup checksum or size does not match.');
    }
    return _ParsedArchive(
      schemaVersion: schemaVersion as int,
      createdAtUtc: raw['createdAtUtc'] as String,
      databaseBytes: databaseBytes,
    );
  }

  /// Uses VACUUM INTO for a consistent snapshot, including WAL-backed writes.
  Future<BackupArtifact> createBackup() async {
    db.enterMaintenance();
    try {
      return await _createBackup();
    } finally {
      db.exitMaintenance();
    }
  }

  Future<BackupArtifact> _createBackup() async {
    final snapshot = _work('sqlite');
    final archiveFile = _work('zip');
    try {
      await db.customStatement('VACUUM INTO ?', [snapshot.path]);
      await validateDatabase(
        snapshot,
        expectedSchemaVersion: _currentSchemaVersion,
      );
      final bytes = await snapshot.readAsBytes();
      if (bytes.length > maxArchiveBytes - 65536) {
        throw const FormatException(
          'Database exceeds the 100 MB backup limit.',
        );
      }
      final created = DateTime.now().toUtc();
      await archiveFile.writeAsBytes(
        _encodeArchive(
          bytes: bytes,
          created: created,
          schemaVersion: _currentSchemaVersion,
        ),
        flush: true,
      );
      final checked = await inspect(archiveFile);
      await checked.file.delete();
      return BackupArtifact(archiveFile, created);
    } catch (_) {
      if (await archiveFile.exists()) await archiveFile.delete();
      rethrow;
    } finally {
      if (await snapshot.exists()) await snapshot.delete();
    }
  }

  /// Only call after a completed document write, never after a cancelled picker.
  Future<void> recordSuccessfulExport(DateTime createdAt) => db.customStatement(
    'UPDATE settings SET last_backup_at_utc=? WHERE id=1',
    [createdAt.toIso8601String()],
  );

  /// Validates bounds, exact archive entries, checksum, schema and ledger in staging.
  ///
  /// Accepts schemaVersion 1 (validated as v1, upgraded 1 -> 2 -> 3 in staging),
  /// schemaVersion 2 (validated as v2, upgraded 2 -> 3 in staging), and
  /// schemaVersion 3 backups.
  Future<RestorePreview> inspect(File archiveFile) async {
    final staged = _work('staged.sqlite');
    try {
      final parsed = await _parseArchive(archiveFile);
      await staged.writeAsBytes(parsed.databaseBytes, flush: true);
      await validateDatabase(
        staged,
        expectedSchemaVersion: parsed.schemaVersion,
      );
      if (parsed.schemaVersion < _currentSchemaVersion) {
        final upgrader = _SnapshotDatabase(staged);
        try {
          await upgrader.isOpen();
        } finally {
          await upgrader.close();
        }
        await validateDatabase(
          staged,
          expectedSchemaVersion: _currentSchemaVersion,
        );
      }
      final candidate = _SnapshotDatabase(staged);
      try {
        final settings = await candidate
            .customSelect('SELECT business_name FROM settings')
            .getSingleOrNull();
        return RestorePreview(
          staged,
          parsed.createdAtUtc,
          settings?.read<String>('business_name') ?? 'Setup not completed',
          await candidate.cash(),
          await candidate.stock(),
          (await candidate.history()).length,
        );
      } finally {
        await candidate.close();
      }
    } catch (_) {
      if (await staged.exists()) await staged.delete();
      rethrow;
    }
  }

  /// Refuses altered schemas, broken relationships and inconsistent ledger balances.
  ///
  /// Opens [file] strictly read-only so validating a v1 file never triggers a migration.
  static Future<void> validateDatabase(
    File file, {
    int? expectedSchemaVersion,
  }) async {
    final raw = sql.sqlite3.open(file.path, mode: sql.OpenMode.readOnly);
    final expected = sql.sqlite3.openInMemory();
    try {
      final userVersion =
          raw.select('PRAGMA user_version').single.values.single as int;
      final validVersion =
          userVersion == 1 ||
          userVersion == 2 ||
          userVersion == _currentSchemaVersion;
      if (!validVersion ||
          (expectedSchemaVersion != null &&
              userVersion != expectedSchemaVersion) ||
          raw
              .select('PRAGMA integrity_check')
              .any((r) => r.values.single != 'ok') ||
          raw.select('PRAGMA foreign_key_check').isNotEmpty) {
        throw const FormatException(
          'Database integrity or schema version failed.',
        );
      }
      final expectedStatements = userVersion == 1
          ? ShopDatabase.schemaStatementsV1
          : userVersion == 2
          ? ShopDatabase.schemaStatementsV2
          : ShopDatabase.schemaStatements;
      for (final statement in expectedStatements) {
        expected.execute(statement);
      }
      const masterQuery =
          'SELECT type,name,tbl_name,sql FROM sqlite_master WHERE sql IS NOT NULL ORDER BY type,name';
      if (jsonEncode(
            raw.select(masterQuery).map((r) => r.values.toList()).toList(),
          ) !=
          jsonEncode(
            expected.select(masterQuery).map((r) => r.values.toList()).toList(),
          )) {
        throw const FormatException('Database schema is incompatible.');
      }

      final settingsRows = raw.select(
        'SELECT opening_capital_paisa FROM settings',
      );
      final open = settingsRows.isNotEmpty;
      final history = raw.select(
        'SELECT * FROM transactions ORDER BY sequence DESC',
      );
      final openings = history.where((r) => r['type'] == 'OPENING').toList();
      if (open
          ? openings.length != 1 || openings.single['sequence'] != 1
          : history.isNotEmpty) {
        throw const FormatException('Opening records are inconsistent.');
      }
      final cashBalance =
          raw
                  .select(
                    'SELECT COALESCE(SUM(signed_amount_paisa),0) AS total FROM cash_movements',
                  )
                  .single['total']
              as int;
      final stockBalance =
          raw
                  .select(
                    'SELECT COALESCE(SUM(value_delta_paisa),0) AS total FROM stock_movements',
                  )
                  .single['total']
              as int;
      final netAccountBalance = userVersion >= 3
          ? raw
                    .select(
                      'SELECT COALESCE(SUM(signed_amount_paisa),0) AS total FROM account_movements',
                    )
                    .single['total']
                as int
          : 0;
      if (open) {
        if (cashBalance < 0 || stockBalance < 0) {
          throw const FormatException('Negative ledger balance.');
        }
        final mismatches = raw.select(
          'SELECT p.id FROM products p '
          'LEFT JOIN product_balances b ON b.product_id=p.id '
          'LEFT JOIN (SELECT product_id,SUM(quantity_delta) q,SUM(value_delta_paisa) v FROM stock_movements GROUP BY product_id) m '
          'ON m.product_id=p.id '
          'WHERE COALESCE(b.quantity,0)!=COALESCE(m.q,0) OR COALESCE(b.value_paisa,0)!=COALESCE(m.v,0)',
        );
        if (mismatches.isNotEmpty) {
          throw const FormatException(
            'Stock ledger does not match saved balances.',
          );
        }
        final openingCapital =
            settingsRows.single['opening_capital_paisa'] as int;
        final sums = {for (final f in _contributionFields) f: BigInt.zero};
        var accountOpeningTotal = BigInt.zero;
        for (final row in history) {
          for (final f in _contributionFields) {
            sums[f] = sums[f]! + BigInt.from(row[f] as int);
          }
          if (userVersion >= 3) {
            accountOpeningTotal += BigInt.from(
              row['account_opening_paisa'] as int,
            );
          }
        }
        final profit =
            sums['sales_paisa']! -
            sums['cogs_paisa']! +
            sums['other_income_paisa']! -
            sums['expense_paisa']! -
            sums['stock_loss_paisa']! +
            sums['cash_adjustment_paisa']!;
        final expectedTotal =
            BigInt.from(openingCapital) +
            accountOpeningTotal +
            sums['investment_paisa']! -
            sums['withdrawal_paisa']! +
            profit;
        if (BigInt.from(cashBalance) +
                BigInt.from(stockBalance) +
                BigInt.from(netAccountBalance) !=
            expectedTotal) {
          throw const FormatException('Ledger reconciliation failed.');
        }
      } else if (cashBalance != 0 ||
          stockBalance != 0 ||
          netAccountBalance != 0) {
        throw const FormatException(
          'Unopened shop contains financial balances.',
        );
      }

      final invalidSources = raw.select(
        "SELECT m.id FROM stock_movements m "
        "JOIN transaction_lines l ON l.id=m.source_line_id "
        "JOIN transactions t ON t.id=m.transaction_id "
        "WHERE m.product_id!=l.product_id "
        "OR (t.type!='REVERSAL' AND l.transaction_id!=t.id) "
        "OR (t.type='REVERSAL' AND l.transaction_id!=t.reverses_id)",
      );
      if (invalidSources.isNotEmpty) {
        throw const FormatException('Stock source relationships are invalid.');
      }

      final byId = {for (final row in history) row['id'] as String: row};
      for (final reversal in history.where((r) => r['type'] == 'REVERSAL')) {
        final origId = reversal['reverses_id'] as String;
        final revId = reversal['id'] as String;
        final original = byId[origId];
        if (original == null ||
            (original['sequence'] as int) >= (reversal['sequence'] as int) ||
            {'OPENING', 'REVERSAL'}.contains(original['type'])) {
          throw const FormatException('Invalid cancellation link.');
        }
        final origCashCount =
            raw.select(
                  'SELECT COUNT(*) AS n FROM cash_movements WHERE transaction_id=?',
                  [origId],
                ).single['n']
                as int;
        final origStockCount =
            raw.select(
                  'SELECT COUNT(*) AS n FROM stock_movements WHERE transaction_id=?',
                  [origId],
                ).single['n']
                as int;
        final isStockOnlyInvestment =
            userVersion >= 2 &&
            original['type'] == 'INVESTMENT' &&
            origCashCount == 0 &&
            origStockCount > 0;

        for (final field in _contributionFields) {
          if (isStockOnlyInvestment && field == 'cogs_paisa') continue;
          if (BigInt.from(original[field] as int) +
                  BigInt.from(reversal[field] as int) !=
              BigInt.zero) {
            throw const FormatException(
              'Cancellation report values do not match.',
            );
          }
        }
        final movements = raw.select(
          'SELECT source_line_id,SUM(quantity_delta) q,SUM(value_delta_paisa) v '
          'FROM stock_movements WHERE transaction_id IN (?,?) GROUP BY source_line_id',
          [origId, revId],
        );
        if (isStockOnlyInvestment) {
          if (movements.any((r) => (r['q'] as int) != 0)) {
            throw const FormatException(
              'Cancellation stock quantities do not match.',
            );
          }
          final netStockVal = movements.fold<BigInt>(
            BigInt.zero,
            (sum, r) => sum + BigInt.from(r['v'] as int),
          );
          final netCogs =
              BigInt.from(original['cogs_paisa'] as int) +
              BigInt.from(reversal['cogs_paisa'] as int);
          if (netCogs != -netStockVal) {
            throw const FormatException(
              'Cancellation stock variance does not match.',
            );
          }
        } else if (movements.any(
          (r) => (r['q'] as int) != 0 || (r['v'] as int) != 0,
        )) {
          throw const FormatException(
            'Cancellation stock values do not match.',
          );
        }
        final cashSum =
            raw.select(
                  'SELECT COALESCE(SUM(signed_amount_paisa),0) AS n FROM cash_movements WHERE transaction_id IN (?,?)',
                  [origId, revId],
                ).single['n']
                as int;
        final revLinesCount =
            raw.select(
                  'SELECT COUNT(*) AS n FROM transaction_lines WHERE transaction_id=?',
                  [revId],
                ).single['n']
                as int;
        if (userVersion >= 3 &&
            BigInt.from(original['account_opening_paisa'] as int) +
                    BigInt.from(reversal['account_opening_paisa'] as int) !=
                BigInt.zero) {
          throw const FormatException(
            'Cancellation report values do not match.',
          );
        }
        if (cashSum != 0 ||
            revLinesCount != 0 ||
            original['total_paisa'] != reversal['total_paisa']) {
          throw const FormatException(
            'Cancellation cash or detail values do not match.',
          );
        }
      }

      if (userVersion >= 2) {
        _validateV2ReturnsAndImei(raw, history, byId);
      }
      if (userVersion >= 3) {
        _validateV3Accounts(raw, history);
      }
    } finally {
      raw.close();
      expected.close();
    }
  }

  static void _validateV3Accounts(sql.Database raw, sql.ResultSet history) {
    final cashSums = <String, int>{
      for (final row in raw.select(
        'SELECT transaction_id, COALESCE(SUM(signed_amount_paisa),0) AS n '
        'FROM cash_movements GROUP BY transaction_id',
      ))
        row['transaction_id'] as String: row['n'] as int,
    };
    final stockCounts = <String, int>{
      for (final row in raw.select(
        'SELECT transaction_id, COUNT(*) AS n '
        'FROM stock_movements GROUP BY transaction_id',
      ))
        row['transaction_id'] as String: row['n'] as int,
    };
    final acctSums = <String, int>{
      for (final row in raw.select(
        'SELECT transaction_id, COALESCE(SUM(signed_amount_paisa),0) AS n '
        'FROM account_movements GROUP BY transaction_id',
      ))
        row['transaction_id'] as String: row['n'] as int,
    };
    final acctCounts = <String, int>{
      for (final row in raw.select(
        'SELECT transaction_id, COUNT(*) AS n '
        'FROM account_movements GROUP BY transaction_id',
      ))
        row['transaction_id'] as String: row['n'] as int,
    };

    for (final tx in history) {
      final id = tx['id'] as String;
      final type = tx['type'] as String;
      final accountId = tx['account_id'] as String?;
      final total = tx['total_paisa'] as int;
      final paid = tx['paid_paisa'] as int;
      final acctOpening = tx['account_opening_paisa'] as int;
      final cashSum = cashSums[id] ?? 0;
      final stockCount = stockCounts[id] ?? 0;
      final acctSum = acctSums[id] ?? 0;
      final acctCount = acctCounts[id] ?? 0;

      switch (type) {
        case 'SALE':
        case 'PURCHASE':
        case 'SALE_RETURN':
        case 'PURCHASE_RETURN':
          final cashSign = (type == 'SALE' || type == 'PURCHASE_RETURN')
              ? 1
              : -1;
          final acctSign = cashSign;
          final remainder = total - paid;
          if (accountId == null) {
            if (paid != total || acctCount != 0) {
              throw const FormatException(
                'Walk-in trade must be fully paid with no account movements.',
              );
            }
          } else {
            if (paid < 0 || paid > total || cashSum != cashSign * paid) {
              throw const FormatException(
                'Trade cash payment does not match paid_paisa.',
              );
            }
            if (acctSum != acctSign * remainder) {
              throw const FormatException(
                'Trade account movement does not match unpaid balance.',
              );
            }
          }
        case 'RECEIVE':
        case 'PAY':
          final sign = type == 'RECEIVE' ? 1 : -1;
          if (accountId == null ||
              total <= 0 ||
              paid != 0 ||
              stockCount != 0 ||
              cashSum != sign * total ||
              acctSum != -sign * total ||
              acctOpening != 0 ||
              _contributionFields.any((f) => (tx[f] as int) != 0)) {
            throw const FormatException(
              'Account settlement entry is inconsistent.',
            );
          }
        case 'ACCOUNT_OPENING':
          if (accountId == null ||
              total <= 0 ||
              paid != 0 ||
              cashSum != 0 ||
              stockCount != 0 ||
              acctSum != acctOpening ||
              acctOpening.abs() != total ||
              _contributionFields.any((f) => (tx[f] as int) != 0)) {
            throw const FormatException(
              'Account opening balance entry is inconsistent.',
            );
          }
        case 'REVERSAL':
          break;
        default:
          if (acctCount != 0 || acctOpening != 0) {
            throw const FormatException(
              'Unexpected account movement on non-account entry.',
            );
          }
      }
    }

    final unbalancedAccountReversals = raw.select(
      "SELECT r.id FROM transactions r "
      "JOIN account_movements m ON m.transaction_id IN (r.id, r.reverses_id) "
      "WHERE r.type='REVERSAL' "
      "GROUP BY r.id, m.account_id "
      "HAVING SUM(m.signed_amount_paisa) != 0 "
      "LIMIT 1",
    );
    if (unbalancedAccountReversals.isNotEmpty) {
      throw const FormatException(
        'Cancellation account movements do not match.',
      );
    }
  }

  static void _validateV2ReturnsAndImei(
    sql.Database raw,
    sql.ResultSet history,
    Map<String, sql.Row> byId,
  ) {
    for (final ret in history.where(
      (r) => r['type'] == 'SALE_RETURN' || r['type'] == 'PURCHASE_RETURN',
    )) {
      final retId = ret['id'] as String;
      final retType = ret['type'] as String;
      final origId = ret['linked_transaction_id'] as String?;
      final original = origId == null ? null : byId[origId];
      final expectedOrigType = retType == 'SALE_RETURN' ? 'SALE' : 'PURCHASE';
      if (original == null ||
          original['type'] != expectedOrigType ||
          (original['sequence'] as int) >= (ret['sequence'] as int)) {
        throw const FormatException('Invalid return link.');
      }
      final retLines = raw.select(
        'SELECT l.id, l.product_id, l.original_line_id, l.return_disposition, '
        'ol.transaction_id AS orig_tx_id, ol.product_id AS orig_product_id '
        'FROM transaction_lines l '
        'LEFT JOIN transaction_lines ol ON ol.id=l.original_line_id '
        'WHERE l.transaction_id=?',
        [retId],
      );
      if (retLines.isEmpty) {
        throw const FormatException('Return must contain at least one line.');
      }
      for (final line in retLines) {
        if (line['original_line_id'] == null ||
            line['orig_tx_id'] != origId ||
            line['orig_product_id'] != line['product_id']) {
          throw const FormatException('Return line reference is invalid.');
        }
        final disp = line['return_disposition'] as String?;
        if (retType == 'SALE_RETURN' &&
            disp != 'RESTOCK' &&
            disp != 'DAMAGED_LOSS') {
          throw const FormatException('Sale return disposition is invalid.');
        }
        if (retType == 'PURCHASE_RETURN' && disp != null) {
          throw const FormatException(
            'Purchase return must not set a sale return disposition.',
          );
        }
      }
    }

    // Total unreversed returned quantity per original line cannot exceed original quantity.
    final overReturned = raw.select(
      "SELECT rl.original_line_id "
      "FROM transaction_lines rl "
      "JOIN transactions rt ON rt.id=rl.transaction_id "
      "JOIN transaction_lines ol ON ol.id=rl.original_line_id "
      "WHERE rt.type IN ('SALE_RETURN','PURCHASE_RETURN') "
      "AND NOT EXISTS (SELECT 1 FROM transactions r WHERE r.reverses_id=rt.id) "
      "GROUP BY rl.original_line_id "
      "HAVING SUM(rl.quantity) > ol.quantity",
    );
    if (overReturned.isNotEmpty) {
      throw const FormatException('Returned quantity exceeds original line.');
    }

    // Phase C IMEI product balance consistency invariant.
    final imeiMismatch = raw.select(
      "SELECT p.id FROM products p "
      "LEFT JOIN product_balances b ON b.product_id=p.id "
      "LEFT JOIN (SELECT product_id, COUNT(*) AS q, COALESCE(SUM(cost_paisa),0) AS v FROM imei_units WHERE status='IN_STOCK' GROUP BY product_id) u "
      "ON u.product_id=p.id "
      "WHERE p.tracking_mode='IMEI' "
      "AND (COALESCE(b.quantity,0)!=COALESCE(u.q,0) OR COALESCE(b.value_paisa,0)!=COALESCE(u.v,0))",
    );
    if (imeiMismatch.isNotEmpty) {
      throw const FormatException(
        'IMEI unit inventory does not match product balances.',
      );
    }

    final strayImeiUnits = raw.select(
      "SELECT u.id FROM imei_units u "
      "JOIN products p ON p.id=u.product_id "
      "WHERE p.tracking_mode!='IMEI' LIMIT 1",
    );
    if (strayImeiUnits.isNotEmpty) {
      throw const FormatException('IMEI units found for non-IMEI product.');
    }

    final crossSlotCollision = raw.select(
      "SELECT a.id FROM imei_units a "
      "JOIN imei_units b ON a.id != b.id "
      "WHERE a.status='IN_STOCK' AND b.status='IN_STOCK' "
      "AND (a.imei1 = b.imei2 OR (a.imei2 IS NOT NULL AND a.imei2 = b.imei1)) "
      "LIMIT 1",
    );
    if (crossSlotCollision.isNotEmpty) {
      throw const FormatException(
        'Duplicate active IMEI detected across SIM slots.',
      );
    }

    final invalidUnitTxLinks = raw.select(
      "SELECT u.id FROM imei_units u "
      "JOIN transactions pt ON pt.id=u.purchase_tx_id "
      "LEFT JOIN transactions st ON st.id=u.sale_tx_id "
      "WHERE pt.type NOT IN ('PURCHASE','INVESTMENT') "
      "OR (u.status='SOLD' AND (u.sale_tx_id IS NULL OR st.type!='SALE')) "
      "OR (u.status!='SOLD' AND u.sale_tx_id IS NOT NULL) "
      "LIMIT 1",
    );
    if (invalidUnitTxLinks.isNotEmpty) {
      throw const FormatException(
        'IMEI unit status or transaction link is invalid.',
      );
    }

    final invalidImeiAuditLinks = raw.select(
      "SELECT k.id FROM transaction_imei_links k "
      "JOIN transactions t ON t.id=k.transaction_id "
      "JOIN transaction_lines l ON l.id=k.line_id "
      "JOIN imei_units u ON u.id=k.imei_unit_id "
      "WHERE u.product_id!=l.product_id "
      "OR (t.type!='REVERSAL' AND l.transaction_id!=t.id) "
      "OR (t.type='REVERSAL' AND (l.transaction_id!=t.reverses_id OR k.event!='REVERSAL')) "
      "LIMIT 1",
    );
    if (invalidImeiAuditLinks.isNotEmpty) {
      throw const FormatException('IMEI audit link relationships are invalid.');
    }
  }

  /// Creates the mandatory safety copy before asking the user to replace records.
  Future<File?> restore(
    RestorePreview preview,
    Future<bool> Function(File safety) confirm,
  ) async {
    db.enterMaintenance();
    var closed = false;
    try {
      await validateDatabase(
        preview.file,
        expectedSchemaVersion: _currentSchemaVersion,
      );
      final safety = await _createBackup();
      final safetyFile = await safety.file.rename(
        p.join(
          backupDirectory.path,
          '${DateTime.now().toUtc().microsecondsSinceEpoch}.safety.zip',
        ),
      );
      if (!await confirm(safetyFile)) return null;
      if (await _journal.exists()) {
        throw StateError('A previous restore must be recovered first.');
      }
      if (!await target.exists()) {
        throw StateError('Current database file is missing. Restore stopped.');
      }
      if (await _previous.exists()) await _previous.delete();
      await preview.file.copy(_incoming.path);
      await _journal.writeAsString(jsonEncode({'version': 1}), flush: true);
      await db.customStatement('PRAGMA wal_checkpoint(TRUNCATE)');
      await db.close();
      closed = true;
      connectionClosed = true;
      await target.rename(_previous.path);
      await onRestoreCheckpoint?.call('oldMoved');
      await _incoming.rename(target.path);
      await onRestoreCheckpoint?.call('newInstalled');
      await validateDatabase(
        target,
        expectedSchemaVersion: _currentSchemaVersion,
      );
      await _journal.delete();
      // The absent journal commits the validated replacement. Old-file cleanup
      // must not turn a completed restore into a reported failure.
      try {
        if (await _previous.exists()) {
          await _previous.delete();
        }
      } on FileSystemException {
        /* Retained private safety file. */
      }
      return safetyFile;
    } catch (_) {
      if (closed) {
        await recoverPending(target);
      } else if (await _journal.exists()) {
        await _journal.delete();
      }
      rethrow;
    } finally {
      db.exitMaintenance();
    }
  }

  /// Startup rolls back an interrupted swap before opening any database connection.
  static Future<void> recoverPending(File target) async {
    final journal = File('${target.path}.restore.json');
    if (!await journal.exists()) return;
    final previous = File('${target.path}.previous');
    final incoming = File('${target.path}.incoming');
    if (await previous.exists()) {
      await validateDatabase(previous);
      for (final suffix in ['', '-wal', '-shm', '-journal']) {
        final file = File('${target.path}$suffix');
        if (await file.exists()) await file.delete();
      }
      await previous.rename(target.path);
    } else {
      if (!await target.exists()) {
        throw StateError(
          'Interrupted restore needs recovery. Current files were retained.',
        );
      }
      await validateDatabase(target);
    }
    if (await incoming.exists()) await incoming.delete();
    await journal.delete();
  }
}
