import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:smart_khata_app/app/backup_page.dart';
import 'package:smart_khata_app/data/backup_service.dart';
import 'package:smart_khata_app/data/shop_database.dart';
import 'package:smart_khata_app/data/trade.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final started = DateTime.now().toUtc();
  unawaited(
    binding.allTestsPassed.future.then((passed) async {
      final dir = await getApplicationDocumentsDirectory();
      await File('${dir.path}/phase4-device-result.json').writeAsString(
        jsonEncode({
          'passed': passed,
          'startedAtUtc': started.toIso8601String(),
          'completedAtUtc': DateTime.now().toUtc().toIso8601String(),
          'failures': binding.failureMethodsDetails
              .map((f) => {'test': f.methodName, 'details': f.details})
              .toList(),
        }),
        flush: true,
      );
    }),
  );
  testWidgets(
    'Android document export and restore, safety copy and startup recovery',
    (tester) async {
      final dir = await getApplicationDocumentsDirectory();
      final name = 'phase4_test_${DateTime.now().microsecondsSinceEpoch}';
      final target = File('${dir.path}/$name.sqlite');
      final stage = File('${dir.path}/phase4-stage.txt');
      var db = ShopDatabase(name: name);
      try {
        await db.addProduct('USB Mouse', 'M', '', 70000, null);
        final product = (await db.products()).single.read<String>('id');
        await db.openShop('open', 'Recovery test shop', 5000000, []);
        await db.postTrade(
          operationId: 'buy',
          sale: false,
          lines: [TradeLine(product, 20, 50000)],
        );
        await db.postTrade(
          operationId: 'sale',
          sale: true,
          lines: [TradeLine(product, 5, 70000)],
        );
        var reopened = false;
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (c) => Scaffold(
                body: FilledButton(
                  onPressed: () => Navigator.push<void>(
                    c,
                    MaterialPageRoute(
                      builder: (_) => BackupPage(
                        db: db,
                        target: target,
                        onReopen: () {
                          reopened = true;
                        },
                      ),
                    ),
                  ),
                  child: const Text('Open backup'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open backup'));
        await tester.pumpAndSettle();
        await stage.writeAsString('export-picker', flush: true);
        await tester.tap(find.text('Create backup'));
        await tester.pumpAndSettle(
          const Duration(milliseconds: 100),
          EnginePhase.sendSemanticsUpdate,
          const Duration(minutes: 2),
        );
        // The host selects a destination in Android's real document picker.
        for (var i = 0; i < 300 && await db.lastBackupAt() == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 200));
          await tester.pump();
        }
        expect(await db.lastBackupAt(), isNotNull);
        await tester.pumpAndSettle();
        await binding.convertFlutterSurfaceToImage();
        await tester.pumpAndSettle();
        final bytes = await binding.takeScreenshot('phase4-backup');
        await File('${dir.path}/phase4-backup.png').writeAsBytes(bytes);
        await db.postCash(
          operationId: 'later',
          kind: CashKind.income,
          amount: 123,
          category: 'Other',
          reason: 'Later income',
        );
        await stage.writeAsString('import-picker', flush: true);
        await tester.tap(find.text('Restore backup'));
        await tester.pumpAndSettle(
          const Duration(milliseconds: 100),
          EnginePhase.sendSemanticsUpdate,
          const Duration(minutes: 2),
        );
        for (
          var i = 0;
          i < 300 && find.text('Restore and replace').evaluate().isEmpty;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 200));
          await tester.pump();
        }
        expect(find.textContaining('Recovery test shop'), findsOneWidget);
        await tester.tap(find.text('Restore and replace'));
        await tester.pumpAndSettle();
        for (var i = 0; i < 100 && !reopened; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pump();
        }
        expect(reopened, true);
        await tester.pumpWidget(const SizedBox());
        db = ShopDatabase(name: name);
        expect(await db.cash(), 4350000);
        expect(await db.stock(), 750000);
        expect((await db.history()).length, 3);
        final manager = BackupService(db, target);
        final safetyFiles = await manager.backupDirectory
            .list()
            .where((f) => f.path.endsWith('.safety.zip'))
            .cast<File>()
            .toList();
        expect(safetyFiles, isNotEmpty);
        final snapshot = await manager.createBackup();
        final preview = await manager.inspect(snapshot.file);
        await db.postCash(
          operationId: 'survives',
          kind: CashKind.income,
          amount: 456,
          category: 'Other',
          reason: 'Before interruption',
        );
        await db.close();
        await target.rename('${target.path}.previous');
        await preview.file.copy(target.path);
        await File(
          '${target.path}.restore.json',
        ).writeAsString('{"version":1}', flush: true);
        db = ShopDatabase(
          name: name,
        ); // Startup must recover before opening the connection.
        expect(await db.cash(), 4350456);
        expect(await File('${target.path}.restore.json').exists(), false);
        await db.verifyLedger();
        await stage.writeAsString('complete', flush: true);
      } finally {
        await tester.pumpWidget(const SizedBox());
        await db.close();
      }
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
