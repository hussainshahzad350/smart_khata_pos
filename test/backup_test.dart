import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:drift/native.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/data/backup_service.dart';
import 'package:smart_khata_app/data/shop_database.dart';
import 'package:smart_khata_app/data/trade.dart';

void main() {
  late Directory dir;
  late File target;
  late ShopDatabase db;
  late BackupService service;
  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    dir = await Directory.systemTemp.createTemp('khata-backup-');
    target = File('${dir.path}/current.sqlite');
    db = ShopDatabase.testing(NativeDatabase(target));
    service = BackupService(db, target);
    await db.addProduct('Mouse', 'M', '', 70000, null);
    final product = (await db.products()).single.read<String>('id');
    await db.openShop('open', 'Test shop', 5000000, []);
    await db.postTrade(
      operationId: 'buy',
      sale: false,
      lines: [TradeLine(product, 20, 50000)],
    );
    final sale = await db.postTrade(
      operationId: 'sale',
      sale: true,
      lines: [TradeLine(product, 5, 70000)],
    );
    await db.cancelLatest(
      operationId: 'undo',
      originalId: sale,
      reason: 'Wrong price',
    );
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });
  Future<File> edited(
    File backup, {
    Map<String, dynamic> Function(Map<String, dynamic>)? manifest,
    bool damage = false,
    String? extra,
  }) async {
    final archive = ZipDecoder().decodeBytes(await backup.readAsBytes());
    final raw =
        jsonDecode(utf8.decode(archive.find('manifest.json')!.content))
            as Map<String, dynamic>;
    final content = archive.find('database.sqlite')!.content.toList();
    if (damage) content[30] ^= 1;
    final next = Archive()
      ..add(
        ArchiveFile.bytes(
          'manifest.json',
          utf8.encode(jsonEncode(manifest?.call(raw) ?? raw)),
        )..compression = CompressionType.none,
      )
      ..add(
        ArchiveFile.bytes('database.sqlite', content)
          ..compression = CompressionType.none,
      );
    if (extra != null) {
      next.add(
        ArchiveFile.bytes(extra, [1])..compression = CompressionType.none,
      );
    }
    return File('${dir.path}/edited.zip')
      ..writeAsBytesSync(ZipEncoder().encodeBytes(next));
  }

  test(
    'consistent WAL snapshot round trips to a fresh shop and keeps safety backup',
    () async {
      await db.customStatement('PRAGMA journal_mode=WAL');
      final artifact = await service.createBackup();
      expect(
        (await db
                .customSelect('SELECT last_backup_at_utc FROM settings')
                .getSingle())
            .readNullable<String>('last_backup_at_utc'),
        isNull,
      );
      final preview = await service.inspect(artifact.file);
      expect(preview.cash, 4000000);
      expect(preview.stock, 1000000);
      expect(preview.entries, 4);
      final freshFile = File('${dir.path}/fresh.sqlite');
      final fresh = ShopDatabase.testing(NativeDatabase(freshFile));
      await fresh.isOpen();
      final freshService = BackupService(fresh, freshFile);
      final safety = await freshService.restore(preview, (file) async {
        expect(await file.exists(), true);
        return true;
      });
      expect(await safety!.exists(), true);
      final reopened = ShopDatabase.testing(NativeDatabase(freshFile));
      expect(await reopened.cash(), 4000000);
      expect(await reopened.stock(), 1000000);
      expect((await reopened.history()).length, 4);
      await reopened.verifyLedger();
      await reopened.close();
      await fresh.close();
      await service.recordSuccessfulExport(artifact.createdAt);
      expect(
        (await db
                .customSelect('SELECT last_backup_at_utc FROM settings')
                .getSingle())
            .readNullable<String>('last_backup_at_utc'),
        artifact.createdAt.toIso8601String(),
      );
    },
  );
  test(
    'existing stock investment and its cancellation survive backup restore',
    () async {
      final product = (await db.products()).single.read<String>('id');
      final cancelled = await db.postExistingStock(
        operationId: 'omitted-1',
        productId: product,
        quantity: 3,
        unitCost: 125050,
      );
      await db.cancelLatest(
        operationId: 'undo-omitted',
        originalId: cancelled,
        reason: 'Wrong count',
      );
      await db.postExistingStock(
        operationId: 'omitted-2',
        productId: product,
        quantity: 2,
        unitCost: 125050,
      );
      final artifact = await service.createBackup();
      final preview = await service.inspect(artifact.file);
      expect(preview.stock, 1250100);
      expect(preview.cash, 4000000);
      final freshFile = File('${dir.path}/stock-restore.sqlite');
      final fresh = ShopDatabase.testing(NativeDatabase(freshFile));
      await fresh.isOpen();
      await BackupService(fresh, freshFile).restore(preview, (_) async => true);
      final reopened = ShopDatabase.testing(NativeDatabase(freshFile));
      try {
        expect(await reopened.stock(), 1250100);
        expect(await reopened.cash(), 4000000);
        expect((await reopened.products()).single.read<int>('quantity'), 22);
        expect((await reopened.report()).amounts['investment_paisa'], 250100);
        await reopened.verifyLedger();
      } finally {
        await reopened.close();
        await fresh.close();
      }
    },
  );
  test(
    'edited archived product restores and can be unarchived without losing stock',
    () async {
      final product = (await db.products()).single.read<String>('id');
      await db.updateProduct(
        id: product,
        name: 'Wireless Mouse',
        code: 'WM',
        category: 'Computer',
        price: 125050,
        threshold: 4,
      );
      await db.archive(product);
      final artifact = await service.createBackup();
      final preview = await service.inspect(artifact.file);
      final freshFile = File('${dir.path}/catalogue-restore.sqlite');
      final fresh = ShopDatabase.testing(NativeDatabase(freshFile));
      await fresh.isOpen();
      await BackupService(fresh, freshFile).restore(preview, (_) async => true);
      final reopened = ShopDatabase.testing(NativeDatabase(freshFile));
      try {
        final p = (await reopened.products()).single;
        expect(p.read<String>('id'), product);
        expect(p.read<String>('name'), 'Wireless Mouse');
        expect(p.read<String>('code'), 'WM');
        expect(p.read<int>('default_sale_price_paisa'), 125050);
        expect(p.read<int>('low_stock_threshold'), 4);
        expect(p.read<int>('active'), 0);
        await reopened.unarchive(product);
        expect((await reopened.products()).single.read<int>('active'), 1);
        expect((await reopened.products()).single.read<int>('quantity'), 20);
        expect(await reopened.cash(), 4000000);
        expect(await reopened.stock(), 1000000);
        await reopened.verifyLedger();
      } finally {
        await reopened.close();
        await fresh.close();
      }
    },
  );
  test(
    'corrupt, future-schema, wrong currency and path entries preserve current records',
    () async {
      final artifact = await service.createBackup();
      for (final file in [await edited(artifact.file, damage: true)]) {
        await expectLater(service.inspect(file), throwsA(anything));
      }
      for (final change in [
        <String, dynamic>{'schemaVersion': 3},
        <String, dynamic>{'schemaVersion': 1},
        <String, dynamic>{'currency': 'USD'},
        <String, dynamic>{'formatVersion': 9},
      ]) {
        final file = await edited(
          artifact.file,
          manifest: (m) => {...m, ...change},
        );
        await expectLater(service.inspect(file), throwsA(anything));
      }
      await expectLater(
        service.inspect(await edited(artifact.file, extra: '../escape')),
        throwsA(anything),
      );
      final huge = File('${dir.path}/huge.zip');
      final handle = await huge.open(mode: FileMode.write);
      await handle.truncate(BackupService.maxArchiveBytes + 1);
      await handle.close();
      await expectLater(service.inspect(huge), throwsFormatException);
      expect(await db.cash(), 4000000);
      expect((await db.history()).length, 4);
    },
  );
  test(
    'cancelled confirmation changes no ledger and retains verified safety copy',
    () async {
      final artifact = await service.createBackup();
      final preview = await service.inspect(artifact.file);
      File? safety;
      expect(
        await service.restore(preview, (file) async {
          safety = file;
          return false;
        }),
        isNull,
      );
      expect(await safety!.exists(), true);
      expect(await db.cash(), 4000000);
      await db.postCash(
        operationId: 'after',
        kind: CashKind.income,
        amount: 100,
        category: 'Other',
        reason: 'Test',
      );
      expect(await db.cash(), 4000100);
    },
  );
  test(
    'a failed safety backup stops before confirmation and replacement',
    () async {
      final artifact = await service.createBackup();
      final preview = await service.inspect(artifact.file);
      await db.customStatement(
        "CREATE TRIGGER unexpected AFTER INSERT ON products BEGIN SELECT 1; END",
      );
      var confirmed = false;
      await expectLater(
        service.restore(preview, (_) async {
          confirmed = true;
          return true;
        }),
        throwsA(anything),
      );
      expect(confirmed, false);
      expect(await db.cash(), 4000000);
    },
  );
  test(
    'failure after installing restored file rolls back previous ledger',
    () async {
      final artifact = await service.createBackup();
      final preview = await service.inspect(artifact.file);
      await db.postCash(
        operationId: 'new',
        kind: CashKind.income,
        amount: 123,
        category: 'Other',
        reason: 'Later',
      );
      final failing = BackupService(
        db,
        target,
        onRestoreCheckpoint: (stage) async {
          if (stage == 'newInstalled') {
            throw StateError('Simulated interruption');
          }
        },
      );
      await expectLater(
        failing.restore(preview, (_) async => true),
        throwsStateError,
      );
      db = ShopDatabase.testing(NativeDatabase(target));
      expect(await db.cash(), 4000123);
      expect((await db.history()).length, 5);
      await db.verifyLedger();
      expect(await File('${target.path}.restore.json').exists(), false);
    },
  );
  test(
    'startup rolls an interrupted swap back before opening current file',
    () async {
      final artifact = await service.createBackup();
      final preview = await service.inspect(artifact.file);
      await db.postCash(
        operationId: 'new',
        kind: CashKind.income,
        amount: 456,
        category: 'Other',
        reason: 'Later',
      );
      await db.close();
      await target.rename('${target.path}.previous');
      await preview.file.copy(target.path);
      await File(
        '${target.path}.restore.json',
      ).writeAsString('{"version":1}', flush: true);
      await BackupService.recoverPending(target);
      db = ShopDatabase.testing(NativeDatabase(target));
      expect(await db.cash(), 4000456);
      await db.verifyLedger();
    },
  );
  test('maintenance blocks financial and catalogue writes', () async {
    db.enterMaintenance();
    await expectLater(
      db.postCash(
        operationId: 'x',
        kind: CashKind.income,
        amount: 1,
        category: 'Other',
        reason: 'Test',
      ),
      throwsStateError,
    );
    await expectLater(
      db.addProduct('Cable', 'C', '', 100, null),
      throwsStateError,
    );
    db.exitMaintenance();
    expect(await db.cash(), 4000000);
  });
}
