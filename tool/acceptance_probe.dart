import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import 'package:smart_khata_app/app/app.dart';
import 'package:smart_khata_app/app/backup_page.dart';
import 'package:smart_khata_app/app/appearance.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/data/backup_service.dart';
import 'package:smart_khata_app/data/shop_database.dart';
import 'package:smart_khata_app/data/trade.dart';

class ProbeAppearance extends AppearanceStore {
  ThemeMode mode = ThemeMode.light;
  @override
  Future<ThemeMode> read() async => mode;
  @override
  Future<void> write(ThemeMode value) async {
    mode = value;
  }
}

void require(bool value, String message) {
  if (!value) throw StateError(message);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Never compile or run this entry point without the separate Android package.
  require(
    const bool.fromEnvironment('ACCEPTANCE_PROBE'),
    'Missing ACCEPTANCE_PROBE opt-in',
  );
  final applicationId = await const MethodChannel(
    'smart_khata/backup_documents',
  ).invokeMethod<String>('applicationId');
  require(
    applicationId == 'com.smartkhata.smart_khata_app.verification',
    'Acceptance probe requires the separate verification package',
  );
  require(kReleaseMode, 'Verification requires an optimized release build');
  runApp(
    MaterialApp(
      theme: khataLightTheme(),
      home: const Scaffold(
        body: Center(child: Text('Checking isolated verification records…')),
      ),
    ),
  );
  final directory = await getApplicationDocumentsDirectory();
  final result = File('${directory.path}/acceptance-result.json');
  final report = <String, Object?>{
    'startedAtUtc': DateTime.now().toUtc().toIso8601String(),
    'dartReleaseMode': kReleaseMode,
    'isolatedPackage': true,
  };
  ShopDatabase? sample, restored, performance;
  final suffix = DateTime.now().microsecondsSinceEpoch;
  try {
    sample = ShopDatabase(name: 'acceptance_small_$suffix');
    await sample.addProduct('USB Mouse', 'MOUSE', 'Accessories', 70000, 5);
    final product = (await sample.products()).single.read<String>('id');
    await sample.openShop('opening', 'Isolated acceptance', 5000000, []);
    await sample.postTrade(
      operationId: 'purchase',
      sale: false,
      lines: [TradeLine(product, 20, 50000)],
    );
    final sale = await sample.postTrade(
      operationId: 'sale',
      sale: true,
      lines: [TradeLine(product, 5, 70000)],
    );
    require(
      await sample.postTrade(
            operationId: 'sale',
            sale: true,
            lines: [TradeLine(product, 5, 70000)],
          ) ==
          sale,
      'Duplicate submission changed posting',
    );
    await sample.postCash(
      operationId: 'expense',
      kind: CashKind.expense,
      amount: 20000,
      category: 'Transport',
      reason: 'Acceptance fixture',
    );
    await sample.postCash(
      operationId: 'withdrawal',
      kind: CashKind.withdrawal,
      amount: 50000,
      category: 'Owner',
      reason: 'Acceptance fixture',
    );
    require(await sample.cash() == 4280000, 'Investment cycle cash');
    require(await sample.stock() == 750000, 'Investment cycle inventory');
    require((await sample.report()).profit == 80000, 'Investment cycle profit');
    await sample.verifyLedger();
    final before = (await sample.history()).length;
    for (final invalid in <Future<String> Function()>[
      () => sample!.postTrade(
        operationId: 'oversell',
        sale: true,
        lines: [TradeLine(product, 100, 70000)],
      ),
      () => sample!.postTrade(
        operationId: 'overspend',
        sale: false,
        lines: [TradeLine(product, 1000, 1000000)],
      ),
      () => sample!.postTrade(
        operationId: 'low-price',
        sale: true,
        lines: [TradeLine(product, 1, 0)],
      ),
    ]) {
      var rejected = false;
      try {
        await invalid();
      } catch (_) {
        rejected = true;
      }
      require(rejected, 'Invalid posting was accepted');
    }
    require(
      (await sample.history()).length == before,
      'Invalid posting left rows',
    );
    final backup = BackupService(
      sample,
      File('${directory.path}/acceptance_small_$suffix.sqlite'),
    );
    final artifact = await backup.createBackup();
    final preview = await backup.inspect(artifact.file);
    final restoreName = 'acceptance_restore_$suffix';
    restored = ShopDatabase(name: restoreName);
    await restored.isOpen();
    final replacement = BackupService(
      restored,
      File('${directory.path}/$restoreName.sqlite'),
    );
    await replacement.restore(preview, (_) async => true);
    restored = ShopDatabase(name: restoreName);
    require(
      await restored.cash() == 4280000 &&
          await restored.stock() == 750000 &&
          (await restored.report()).profit == 80000,
      'Fresh-database restore mismatch',
    );
    await restored.verifyLedger();
    final loss = await sample.postStockLoss(
      operationId: 'loss',
      productId: product,
      quantity: 1,
      reason: 'Acceptance fixture',
    );
    await sample.cancelLatest(
      operationId: 'undo-loss',
      originalId: loss,
      reason: 'Undo acceptance fixture',
    );
    require(await sample.stock() == 750000, 'Exact cost restoration failed');
    report['deviceFinancialChecks'] = {
      'passed': true,
      'cashPaisa': 4280000,
      'stockPaisa': 750000,
      'profitPaisa': 80000,
      'freshDatabaseBackupRestore': true,
      'invalidPostingsAtomic': true,
      'idempotentRetry': true,
      'exactLossReversal': true,
    };
    await sample.close();
    sample = null;
    await restored.close();
    restored = null;

    performance = ShopDatabase(name: 'acceptance_scale_$suffix');
    await performance.isOpen();
    final seeded = Stopwatch()..start();
    const uuid = Uuid();
    final ids = List.generate(2000, (_) => uuid.v4());
    final now = DateTime.now().toUtc().toIso8601String();
    final day = DateTime.now()
        .toUtc()
        .add(const Duration(hours: 5))
        .toIso8601String()
        .substring(0, 10);
    await performance.transaction(() async {
      for (var offset = 0; offset < 2000; offset += 100) {
        final args = <Object>[];
        for (var i = offset; i < offset + 100; i++) {
          final label = 'Accessory ${i.toString().padLeft(5, '0')}';
          args.addAll([
            ids[i],
            label,
            label.toLowerCase(),
            'P${i.toString().padLeft(5, '0')}',
            'Accessories',
            20000,
            5,
            1,
            now,
          ]);
        }
        await performance!.customStatement(
          'INSERT INTO products VALUES ${List.filled(100, '(?,?,?,?,?,?,?,?,?)').join(',')}',
          args,
        );
      }
    });
    await performance.openShop(
      'opening-scale',
      'Performance verification',
      5000000000,
      [for (final id in ids) OpeningLine(id, 100, 10000)],
    );
    // Representative one-line cash sales and purchases, with all source links
    // and projections populated. Only seeding bypasses commands; timed posts do not.
    final quantities = List.filled(2000, 100);
    await performance.transaction(() async {
      for (var offset = 0; offset < 19999; offset += 100) {
        final count = (19999 - offset).clamp(0, 100);
        final headers = <Object>[],
            cash = <Object>[],
            lines = <Object>[],
            stock = <Object>[];
        for (var j = 0; j < count; j++) {
          final n = offset + j, index = n % 2000, sale = (n ~/ 2000).isEven;
          final id = uuid.v4(),
              line = uuid.v4(),
              type = sale ? 'SALE' : 'PURCHASE';
          final price = sale ? 20000 : 10000, direction = sale ? -1 : 1;
          headers.addAll([
            id,
            uuid.v4(),
            n + 2,
            type,
            now,
            day,
            price,
            sale ? price : 0,
            sale ? 10000 : 0,
          ]);
          cash.addAll([
            uuid.v4(),
            id,
            sale ? price : -price,
            type,
            'Performance fixture',
          ]);
          lines.addAll([
            line,
            id,
            ids[index],
            1,
            price,
            0,
            sale ? price : 0,
            10000,
          ]);
          stock.addAll([
            uuid.v4(),
            id,
            ids[index],
            line,
            direction,
            direction * 10000,
          ]);
          quantities[index] += direction;
        }
        await performance!.customStatement(
          'INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,sales_paisa,cogs_paisa) VALUES ${List.filled(count, '(?,?,?,?,?,?,?,?,?)').join(',')}',
          headers,
        );
        await performance.customStatement(
          'INSERT INTO cash_movements VALUES ${List.filled(count, '(?,?,?,?,?)').join(',')}',
          cash,
        );
        await performance.customStatement(
          'INSERT INTO transaction_lines VALUES ${List.filled(count, '(?,?,?,?,?,?,?,?)').join(',')}',
          lines,
        );
        await performance.customStatement(
          'INSERT INTO stock_movements VALUES ${List.filled(count, '(?,?,?,?,?,?)').join(',')}',
          stock,
        );
      }
      for (var offset = 0; offset < 2000; offset += 100) {
        final args = <Object>[];
        for (var i = offset; i < offset + 100; i++) {
          args.addAll([ids[i], quantities[i], quantities[i] * 10000]);
        }
        await performance!.customStatement(
          'INSERT INTO product_balances VALUES ${List.filled(100, '(?,?,?)').join(',')} ON CONFLICT(product_id) DO UPDATE SET quantity=excluded.quantity,value_paisa=excluded.value_paisa',
          args,
        );
      }
    });
    await performance.verifyLedger();
    seeded.stop();
    final searchMs = <int>[], postingMs = <int>[];
    for (var i = 0; i < 5; i++) {
      final timer = Stopwatch()..start();
      final matches = (await performance.products())
          .where(
            (p) =>
                '${p.read<String>('name')} ${p.readNullable<String>('code') ?? ''}'
                    .toLowerCase()
                    .contains('p01999'),
          )
          .toList();
      timer.stop();
      require(matches.length == 1, 'Scaled search mismatch');
      searchMs.add(timer.elapsedMilliseconds);
    }
    for (var i = 0; i < 3; i++) {
      final timer = Stopwatch()..start();
      await performance.postTrade(
        operationId: uuid.v4(),
        sale: true,
        lines: [TradeLine(ids.last, 1, 20000)],
      );
      timer.stop();
      postingMs.add(timer.elapsedMilliseconds);
    }
    final maxSearch = searchMs.reduce((a, b) => a > b ? a : b),
        maxPosting = postingMs.reduce((a, b) => a > b ? a : b);
    report['performance'] = {
      'products': 2000,
      'postingsBeforeMeasurement': 20000,
      'workload':
          'Opening plus 10,000 sales and 9,999 purchases, with real lines, movements and stock projections',
      'seedMs': seeded.elapsedMilliseconds,
      'searchMs': searchMs,
      'singleProductSalePostingMs': postingMs,
      'searchTargetMs': 1000,
      'postingTargetMs': 2000,
      'passed': maxSearch < 1000 && maxPosting < 2000,
      'measurement':
          'Optimized Dart release/AOT; real Drift Android opener. Evidence exported to the isolated verification package external files directory. Search includes database loading and matching; posting includes full reconciliation.',
    };
    require(maxSearch < 1000, 'Scaled search exceeded one second');
    require(maxPosting < 2000, 'Scaled posting exceeded two seconds');
    report['shareChooserOpened'] = await BackupDocuments().share(artifact.file);
    require(
      report['shareChooserOpened'] == true,
      'Native share chooser did not open',
    );
    report['passed'] = true;
    report['completedAtUtc'] = DateTime.now().toUtc().toIso8601String();
    await result.writeAsString(jsonEncode(report), flush: true);
    await const MethodChannel(
      'smart_khata/backup_documents',
    ).invokeMethod<bool>('verificationEvidence', {'json': jsonEncode(report)});
    final displayDb = performance;
    runApp(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(displayDb),
          appearanceStoreProvider.overrideWithValue(ProbeAppearance()),
        ],
        child: const SmartKhataApp(),
      ),
    );
  } catch (e, stack) {
    report['passed'] = false;
    report['error'] = e.toString();
    report['stack'] = stack.toString();
    await result.writeAsString(jsonEncode(report), flush: true);
    await const MethodChannel(
      'smart_khata/backup_documents',
    ).invokeMethod<bool>('verificationEvidence', {'json': jsonEncode(report)});
    runApp(
      MaterialApp(
        home: Scaffold(
          body: SafeArea(
            child: SingleChildScrollView(
              child: Text('Verification stopped: $e'),
            ),
          ),
        ),
      ),
    );
  }
}
