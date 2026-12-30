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
import 'package:smart_khata_app/data/trade.dart';

/// Deterministic realistic v1 database seed (33 products + all v1 entry types).
class _V1FixtureSummary {
  const _V1FixtureSummary({
    required this.expectedCash,
    required this.expectedStock,
    required this.expectedTxCount,
    required this.expectedProfit,
    required this.expectedSales,
    required this.expectedBalances,
    required this.productIds,
  });

  final int expectedCash;
  final int expectedStock;
  final int expectedTxCount;
  final int expectedProfit;
  final int expectedSales;
  final Map<String, ({int qty, int value})> expectedBalances;
  final List<String> productIds;
}

_V1FixtureSummary _createRealisticV1Database(File file) {
  final raw = sql.sqlite3.open(file.path);
  try {
    raw.execute('PRAGMA foreign_keys = ON');
    for (final stmt in ShopDatabase.schemaStatementsV1) {
      raw.execute(stmt);
    }

    // 1. Seed 33 realistic shop products (30 active, 3 archived).
    final productIds = <String>[];
    final qtyMap = <String, int>{};
    final valMap = <String, int>{};
    for (var i = 1; i <= 33; i++) {
      final id = 'prod-${i.toString().padLeft(2, '0')}';
      productIds.add(id);
      qtyMap[id] = 0;
      valMap[id] = 0;
      final name = 'Accessory Item $i';
      final active = i <= 30 ? 1 : 0;
      final category = i % 3 == 0
          ? 'Cables'
          : i % 3 == 1
          ? 'Chargers'
          : 'Audio';
      raw.execute('INSERT INTO products VALUES (?,?,?,?,?,?,?,?,?)', [
        id,
        name,
        normalize(name),
        'SKU${i.toString().padLeft(3, '0')}',
        category,
        (i * 15000) + 10000,
        i % 4 == 0 ? 5 : null,
        active,
        '2026-12-01T05:00:00.000Z',
      ]);
    }

    var seq = 0;
    var cash = 0;
    var salesTotal = 0;
    var cogsTotal = 0;
    var otherIncomeTotal = 0;
    var expenseTotal = 0;
    var stockLossTotal = 0;
    var cashAdjTotal = 0;

    void addStockBalance(String pid, int dq, int dv) {
      qtyMap[pid] = qtyMap[pid]! + dq;
      valMap[pid] = valMap[pid]! + dv;
      raw.execute(
        'INSERT INTO product_balances VALUES (?,?,?) '
        'ON CONFLICT(product_id) DO UPDATE SET quantity=excluded.quantity, value_paisa=excluded.value_paisa',
        [pid, qtyMap[pid], valMap[pid]],
      );
    }

    // Seq 1: OPENING with cash + opening stock across first 5 products.
    seq++;
    const openingCash = 10000000; // PKR 100,000
    var openingCapital = openingCash;
    final openingSpecs = [
      (productIds[0], 10, 40000),
      (productIds[1], 8, 55000),
      (productIds[2], 15, 20000),
      (productIds[3], 6, 80000),
      (productIds[4], 12, 30000),
    ];
    for (final s in openingSpecs) {
      openingCapital += s.$2 * s.$3;
    }
    raw.execute(
      "INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa) "
      "VALUES ('tx-open','op-open',?,'OPENING','2026-12-01T05:05:00.000Z','2026-12-01',?)",
      [seq, openingCapital],
    );
    raw.execute(
      "INSERT INTO cash_movements VALUES ('cm-open','tx-open',?,'OPENING',NULL)",
      [openingCash],
    );
    cash += openingCash;
    for (var i = 0; i < openingSpecs.length; i++) {
      final (pid, qty, cost) = openingSpecs[i];
      final val = qty * cost;
      final lid = 'line-open-$i';
      raw.execute('INSERT INTO transaction_lines VALUES (?,?,?,?,?,0,0,?)', [
        lid,
        'tx-open',
        pid,
        qty,
        cost,
        val,
      ]);
      raw.execute('INSERT INTO stock_movements VALUES (?,?,?,?,?,?)', [
        'sm-open-$i',
        'tx-open',
        pid,
        lid,
        qty,
        val,
      ]);
      addStockBalance(pid, qty, val);
    }
    raw.execute(
      "INSERT INTO settings VALUES (1,'Al-Fajar Mobiles','PKR','Asia/Karachi',1,?,NULL)",
      [openingCapital],
    );

    // Seq 2: Multi-line PURCHASE with freight across 3 products.
    seq++;
    const freight = 3500;
    final pSpecs = [
      (productIds[0], 5, 42000),
      (productIds[5], 10, 60000),
      (productIds[6], 4, 95000),
    ];
    final pAmounts = [for (final s in pSpecs) s.$2 * s.$3];
    final pFreight = allocateFreight(pAmounts, freight);
    final pTotal = pAmounts.fold(freight, (a, b) => a + b);
    raw.execute(
      "INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,note,invoice_reference) "
      "VALUES ('tx-buy-1','op-buy-1',?,'PURCHASE','2026-12-02T06:00:00.000Z','2026-12-02',?,'Supplier batch','INV-101')",
      [seq, pTotal],
    );
    for (var i = 0; i < pSpecs.length; i++) {
      final (pid, qty, price) = pSpecs[i];
      final cost = pAmounts[i] + pFreight[i];
      final lid = 'line-buy-1-$i';
      raw.execute('INSERT INTO transaction_lines VALUES (?,?,?,?,?,?,0,?)', [
        lid,
        'tx-buy-1',
        pid,
        qty,
        price,
        pFreight[i],
        cost,
      ]);
      raw.execute('INSERT INTO stock_movements VALUES (?,?,?,?,?,?)', [
        'sm-buy-1-$i',
        'tx-buy-1',
        pid,
        lid,
        qty,
        cost,
      ]);
      addStockBalance(pid, qty, cost);
    }
    raw.execute(
      "INSERT INTO cash_movements VALUES ('cm-buy-1','tx-buy-1',?,'PURCHASE',NULL)",
      [-pTotal],
    );
    cash -= pTotal;

    // Seq 3: Multi-line SALE across 2 products.
    seq++;
    final sSpecs = [(productIds[0], 4, 70000), (productIds[5], 3, 90000)];
    final sCosts = [
      for (final s in sSpecs) stockCost(valMap[s.$1]!, qtyMap[s.$1]!, s.$2),
    ];
    final sTotal = sSpecs.fold(0, (a, s) => a + s.$2 * s.$3);
    final sCogs = sCosts.fold(0, (a, b) => a + b);
    raw.execute(
      "INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,note,sales_paisa,cogs_paisa) "
      "VALUES ('tx-sale-1','op-sale-1',?,'SALE','2026-12-03T07:00:00.000Z','2026-12-03',?,'Walk-in customer',?,?)",
      [seq, sTotal, sTotal, sCogs],
    );
    for (var i = 0; i < sSpecs.length; i++) {
      final (pid, qty, price) = sSpecs[i];
      final lid = 'line-sale-1-$i';
      raw.execute('INSERT INTO transaction_lines VALUES (?,?,?,?,?,0,?,?)', [
        lid,
        'tx-sale-1',
        pid,
        qty,
        price,
        qty * price,
        sCosts[i],
      ]);
      raw.execute('INSERT INTO stock_movements VALUES (?,?,?,?,?,?)', [
        'sm-sale-1-$i',
        'tx-sale-1',
        pid,
        lid,
        -qty,
        -sCosts[i],
      ]);
      addStockBalance(pid, -qty, -sCosts[i]);
    }
    raw.execute(
      "INSERT INTO cash_movements VALUES ('cm-sale-1','tx-sale-1',?,'SALE',NULL)",
      [sTotal],
    );
    cash += sTotal;
    salesTotal += sTotal;
    cogsTotal += sCogs;

    // Seq 4: EXPENSE
    seq++;
    const expAmt = 25000;
    raw.execute(
      "INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,note,expense_paisa) "
      "VALUES ('tx-exp-1','op-exp-1',?,'EXPENSE','2026-12-04T08:00:00.000Z','2026-12-04',?,'Tea & snacks',?)",
      [seq, expAmt, expAmt],
    );
    raw.execute(
      "INSERT INTO cash_movements VALUES ('cm-exp-1','tx-exp-1',?,'Shop','Tea & snacks')",
      [-expAmt],
    );
    cash -= expAmt;
    expenseTotal += expAmt;

    // Seq 5: Cash INVESTMENT
    seq++;
    const invAmt = 500000;
    raw.execute(
      "INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,note,investment_paisa) "
      "VALUES ('tx-inv-cash','op-inv-cash',?,'INVESTMENT','2026-12-04T09:00:00.000Z','2026-12-04',?,'Owner capital',?)",
      [seq, invAmt, invAmt],
    );
    raw.execute(
      "INSERT INTO cash_movements VALUES ('cm-inv-cash','tx-inv-cash',?,'Capital','Owner capital')",
      [invAmt],
    );
    cash += invAmt;

    // Seq 6: WITHDRAWAL
    seq++;
    const wdAmt = 100000;
    raw.execute(
      "INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,note,withdrawal_paisa) "
      "VALUES ('tx-wd-1','op-wd-1',?,'WITHDRAWAL','2026-12-04T10:00:00.000Z','2026-12-04',?,'Home expenses',?)",
      [seq, wdAmt, wdAmt],
    );
    raw.execute(
      "INSERT INTO cash_movements VALUES ('cm-wd-1','tx-wd-1',?,'Owner','Home expenses')",
      [-wdAmt],
    );
    cash -= wdAmt;

    // Seq 7: INCOME
    seq++;
    const incAmt = 40000;
    raw.execute(
      "INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,note,other_income_paisa) "
      "VALUES ('tx-inc-1','op-inc-1',?,'INCOME','2026-12-05T08:00:00.000Z','2026-12-05',?,'Repair fee',?)",
      [seq, incAmt, incAmt],
    );
    raw.execute(
      "INSERT INTO cash_movements VALUES ('cm-inc-1','tx-inc-1',?,'Service','Repair fee')",
      [incAmt],
    );
    cash += incAmt;
    otherIncomeTotal += incAmt;

    // Seq 8: Existing stock added (stock-only INVESTMENT)
    seq++;
    const exQty = 4;
    const exUnit = 25000;
    const exVal = exQty * exUnit;
    raw.execute(
      "INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,note,investment_paisa) "
      "VALUES ('tx-inv-stock','op-inv-stock',?,'INVESTMENT','2026-12-05T09:00:00.000Z','2026-12-05',?,'Shelf stock',?)",
      [seq, exVal, exVal],
    );
    raw.execute('INSERT INTO transaction_lines VALUES (?,?,?,?,?,0,0,?)', [
      'line-inv-stock',
      'tx-inv-stock',
      productIds[7],
      exQty,
      exUnit,
      exVal,
    ]);
    raw.execute('INSERT INTO stock_movements VALUES (?,?,?,?,?,?)', [
      'sm-inv-stock',
      'tx-inv-stock',
      productIds[7],
      'line-inv-stock',
      exQty,
      exVal,
    ]);
    addStockBalance(productIds[7], exQty, exVal);

    // Seq 9: STOCK_LOSS
    seq++;
    final lossCost = stockCost(
      valMap[productIds[1]]!,
      qtyMap[productIds[1]]!,
      1,
    );
    raw.execute(
      "INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,note,stock_loss_paisa) "
      "VALUES ('tx-loss-1','op-loss-1',?,'STOCK_LOSS','2026-12-06T08:00:00.000Z','2026-12-06',?,'Broken piece',?)",
      [seq, lossCost, lossCost],
    );
    raw.execute('INSERT INTO transaction_lines VALUES (?,?,?,?,0,0,0,?)', [
      'line-loss-1',
      'tx-loss-1',
      productIds[1],
      1,
      lossCost,
    ]);
    raw.execute('INSERT INTO stock_movements VALUES (?,?,?,?,?,?)', [
      'sm-loss-1',
      'tx-loss-1',
      productIds[1],
      'line-loss-1',
      -1,
      -lossCost,
    ]);
    addStockBalance(productIds[1], -1, -lossCost);
    stockLossTotal += lossCost;

    // Seq 10: CASH_ADJUSTMENT (-1,500 paisa short)
    seq++;
    const adjDelta = -1500;
    raw.execute(
      "INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,note,cash_adjustment_paisa) "
      "VALUES ('tx-adj-1','op-adj-1',?,'CASH_ADJUSTMENT','2026-12-06T09:00:00.000Z','2026-12-06',?,'Drawer count',?)",
      [seq, adjDelta.abs(), adjDelta],
    );
    raw.execute(
      "INSERT INTO cash_movements VALUES ('cm-adj-1','tx-adj-1',?,'Adjustment','Drawer count')",
      [adjDelta],
    );
    cash += adjDelta;
    cashAdjTotal += adjDelta;

    // Seq 11 + 12: SALE followed by v1 REVERSAL
    seq++;
    final s2Cost = stockCost(valMap[productIds[2]]!, qtyMap[productIds[2]]!, 2);
    const s2Rev = 2 * 35000;
    raw.execute(
      "INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,note,sales_paisa,cogs_paisa) "
      "VALUES ('tx-sale-2','op-sale-2',?,'SALE','2026-12-07T08:00:00.000Z','2026-12-07',?,'Mistake',?,?)",
      [seq, s2Rev, s2Rev, s2Cost],
    );
    raw.execute('INSERT INTO transaction_lines VALUES (?,?,?,?,?,0,?,?)', [
      'line-sale-2',
      'tx-sale-2',
      productIds[2],
      2,
      35000,
      s2Rev,
      s2Cost,
    ]);
    raw.execute('INSERT INTO stock_movements VALUES (?,?,?,?,?,?)', [
      'sm-sale-2',
      'tx-sale-2',
      productIds[2],
      'line-sale-2',
      -2,
      -s2Cost,
    ]);
    addStockBalance(productIds[2], -2, -s2Cost);
    raw.execute(
      "INSERT INTO cash_movements VALUES ('cm-sale-2','tx-sale-2',?,'SALE',NULL)",
      [s2Rev],
    );
    cash += s2Rev;

    seq++;
    raw.execute(
      "INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,note,reverses_id,reversal_reason,sales_paisa,cogs_paisa) "
      "VALUES ('tx-rev-1','op-rev-1',?,'REVERSAL','2026-12-07T08:05:00.000Z','2026-12-07',?,'Wrong qty','tx-sale-2','Wrong qty',?,?)",
      [seq, s2Rev, -s2Rev, -s2Cost],
    );
    raw.execute('INSERT INTO stock_movements VALUES (?,?,?,?,?,?)', [
      'sm-rev-1',
      'tx-rev-1',
      productIds[2],
      'line-sale-2',
      2,
      s2Cost,
    ]);
    addStockBalance(productIds[2], 2, s2Cost);
    raw.execute(
      "INSERT INTO cash_movements VALUES ('cm-rev-1','tx-rev-1',?,'SALE','Wrong qty')",
      [-s2Rev],
    );
    cash -= s2Rev;

    raw.execute('PRAGMA user_version = 1');

    final totalStock = valMap.values.fold(0, (a, b) => a + b);
    final profit =
        salesTotal -
        cogsTotal +
        otherIncomeTotal -
        expenseTotal -
        stockLossTotal +
        cashAdjTotal;
    return _V1FixtureSummary(
      expectedCash: cash,
      expectedStock: totalStock,
      expectedTxCount: seq,
      expectedProfit: profit,
      expectedSales: salesTotal,
      expectedBalances: {
        for (final id in productIds) id: (qty: qtyMap[id]!, value: valMap[id]!),
      },
      productIds: productIds,
    );
  } finally {
    raw.close();
  }
}

void main() {
  late Directory dir;
  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    dir = await Directory.systemTemp.createTemp('khata-mig-v1-v2-');
  });
  tearDown(() async {
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  });

  test(
    'v1 -> v2 migration creates verified pre-migration snapshot, preserves every paisa across 33 products, matches fresh v2 sqlite_master byte-for-byte, and enforces dormant IMEI constraints',
    () async {
      final dbFile = File(p.join(dir.path, 'smart_khata.sqlite'));
      final fixture = _createRealisticV1Database(dbFile);
      final v1HashBeforeBackup = sha256
          .convert(await dbFile.readAsBytes())
          .toString();

      // 1. Pre-migration safety backup snapshot runs cleanly without altering live v1 bytes.
      final snapshotZip = await BackupService.ensurePreMigrationBackup(dbFile);
      expect(snapshotZip, isNotNull);
      expect(await snapshotZip!.exists(), isTrue);
      expect(p.basename(snapshotZip.path), startsWith('pre-v3-migration-'));
      expect(
        snapshotZip.parent.path,
        p.join(dir.path, 'smart_khata.sqlite.backups'),
      );
      expect(
        sha256.convert(await dbFile.readAsBytes()).toString(),
        v1HashBeforeBackup,
      );

      // Verify snapshot archive contains valid schemaVersion 1 manifest and valid v1 SQLite.
      final decoded = ZipDecoder().decodeBytes(await snapshotZip.readAsBytes());
      final manifest =
          jsonDecode(utf8.decode(decoded.find('manifest.json')!.content))
              as Map<String, dynamic>;
      expect(manifest['schemaVersion'], 1);
      expect(manifest['formatVersion'], 1);
      final extractedV1 = File(p.join(dir.path, 'extracted_v1.sqlite'));
      await extractedV1.writeAsBytes(
        decoded.find('database.sqlite')!.content,
        flush: true,
      );
      await BackupService.validateDatabase(
        extractedV1,
        expectedSchemaVersion: 1,
      );

      // 2. Open via ShopDatabase (schemaVersion 2) -> triggers atomic 1 -> 2 upgrade.
      final db = ShopDatabase.testing(NativeDatabase(dbFile));
      try {
        expect(await db.isOpen(), isTrue);
        expect(await db.cash(), fixture.expectedCash);
        expect(await db.stock(), fixture.expectedStock);
        expect((await db.history()).length, fixture.expectedTxCount);
        final report = await db.report();
        expect(report.profit, fixture.expectedProfit);
        expect(report.amounts['sales_paisa'], fixture.expectedSales);
        expect((await db.totals()).profit, fixture.expectedProfit);

        final products = await db.products();
        expect(products.length, 33);
        for (final prod in products) {
          final id = prod.read<String>('id');
          expect(prod.read<String>('tracking_mode'), 'QUANTITY');
          expect(prod.read<int>('quantity'), fixture.expectedBalances[id]!.qty);
          expect(
            prod.read<int>('value_paisa'),
            fixture.expectedBalances[id]!.value,
          );
        }

        // Verify PRAGMA checks and verifyLedger().
        expect(
          (await db.customSelect('PRAGMA user_version').getSingle())
              .data
              .values
              .single,
          3,
        );
        expect(
          await db.customSelect('PRAGMA foreign_key_check').get(),
          isEmpty,
        );
        final integrity = await db.customSelect('PRAGMA integrity_check').get();
        expect(integrity.every((r) => r.data.values.single == 'ok'), isTrue);
        await db.verifyLedger();

        // Calling ensurePreMigrationBackup again on v3 returns null (no-op).
        expect(await BackupService.ensurePreMigrationBackup(dbFile), isNull);

        // 3. Compare sqlite_master byte-for-byte against a freshly created v3 DB.
        final freshFile = File(p.join(dir.path, 'fresh_v2.sqlite'));
        final freshDb = ShopDatabase.testing(NativeDatabase(freshFile));
        await freshDb.isOpen();
        await freshDb.close();
        await db.close();

        await BackupService.validateDatabase(dbFile, expectedSchemaVersion: 3);
        final migratedRaw = sql.sqlite3.open(
          dbFile.path,
          mode: sql.OpenMode.readOnly,
        );
        final freshRaw = sql.sqlite3.open(
          freshFile.path,
          mode: sql.OpenMode.readOnly,
        );
        try {
          const masterQuery =
              'SELECT type,name,tbl_name,sql FROM sqlite_master WHERE sql IS NOT NULL ORDER BY type,name';
          expect(
            jsonEncode(
              migratedRaw
                  .select(masterQuery)
                  .map((r) => r.values.toList())
                  .toList(),
            ),
            jsonEncode(
              freshRaw
                  .select(masterQuery)
                  .map((r) => r.values.toList())
                  .toList(),
            ),
          );
        } finally {
          migratedRaw.close();
          freshRaw.close();
        }
      } finally {
        await db.close();
      }

      // 4. Verify dormant imei_units partial unique indexes & buyback lifecycle.
      final imeiDb = ShopDatabase.testing(NativeDatabase(dbFile));
      try {
        final phoneProd = fixture.productIds.last;
        const imei1 = '356938035643809';
        const imei2 = '356938035643817';
        await imeiDb.customStatement(
          "INSERT INTO imei_units (id,product_id,imei1,imei2,cost_paisa,condition,pta_status,status,purchase_tx_id,sale_tx_id,notes,created_at_utc) "
          "VALUES ('u1',?,?,?,8200000,'BOX_PACK',NULL,'IN_STOCK','tx-buy-1',NULL,NULL,'2026-12-10T00:00:00Z')",
          [phoneProd, imei1, imei2],
        );

        // Duplicate active IN_STOCK imei1 rejected by partial unique index imei_active_1.
        await expectLater(
          imeiDb.customStatement(
            "INSERT INTO imei_units (id,product_id,imei1,imei2,cost_paisa,condition,pta_status,status,purchase_tx_id,sale_tx_id,notes,created_at_utc) "
            "VALUES ('u2',?,?,NULL,8200000,'BOX_PACK',NULL,'IN_STOCK','tx-buy-1',NULL,NULL,'2026-12-10T00:00:00Z')",
            [phoneProd, imei1],
          ),
          throwsA(anything),
        );

        // Duplicate active IN_STOCK imei2 rejected by partial unique index imei_active_2.
        await expectLater(
          imeiDb.customStatement(
            "INSERT INTO imei_units (id,product_id,imei1,imei2,cost_paisa,condition,pta_status,status,purchase_tx_id,sale_tx_id,notes,created_at_utc) "
            "VALUES ('u2b',?,'356938035643825',?,8200000,'BOX_PACK',NULL,'IN_STOCK','tx-buy-1',NULL,NULL,'2026-12-10T00:00:00Z')",
            [phoneProd, imei2],
          ),
          throwsA(anything),
        );

        // BOX_PACK with non-null pta_status rejected by CHECK constraint.
        await expectLater(
          imeiDb.customStatement(
            "INSERT INTO imei_units (id,product_id,imei1,imei2,cost_paisa,condition,pta_status,status,purchase_tx_id,sale_tx_id,notes,created_at_utc) "
            "VALUES ('u3',?,'356938035643833',NULL,8200000,'BOX_PACK','PTA','IN_STOCK','tx-buy-1',NULL,NULL,'2026-12-10T00:00:00Z')",
            [phoneProd],
          ),
          throwsA(anything),
        );

        // Transition u1 -> SOLD, then buyback same IMEI as USED PTA IN_STOCK succeeds!
        await imeiDb.customStatement(
          "UPDATE imei_units SET status='SOLD', sale_tx_id='tx-sale-1' WHERE id='u1'",
        );
        await imeiDb.customStatement(
          "INSERT INTO imei_units (id,product_id,imei1,imei2,cost_paisa,condition,pta_status,status,purchase_tx_id,sale_tx_id,notes,created_at_utc) "
          "VALUES ('u4',?,?,?,6500000,'USED','PTA','IN_STOCK','tx-buy-1',NULL,'Buyback','2026-12-12T00:00:00Z')",
          [phoneProd, imei1, imei2],
        );
        final rows = await imeiDb
            .customSelect(
              'SELECT id, status, condition, pta_status FROM imei_units ORDER BY id',
            )
            .get();
        expect(rows.length, 2);
        expect(rows[0].read<String>('status'), 'SOLD');
        expect(rows[1].read<String>('status'), 'IN_STOCK');
        expect(rows[1].read<String>('condition'), 'USED');
        expect(rows[1].read<String>('pta_status'), 'PTA');
      } finally {
        await imeiDb.close();
      }
    },
  );

  test(
    'pre-migration backup failure throws StateError and leaves live v1 database byte-for-byte untouched',
    () async {
      final dbFile = File(p.join(dir.path, 'protected_v1.sqlite'));
      _createRealisticV1Database(dbFile);
      final originalBytes = await dbFile.readAsBytes();
      final originalHash = sha256.convert(originalBytes).toString();

      await expectLater(
        BackupService.ensurePreMigrationBackup(
          dbFile,
          onBeforeWrite: () async {
            throw const FileSystemException('Simulated disk full');
          },
        ),
        throwsA(isA<StateError>()),
      );

      final afterBytes = await dbFile.readAsBytes();
      expect(sha256.convert(afterBytes).toString(), originalHash);
      expect(afterBytes.length, originalBytes.length);
      await BackupService.validateDatabase(dbFile, expectedSchemaVersion: 1);

      // Verify no broken .zip snapshot was left behind.
      final backupDir = Directory(
        p.join(dir.path, 'protected_v1.sqlite.backups'),
      );
      if (await backupDir.exists()) {
        final zips = backupDir
            .listSync()
            .where((e) => e.path.endsWith('.zip'))
            .toList();
        expect(zips, isEmpty);
      }
    },
  );

  test(
    'corrupt v1 database fails pre-migration verification and aborts without altering a single byte',
    () async {
      final dbFile = File(p.join(dir.path, 'bad_v1.sqlite'));
      _createRealisticV1Database(dbFile);
      // Break ledger reconciliation on the v1 file before pre-migration backup.
      final raw = sql.sqlite3.open(dbFile.path);
      raw.execute(
        'UPDATE cash_movements SET signed_amount_paisa = signed_amount_paisa + 1 WHERE id=\'cm-open\'',
      );
      raw.close();

      final originalHash = sha256
          .convert(await dbFile.readAsBytes())
          .toString();

      await expectLater(
        BackupService.ensurePreMigrationBackup(dbFile),
        throwsA(isA<StateError>()),
      );

      expect(
        sha256.convert(await dbFile.readAsBytes()).toString(),
        originalHash,
      );
    },
  );

  test(
    'restoring a v1 ZIP backup into v2 upgrades cleanly and v2 ZIP backup round-trips identically',
    () async {
      // Build v1 DB and capture its verified v1 ZIP backup.
      final v1File = File(p.join(dir.path, 'legacy_v1.sqlite'));
      final fixture = _createRealisticV1Database(v1File);
      final v1Zip = (await BackupService.ensurePreMigrationBackup(v1File))!;

      // Create a fresh v2 shop and restore the v1 ZIP into it.
      final liveFile = File(p.join(dir.path, 'live_v2.sqlite'));
      final liveDb = ShopDatabase.testing(NativeDatabase(liveFile));
      await liveDb.isOpen();
      final service = BackupService(liveDb, liveFile);

      final preview = await service.inspect(v1Zip);
      expect(preview.business, 'Al-Fajar Mobiles');
      expect(preview.cash, fixture.expectedCash);
      expect(preview.stock, fixture.expectedStock);
      expect(preview.entries, fixture.expectedTxCount);

      final safety = await service.restore(preview, (_) async => true);
      expect(safety, isNotNull);
      expect(await safety!.exists(), isTrue);
      await liveDb.close();

      // Reopen restored v2 DB and verify all balances & perform a Phase B sale return.
      final reopened = ShopDatabase.testing(NativeDatabase(liveFile));
      try {
        expect(await reopened.cash(), fixture.expectedCash);
        expect(await reopened.stock(), fixture.expectedStock);
        expect((await reopened.products()).length, 33);
        await reopened.verifyLedger();

        // Post a Phase B SALE_RETURN against migrated tx-sale-1 and export a v2 ZIP.
        final saleLines = await reopened.transactionLines('tx-sale-1');
        final firstLine = saleLines.first;
        await reopened.postSaleReturn(
          operationId: 'sr-after-mig',
          originalSaleId: 'tx-sale-1',
          lines: [
            SaleReturnLineInput(
              originalLineId: firstLine.read<String>('id'),
              quantity: 1,
            ),
          ],
          reason: 'Customer changed mind',
        );
        final expectedCashAfterReturn = await reopened.cash();
        final expectedStockAfterReturn = await reopened.stock();
        final expectedCountAfterReturn = (await reopened.history()).length;

        final v2Service = BackupService(reopened, liveFile);
        final v2Artifact = await v2Service.createBackup();

        // Confirm v2 archive manifest says schemaVersion: 2.
        final v2Archive = ZipDecoder().decodeBytes(
          await v2Artifact.file.readAsBytes(),
        );
        final v2Manifest =
            jsonDecode(utf8.decode(v2Archive.find('manifest.json')!.content))
                as Map<String, dynamic>;
        expect(v2Manifest['schemaVersion'], 3);

        // Restore v2 archive into a brand-new v2 shop and verify round-trip.
        final cloneFile = File(p.join(dir.path, 'clone_v2.sqlite'));
        final cloneDb = ShopDatabase.testing(NativeDatabase(cloneFile));
        await cloneDb.isOpen();
        final cloneService = BackupService(cloneDb, cloneFile);
        final v2Preview = await cloneService.inspect(v2Artifact.file);
        expect(v2Preview.cash, expectedCashAfterReturn);
        expect(v2Preview.stock, expectedStockAfterReturn);
        expect(v2Preview.entries, expectedCountAfterReturn);
        await cloneService.restore(v2Preview, (_) async => true);
        await cloneDb.close();

        final verifiedClone = ShopDatabase.testing(NativeDatabase(cloneFile));
        try {
          expect(await verifiedClone.cash(), expectedCashAfterReturn);
          expect(await verifiedClone.stock(), expectedStockAfterReturn);
          expect(
            (await verifiedClone.history()).length,
            expectedCountAfterReturn,
          );
          await verifiedClone.verifyLedger();
        } finally {
          await verifiedClone.close();
        }
      } finally {
        await reopened.close();
      }
    },
  );

  test(
    'mid-migration failure rolls back DDL transactionally leaving v1 database intact and readable',
    () async {
      final dbFile = File(p.join(dir.path, 'rollback_v1.sqlite'));
      final fixture = _createRealisticV1Database(dbFile);
      // Cause verifyLedger() at the end of onUpgrade(1 -> 2) to fail after all DDL runs.
      final raw = sql.sqlite3.open(dbFile.path);
      raw.execute(
        'UPDATE settings SET opening_capital_paisa = opening_capital_paisa + 1 WHERE id=1',
      );
      raw.close();

      final failingDb = ShopDatabase.testing(NativeDatabase(dbFile));
      await expectLater(failingDb.isOpen(), throwsStateError);
      await failingDb.close();

      // Verify full transactional rollback: user_version is still 1, v1 schema intact, 33 products readable.
      final inspectRaw = sql.sqlite3.open(
        dbFile.path,
        mode: sql.OpenMode.readOnly,
      );
      try {
        expect(
          inspectRaw.select('PRAGMA user_version').single.values.single,
          1,
        );
        expect(
          inspectRaw.select(
            "SELECT name FROM sqlite_master WHERE type='table' AND name='imei_units'",
          ),
          isEmpty,
        );
        expect(
          inspectRaw.select('SELECT COUNT(*) AS n FROM products').single['n'],
          33,
        );
        expect(
          inspectRaw
              .select('SELECT COUNT(*) AS n FROM transactions')
              .single['n'],
          fixture.expectedTxCount,
        );
      } finally {
        inspectRaw.close();
      }
    },
  );

  test(
    'unopened v1 database migrates cleanly to v2 with pre-migration snapshot',
    () async {
      final dbFile = File(p.join(dir.path, 'unopened_v1.sqlite'));
      final raw = sql.sqlite3.open(dbFile.path);
      try {
        for (final stmt in ShopDatabase.schemaStatementsV1) {
          raw.execute(stmt);
        }
        raw.execute(
          "INSERT INTO products VALUES ('p1','Cable','cable','C1',NULL,10000,NULL,1,'2026-12-01T00:00:00Z')",
        );
        raw.execute('PRAGMA user_version = 1');
      } finally {
        raw.close();
      }

      final snap = await BackupService.ensurePreMigrationBackup(dbFile);
      expect(snap, isNotNull);

      final db = ShopDatabase.testing(NativeDatabase(dbFile));
      try {
        expect(await db.isOpen(), isFalse);
        final prods = await db.products();
        expect(prods.length, 1);
        expect(prods.single.read<String>('tracking_mode'), 'QUANTITY');
      } finally {
        await db.close();
      }
      await BackupService.validateDatabase(dbFile, expectedSchemaVersion: 3);
    },
  );
}
