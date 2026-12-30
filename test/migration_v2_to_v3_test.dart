import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sql;
import 'package:smart_khata_app/core/finance.dart';
import 'package:smart_khata_app/data/backup_service.dart';
import 'package:smart_khata_app/data/shop_database.dart';

class _SeedSummary {
  const _SeedSummary({
    required this.cash,
    required this.stock,
    required this.txCount,
    required this.profit,
  });
  final int cash;
  final int stock;
  final int txCount;
  final int profit;
}

_SeedSummary _createRealisticV2Database(File file) {
  final raw = sql.sqlite3.open(file.path);
  try {
    raw.execute('PRAGMA foreign_keys = ON');
    raw.execute('PRAGMA user_version = 2');
    for (final stmt in ShopDatabase.schemaStatementsV2) {
      raw.execute(stmt);
    }

    // Product
    raw.execute(
      "INSERT INTO products (id,name,normalized_name,code,category,default_sale_price_paisa,low_stock_threshold,active,created_at_utc,tracking_mode) "
      "VALUES ('p1','USB-C Cable','usb-c cable','CAB1','Cables',50000,5,1,'2026-12-01T05:00:00.000Z','QUANTITY')",
    );

    const openCash = 5000000; // PKR 50,000
    const openQty = 10;
    const openCost = 20000; // PKR 200 each
    const openStock = openQty * openCost;
    const openCapital = openCash + openStock;

    raw.execute(
      "INSERT INTO settings VALUES (1,'Raza Mobiles','PKR','Asia/Karachi',1,?,NULL)",
      [openCapital],
    );

    // Seq 1: OPENING
    raw.execute(
      "INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa) "
      "VALUES ('tx-open','op-open',1,'OPENING','2026-12-01T05:00:00.000Z','2026-12-01',?)",
      [openCapital],
    );
    raw.execute(
      "INSERT INTO cash_movements VALUES ('cm-open','tx-open',?,'OPENING',NULL)",
      [openCash],
    );
    raw.execute(
      "INSERT INTO transaction_lines VALUES ('l-open','tx-open','p1',?,?,0,0,?,NULL,NULL)",
      [openQty, openCost, openStock],
    );
    raw.execute(
      "INSERT INTO stock_movements VALUES ('sm-open','tx-open','p1','l-open',?,?)",
      [openQty, openStock],
    );
    raw.execute("INSERT INTO product_balances VALUES ('p1',?,?)", [
      openQty,
      openStock,
    ]);

    // Seq 2: PURCHASE (5 * 220 = 1100 PKR = 110000 paisa)
    const buyQty = 5;
    const buyUnit = 22000;
    const buyTotal = buyQty * buyUnit;
    raw.execute(
      "INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,note) "
      "VALUES ('tx-buy','op-buy',2,'PURCHASE','2026-12-02T06:00:00.000Z','2026-12-02',?,'Supplier batch')",
      [buyTotal],
    );
    raw.execute(
      "INSERT INTO transaction_lines VALUES ('l-buy','tx-buy','p1',?,?,0,0,?,NULL,NULL)",
      [buyQty, buyUnit, buyTotal],
    );
    raw.execute(
      "INSERT INTO stock_movements VALUES ('sm-buy','tx-buy','p1','l-buy',?,?)",
      [buyQty, buyTotal],
    );
    raw.execute(
      "INSERT INTO cash_movements VALUES ('cm-buy','tx-buy',?,'PURCHASE',NULL)",
      [-buyTotal],
    );
    var curQty = openQty + buyQty;
    var curVal = openStock + buyTotal;
    raw.execute(
      "UPDATE product_balances SET quantity=?,value_paisa=? WHERE product_id='p1'",
      [curQty, curVal],
    );

    // Seq 3: SALE (4 * 500 = 2000 PKR = 200000 paisa)
    const saleQty = 4;
    const saleUnit = 50000;
    const saleTotal = saleQty * saleUnit;
    final saleCost = stockCost(curVal, curQty, saleQty);
    raw.execute(
      "INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,sales_paisa,cogs_paisa) "
      "VALUES ('tx-sale','op-sale',3,'SALE','2026-12-03T07:00:00.000Z','2026-12-03',?,?,?)",
      [saleTotal, saleTotal, saleCost],
    );
    raw.execute(
      "INSERT INTO transaction_lines VALUES ('l-sale','tx-sale','p1',?,?,0,?,?,NULL,NULL)",
      [saleQty, saleUnit, saleTotal, saleCost],
    );
    raw.execute(
      "INSERT INTO stock_movements VALUES ('sm-sale','tx-sale','p1','l-sale',?,?)",
      [-saleQty, -saleCost],
    );
    raw.execute(
      "INSERT INTO cash_movements VALUES ('cm-sale','tx-sale',?,'SALE',NULL)",
      [saleTotal],
    );
    curQty -= saleQty;
    curVal -= saleCost;
    raw.execute(
      "UPDATE product_balances SET quantity=?,value_paisa=? WHERE product_id='p1'",
      [curQty, curVal],
    );

    // Seq 4: SALE_RETURN (1 * 500 = 500 PKR = 50000 paisa, RESTOCK)
    final retCost = stockCost(saleCost, saleQty, 1);
    raw.execute(
      "INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,linked_transaction_id,reversal_reason,sales_paisa,cogs_paisa) "
      "VALUES ('tx-sr','op-sr',4,'SALE_RETURN','2026-12-04T08:00:00.000Z','2026-12-04',50000,'tx-sale','Defective',-50000,?)",
      [-retCost],
    );
    raw.execute(
      "INSERT INTO transaction_lines VALUES ('l-sr','tx-sr','p1',1,50000,0,50000,?,'l-sale','RESTOCK')",
      [retCost],
    );
    raw.execute(
      "INSERT INTO stock_movements VALUES ('sm-sr','tx-sr','p1','l-sr',1,?)",
      [retCost],
    );
    raw.execute(
      "INSERT INTO cash_movements VALUES ('cm-sr','tx-sr',-50000,'SALE_RETURN','Defective')",
    );
    curQty += 1;
    curVal += retCost;
    raw.execute(
      "UPDATE product_balances SET quantity=?,value_paisa=? WHERE product_id='p1'",
      [curQty, curVal],
    );

    // Seq 5: EXPENSE (15000 paisa)
    raw.execute(
      "INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,note,expense_paisa) "
      "VALUES ('tx-exp','op-exp',5,'EXPENSE','2026-12-05T09:00:00.000Z','2026-12-05',15000,'Tea',15000)",
    );
    raw.execute(
      "INSERT INTO cash_movements VALUES ('cm-exp','tx-exp',-15000,'Shop','Tea')",
    );

    final expectedCash = openCash - buyTotal + saleTotal - 50000 - 15000;
    final expectedProfit = (saleTotal - 50000) - (saleCost - retCost) - 15000;
    return _SeedSummary(
      cash: expectedCash,
      stock: curVal,
      txCount: 5,
      profit: expectedProfit,
    );
  } finally {
    raw.close();
  }
}

_SeedSummary _createRealisticV1Database(File file) {
  final raw = sql.sqlite3.open(file.path);
  try {
    raw.execute('PRAGMA foreign_keys = ON');
    raw.execute('PRAGMA user_version = 1');
    for (final stmt in ShopDatabase.schemaStatementsV1) {
      raw.execute(stmt);
    }
    raw.execute(
      "INSERT INTO products VALUES ('p1','Charger','charger','CHG1','Chargers',80000,2,1,'2026-12-01T05:00:00.000Z')",
    );
    const openCash = 2000000;
    const openStock = 5 * 40000;
    const openCapital = openCash + openStock;
    raw.execute(
      "INSERT INTO settings VALUES (1,'Legacy V1 Shop','PKR','Asia/Karachi',1,?,NULL)",
      [openCapital],
    );
    raw.execute(
      "INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa) "
      "VALUES ('tx-open','op-open',1,'OPENING','2026-12-01T05:00:00.000Z','2026-12-01',?)",
      [openCapital],
    );
    raw.execute(
      "INSERT INTO cash_movements VALUES ('cm-open','tx-open',?,'OPENING',NULL)",
      [openCash],
    );
    raw.execute(
      "INSERT INTO transaction_lines VALUES ('l-open','tx-open','p1',5,40000,0,0,?)",
      [openStock],
    );
    raw.execute(
      "INSERT INTO stock_movements VALUES ('sm-open','tx-open','p1','l-open',5,?)",
      [openStock],
    );
    raw.execute("INSERT INTO product_balances VALUES ('p1',5,?)", [openStock]);

    raw.execute(
      "INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,sales_paisa,cogs_paisa) "
      "VALUES ('tx-sale','op-sale',2,'SALE','2026-12-02T06:00:00.000Z','2026-12-02',160000,160000,80000)",
    );
    raw.execute(
      "INSERT INTO transaction_lines VALUES ('l-sale','tx-sale','p1',2,80000,0,160000,80000)",
    );
    raw.execute(
      "INSERT INTO stock_movements VALUES ('sm-sale','tx-sale','p1','l-sale',-2,-80000)",
    );
    raw.execute(
      "INSERT INTO cash_movements VALUES ('cm-sale','tx-sale',160000,'SALE',NULL)",
    );
    raw.execute(
      "UPDATE product_balances SET quantity=3,value_paisa=120000 WHERE product_id='p1'",
    );

    return const _SeedSummary(
      cash: openCash + 160000,
      stock: 120000,
      txCount: 2,
      profit: 80000,
    );
  } finally {
    raw.close();
  }
}

Future<void> _seedSampleV3AccountRows(File dbFile) async {
  // Open via ShopDatabase first to initialize v3 schema and opening state.
  final db = ShopDatabase.testing(NativeDatabase(dbFile));
  await db.addProduct('Case', 'CAS1', 'Cases', 100000, 1);
  final productId = (await db.products()).single.read<String>('id');
  await db.openShop(
    'op-open',
    'Al-Madina Mobiles',
    10000000, // PKR 100,000
    [OpeningLine(productId, 10, 50000)], // 10 * PKR 500 = PKR 5,000
  );
  await db.close();

  final raw = sql.sqlite3.open(dbFile.path);
  try {
    raw.execute('PRAGMA foreign_keys = ON');
    // Unified accounts: Ali (customer) & Bilal (supplier)
    raw.execute(
      "INSERT INTO accounts VALUES ('acc-ali','Ali','ali','03001234567','Regular',1,'2026-12-10T05:00:00.000Z','2026-12-10T05:00:00.000Z')",
    );
    raw.execute(
      "INSERT INTO accounts VALUES ('acc-bilal','Bilal','bilal',NULL,'Wholesale',1,'2026-12-10T05:05:00.000Z','2026-12-10T05:05:00.000Z')",
    );

    // Seq 2: ACCOUNT_OPENING for Ali (receivable +50000)
    raw.execute(
      "INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,account_id,paid_paisa,account_opening_paisa) "
      "VALUES ('tx-ao-1','op-ao-1',2,'ACCOUNT_OPENING','2026-12-10T05:10:00.000Z','2026-12-10',50000,'acc-ali',0,50000)",
    );
    raw.execute(
      "INSERT INTO account_movements VALUES ('am-ao-1','tx-ao-1','acc-ali',50000,'ACCOUNT_OPENING',NULL)",
    );

    // Seq 3: ACCOUNT_OPENING for Bilal (payable -30000)
    raw.execute(
      "INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,account_id,paid_paisa,account_opening_paisa) "
      "VALUES ('tx-ao-2','op-ao-2',3,'ACCOUNT_OPENING','2026-12-10T05:15:00.000Z','2026-12-10',30000,'acc-bilal',0,-30000)",
    );
    raw.execute(
      "INSERT INTO account_movements VALUES ('am-ao-2','tx-ao-2','acc-bilal',-30000,'ACCOUNT_OPENING',NULL)",
    );

    // Seq 4: Partial udhaar SALE to Ali (total 200000, paid 80000, credit 120000, cogs 100000)
    raw.execute(
      "INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,account_id,paid_paisa,sales_paisa,cogs_paisa) "
      "VALUES ('tx-usale','op-usale',4,'SALE','2026-12-11T06:00:00.000Z','2026-12-11',200000,'acc-ali',80000,200000,100000)",
    );
    raw.execute(
      "INSERT INTO transaction_lines VALUES ('l-usale','tx-usale',?,2,100000,0,200000,100000,NULL,NULL)",
      [productId],
    );
    raw.execute(
      "INSERT INTO stock_movements VALUES ('sm-usale','tx-usale',?,'l-usale',-2,-100000)",
      [productId],
    );
    raw.execute(
      "UPDATE product_balances SET quantity=8,value_paisa=400000 WHERE product_id=?",
      [productId],
    );
    raw.execute(
      "INSERT INTO cash_movements VALUES ('cm-usale','tx-usale',80000,'SALE',NULL)",
    );
    raw.execute(
      "INSERT INTO account_movements VALUES ('am-usale','tx-usale','acc-ali',120000,'SALE',NULL)",
    );

    // Seq 5: Full udhaar PURCHASE from Bilal (total 100000, paid 0, payable -100000)
    raw.execute(
      "INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,account_id,paid_paisa) "
      "VALUES ('tx-ubuy','op-ubuy',5,'PURCHASE','2026-12-11T07:00:00.000Z','2026-12-11',100000,'acc-bilal',0)",
    );
    raw.execute(
      "INSERT INTO transaction_lines VALUES ('l-ubuy','tx-ubuy',?,2,50000,0,0,100000,NULL,NULL)",
      [productId],
    );
    raw.execute(
      "INSERT INTO stock_movements VALUES ('sm-ubuy','tx-ubuy',?,'l-ubuy',2,100000)",
      [productId],
    );
    raw.execute(
      "UPDATE product_balances SET quantity=10,value_paisa=500000 WHERE product_id=?",
      [productId],
    );
    raw.execute(
      "INSERT INTO account_movements VALUES ('am-ubuy','tx-ubuy','acc-bilal',-100000,'PURCHASE',NULL)",
    );

    // Seq 6: RECEIVE from Ali (100000 cash in, -100000 account)
    raw.execute(
      "INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,account_id,paid_paisa) "
      "VALUES ('tx-rcv','op-rcv',6,'RECEIVE','2026-12-12T08:00:00.000Z','2026-12-12',100000,'acc-ali',0)",
    );
    raw.execute(
      "INSERT INTO cash_movements VALUES ('cm-rcv','tx-rcv',100000,'RECEIVE',NULL)",
    );
    raw.execute(
      "INSERT INTO account_movements VALUES ('am-rcv','tx-rcv','acc-ali',-100000,'RECEIVE',NULL)",
    );

    // Seq 7: PAY to Bilal (50000 cash out, +50000 account)
    raw.execute(
      "INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,account_id,paid_paisa) "
      "VALUES ('tx-pay','op-pay',7,'PAY','2026-12-12T09:00:00.000Z','2026-12-12',50000,'acc-bilal',0)",
    );
    raw.execute(
      "INSERT INTO cash_movements VALUES ('cm-pay','tx-pay',-50000,'PAY',NULL)",
    );
    raw.execute(
      "INSERT INTO account_movements VALUES ('am-pay','tx-pay','acc-bilal',50000,'PAY',NULL)",
    );
  } finally {
    raw.close();
  }
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('smart_khata_mig_v3_');
  });

  tearDown(() async {
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  });

  test(
    'v2 -> v3 pre-migration backup triggers cleanly, preserves all rows with paid_paisa backfill, and matches fresh v3 sqlite_master',
    () async {
      final dbFile = File(p.join(dir.path, 'smart_khata.sqlite'));
      final seed = _createRealisticV2Database(dbFile);
      final beforeHash = sha256.convert(await dbFile.readAsBytes()).toString();

      final snapshotZip = await BackupService.ensurePreMigrationBackup(dbFile);
      expect(snapshotZip, isNotNull);
      expect(p.basename(snapshotZip!.path), startsWith('pre-v3-migration-'));
      expect(sha256.convert(await dbFile.readAsBytes()).toString(), beforeHash);

      final decoded = ZipDecoder().decodeBytes(await snapshotZip.readAsBytes());
      final manifest =
          jsonDecode(utf8.decode(decoded.find('manifest.json')!.content))
              as Map<String, dynamic>;
      expect(manifest['schemaVersion'], 2);

      // Open via ShopDatabase (schemaVersion 3) -> runs _migrateV2ToV3().
      final db = ShopDatabase.testing(NativeDatabase(dbFile));
      try {
        expect(await db.isOpen(), isTrue);
        expect(await db.cash(), seed.cash);
        expect(await db.stock(), seed.stock);
        expect(await db.netAccountBalance(), 0);
        expect((await db.report()).profit, seed.profit);
        final rows = await db.history();
        expect(rows.length, seed.txCount);

        for (final row in rows) {
          expect(row.readNullable<String>('account_id'), isNull);
          expect(row.read<int>('account_opening_paisa'), 0);
          final type = row.read<String>('type');
          final total = row.read<int>('total_paisa');
          final paid = row.read<int>('paid_paisa');
          if (const {
            'SALE',
            'PURCHASE',
            'SALE_RETURN',
            'PURCHASE_RETURN',
          }.contains(type)) {
            expect(paid, total, reason: '$type must backfill paid_paisa=total');
          } else {
            expect(paid, 0, reason: '$type must backfill paid_paisa=0');
          }
        }
        await db.verifyLedger();

        // Calling ensurePreMigrationBackup on v3 returns null (no-op).
        expect(await BackupService.ensurePreMigrationBackup(dbFile), isNull);
      } finally {
        await db.close();
      }

      // Compare sqlite_master byte-for-byte against fresh v3 DB.
      final freshFile = File(p.join(dir.path, 'fresh_v3.sqlite'));
      final freshDb = ShopDatabase.testing(NativeDatabase(freshFile));
      await freshDb.isOpen();
      await freshDb.close();

      await BackupService.validateDatabase(dbFile, expectedSchemaVersion: 3);
      final migRaw = sql.sqlite3.open(dbFile.path, mode: sql.OpenMode.readOnly);
      final freshRaw = sql.sqlite3.open(
        freshFile.path,
        mode: sql.OpenMode.readOnly,
      );
      try {
        const masterSql =
            'SELECT type,name,tbl_name,sql FROM sqlite_master WHERE sql IS NOT NULL ORDER BY type,name';
        expect(
          jsonEncode(
            migRaw.select(masterSql).map((r) => r.values.toList()).toList(),
          ),
          jsonEncode(
            freshRaw.select(masterSql).map((r) => r.values.toList()).toList(),
          ),
        );
      } finally {
        migRaw.close();
        freshRaw.close();
      }
    },
  );

  test(
    'v1 -> v2 -> v3 and v2 -> v3 backup restores upgrade cleanly in staging',
    () async {
      // 1. v1 -> v2 -> v3 chained restore
      final v1File = File(p.join(dir.path, 'legacy_v1.sqlite'));
      final v1Seed = _createRealisticV1Database(v1File);
      final v1Zip = (await BackupService.ensurePreMigrationBackup(v1File))!;

      final target1 = File(p.join(dir.path, 'target1.sqlite'));
      final db1 = ShopDatabase.testing(NativeDatabase(target1));
      await db1.isOpen();
      final svc1 = BackupService(db1, target1);
      final preview1 = await svc1.inspect(v1Zip);
      expect(preview1.business, 'Legacy V1 Shop');
      expect(preview1.cash, v1Seed.cash);
      expect(preview1.stock, v1Seed.stock);
      expect(preview1.entries, v1Seed.txCount);
      await svc1.restore(preview1, (_) async => true);
      await db1.close();

      final reopened1 = ShopDatabase.testing(NativeDatabase(target1));
      try {
        expect(await reopened1.cash(), v1Seed.cash);
        expect(await reopened1.stock(), v1Seed.stock);
        expect(await reopened1.netAccountBalance(), 0);
        await reopened1.verifyLedger();
      } finally {
        await reopened1.close();
      }

      // 2. v2 -> v3 restore
      final v2File = File(p.join(dir.path, 'legacy_v2.sqlite'));
      final v2Seed = _createRealisticV2Database(v2File);
      final v2Zip = (await BackupService.ensurePreMigrationBackup(v2File))!;

      final target2 = File(p.join(dir.path, 'target2.sqlite'));
      final db2 = ShopDatabase.testing(NativeDatabase(target2));
      await db2.isOpen();
      final svc2 = BackupService(db2, target2);
      final preview2 = await svc2.inspect(v2Zip);
      expect(preview2.business, 'Raza Mobiles');
      expect(preview2.cash, v2Seed.cash);
      expect(preview2.stock, v2Seed.stock);
      expect(preview2.entries, v2Seed.txCount);
      await svc2.restore(preview2, (_) async => true);
      await db2.close();

      final reopened2 = ShopDatabase.testing(NativeDatabase(target2));
      try {
        expect(await reopened2.cash(), v2Seed.cash);
        expect(await reopened2.stock(), v2Seed.stock);
        expect(await reopened2.netAccountBalance(), 0);
        await reopened2.verifyLedger();
      } finally {
        await reopened2.close();
      }
    },
  );

  test(
    'v3 backup round-trips accounts, account_movements, ACCOUNT_OPENING, RECEIVE, PAY, and udhaar trades',
    () async {
      final srcFile = File(p.join(dir.path, 'src_v3.sqlite'));
      await _seedSampleV3AccountRows(srcFile);

      final srcDb = ShopDatabase.testing(NativeDatabase(srcFile));
      await srcDb.verifyLedger();
      final expectedCash = await srcDb.cash();
      final expectedStock = await srcDb.stock();
      final expectedAccountsNet = await srcDb.netAccountBalance();
      final expectedProfit = (await srcDb.report()).profit;
      // Ali: +50000 (open) + 120000 (sale) - 100000 (receive) = +70000
      // Bilal: -30000 (open) - 100000 (purchase) + 50000 (pay) = -80000
      // Net: -10000
      expect(expectedAccountsNet, -10000);
      expect(expectedProfit, 100000);

      final srcSvc = BackupService(srcDb, srcFile);
      final artifact = await srcSvc.createBackup();
      final archive = ZipDecoder().decodeBytes(
        await artifact.file.readAsBytes(),
      );
      final manifest =
          jsonDecode(utf8.decode(archive.find('manifest.json')!.content))
              as Map<String, dynamic>;
      expect(manifest['schemaVersion'], 3);
      await srcDb.close();

      // Restore into a fresh v3 DB.
      final cloneFile = File(p.join(dir.path, 'clone_v3.sqlite'));
      final cloneDb = ShopDatabase.testing(NativeDatabase(cloneFile));
      await cloneDb.isOpen();
      final cloneSvc = BackupService(cloneDb, cloneFile);
      final preview = await cloneSvc.inspect(artifact.file);
      expect(preview.business, 'Al-Madina Mobiles');
      expect(preview.cash, expectedCash);
      expect(preview.stock, expectedStock);
      expect(preview.entries, 7);
      await cloneSvc.restore(preview, (_) async => true);
      await cloneDb.close();

      final verified = ShopDatabase.testing(NativeDatabase(cloneFile));
      try {
        expect(await verified.cash(), expectedCash);
        expect(await verified.stock(), expectedStock);
        expect(await verified.netAccountBalance(), expectedAccountsNet);
        expect((await verified.report()).profit, expectedProfit);
        await verified.verifyLedger();
      } finally {
        await verified.close();
      }
    },
  );

  test(
    'validateDatabase rejects tampered v3 account invariants and failed pre-migration backup leaves live v2 DB untouched',
    () async {
      final dbFile = File(p.join(dir.path, 'tamper_v3.sqlite'));
      await _seedSampleV3AccountRows(dbFile);

      // Tamper: set sales_paisa on RECEIVE transaction.
      final raw = sql.sqlite3.open(dbFile.path);
      try {
        raw.execute(
          "UPDATE transactions SET sales_paisa=100 WHERE id='tx-rcv'",
        );
      } finally {
        raw.close();
      }
      await expectLater(
        BackupService.validateDatabase(dbFile, expectedSchemaVersion: 3),
        throwsFormatException,
      );

      // Pre-migration backup failure leaves v2 file byte-identical.
      final v2File = File(p.join(dir.path, 'untouched_v2.sqlite'));
      _createRealisticV2Database(v2File);
      final hashBefore = sha256.convert(await v2File.readAsBytes()).toString();
      await expectLater(
        BackupService.ensurePreMigrationBackup(
          v2File,
          onBeforeWrite: () => throw const FileSystemException('disk full'),
        ),
        throwsStateError,
      );
      expect(sha256.convert(await v2File.readAsBytes()).toString(), hashBefore);
    },
  );
}
