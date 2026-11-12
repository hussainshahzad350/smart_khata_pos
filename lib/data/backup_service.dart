import 'dart:convert';
import '../core/app_info.dart';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:drift/drift.dart' show Variable;
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sql;
import 'package:uuid/uuid.dart';
import 'shop_database.dart';

// Each validation connection owns its distinct staging file and executor.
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

/// Version-one stored ZIP backups and a journalled, recoverable file replacement.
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
  File get _journal => File('${target.path}.restore.json');
  File get _previous => File('${target.path}.previous');
  File get _incoming => File('${target.path}.incoming');

  /// Each ledger keeps its safety copies apart from test or other databases.
  Directory get backupDirectory => Directory(
    p.join(target.parent.path, '${p.basename(target.path)}.backups'),
  );
  File _work(String suffix) {
    backupDirectory.createSync(recursive: true);
    return File(
      p.join(backupDirectory.path, 'backup-${const Uuid().v4()}.$suffix'),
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
      await validateDatabase(snapshot);
      final bytes = await snapshot.readAsBytes();
      if (bytes.length > maxArchiveBytes - 65536) {
        throw const FormatException(
          'Database exceeds the 100 MB backup limit.',
        );
      }
      final created = DateTime.now().toUtc();
      final manifest = utf8.encode(
        jsonEncode({
          'formatVersion': _format,
          'appVersion': AppInfo.fullVersion,
          'schemaVersion': 1,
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
      await archiveFile.writeAsBytes(
        ZipEncoder().encodeBytes(archive),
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
  Future<RestorePreview> inspect(File archiveFile) async {
    final staged = _work('staged.sqlite');
    try {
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
      if (raw is! Map<String, dynamic> ||
          raw['formatVersion'] != _format ||
          raw['schemaVersion'] != 1 ||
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
      await staged.writeAsBytes(databaseBytes, flush: true);
      await validateDatabase(staged);
      final candidate = _SnapshotDatabase(staged);
      try {
        final settings = await candidate
            .customSelect('SELECT business_name FROM settings')
            .getSingleOrNull();
        return RestorePreview(
          staged,
          raw['createdAtUtc'] as String,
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
  static Future<void> validateDatabase(File file) async {
    final raw = sql.sqlite3.open(file.path, mode: sql.OpenMode.readOnly);
    final expected = sql.sqlite3.openInMemory();
    try {
      if (raw.select('PRAGMA user_version').single.values.single != 1 ||
          raw
              .select('PRAGMA integrity_check')
              .any((r) => r.values.single != 'ok') ||
          raw.select('PRAGMA foreign_key_check').isNotEmpty) {
        throw const FormatException(
          'Database integrity or schema version failed.',
        );
      }
      for (final statement in ShopDatabase.schemaStatements) {
        expected.execute(statement);
      }
      const query =
          "SELECT type,name,tbl_name,sql FROM sqlite_master WHERE sql IS NOT NULL ORDER BY type,name";
      if (jsonEncode(
            raw.select(query).map((r) => r.values.toList()).toList(),
          ) !=
          jsonEncode(
            expected.select(query).map((r) => r.values.toList()).toList(),
          )) {
        throw const FormatException('Database schema is incompatible.');
      }
    } finally {
      raw.close();
      expected.close();
    }
    final candidate = _SnapshotDatabase(file);
    try {
      final open = await candidate.isOpen();
      final history = await candidate.history();
      final openings = history
          .where((r) => r.read<String>('type') == 'OPENING')
          .toList();
      if (open
          ? openings.length != 1 || openings.single.read<int>('sequence') != 1
          : history.isNotEmpty) {
        throw const FormatException('Opening records are inconsistent.');
      }
      if (open) {
        await candidate.verifyLedger();
      } else if (await candidate.cash() != 0 || await candidate.stock() != 0) {
        throw const FormatException(
          'Unopened shop contains financial balances.',
        );
      }
      final invalidSources = await candidate
          .customSelect(
            "SELECT m.id FROM stock_movements m JOIN transaction_lines l ON l.id=m.source_line_id JOIN transactions t ON t.id=m.transaction_id WHERE m.product_id!=l.product_id OR (t.type!='REVERSAL' AND l.transaction_id!=t.id) OR (t.type='REVERSAL' AND l.transaction_id!=t.reverses_id)",
          )
          .get();
      if (invalidSources.isNotEmpty) {
        throw const FormatException('Stock source relationships are invalid.');
      }
      for (final reversal in history.where(
        (r) => r.read<String>('type') == 'REVERSAL',
      )) {
        final original = await candidate.transactionHeader(
          reversal.read<String>('reverses_id'),
        );
        if (original.read<int>('sequence') >= reversal.read<int>('sequence') ||
            {'OPENING', 'REVERSAL'}.contains(original.read<String>('type'))) {
          throw const FormatException('Invalid cancellation link.');
        }
        for (final field in [
          'sales_paisa',
          'cogs_paisa',
          'other_income_paisa',
          'expense_paisa',
          'stock_loss_paisa',
          'cash_adjustment_paisa',
          'investment_paisa',
          'withdrawal_paisa',
        ]) {
          if (BigInt.from(original.read<int>(field)) +
                  BigInt.from(reversal.read<int>(field)) !=
              BigInt.zero) {
            throw const FormatException(
              'Cancellation report values do not match.',
            );
          }
        }
        final pair = [original.read<String>('id'), reversal.read<String>('id')];
        final movements = await candidate
            .customSelect(
              'SELECT source_line_id,SUM(quantity_delta) q,SUM(value_delta_paisa) v FROM stock_movements WHERE transaction_id IN (?,?) GROUP BY source_line_id',
              variables: pair.map(Variable.new).toList(),
            )
            .get();
        if (movements.any(
          (r) => r.read<int>('q') != 0 || r.read<int>('v') != 0,
        )) {
          throw const FormatException(
            'Cancellation stock values do not match.',
          );
        }
        final cashMovements = await candidate
            .customSelect(
              'SELECT COALESCE(SUM(signed_amount_paisa),0) n FROM cash_movements WHERE transaction_id IN (?,?)',
              variables: pair.map(Variable.new).toList(),
            )
            .getSingle();
        if (cashMovements.read<int>('n') != 0 ||
            (await candidate.transactionLines(pair[1])).isNotEmpty ||
            original.read<int>('total_paisa') !=
                reversal.read<int>('total_paisa')) {
          throw const FormatException(
            'Cancellation cash or detail values do not match.',
          );
        }
      }
    } finally {
      await candidate.close();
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
      await validateDatabase(preview.file);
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
      await validateDatabase(target);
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
