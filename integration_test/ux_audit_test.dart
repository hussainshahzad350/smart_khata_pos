import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:smart_khata_app/app/app.dart';
import 'package:smart_khata_app/app/appearance.dart';
import 'package:smart_khata_app/app/backup_page.dart';
import 'package:smart_khata_app/app/cash_page.dart';
import 'package:smart_khata_app/app/reports_page.dart';
import 'package:smart_khata_app/data/backup_service.dart';
import 'package:smart_khata_app/data/shop_database.dart';
import 'package:smart_khata_app/data/trade.dart';

class AuditAppearance extends AppearanceStore {
  ThemeMode mode = ThemeMode.light;
  @override
  Future<ThemeMode> read() async => mode;
  @override
  Future<void> write(ThemeMode value) async => mode = value;
}

class InvalidAuditDocuments extends BackupDocuments {
  InvalidAuditDocuments(this.file);
  final File file;
  @override
  Future<File?> pick() async => file;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'walk every major user action on isolated phone records',
    (tester) async {
      final applicationId = await const MethodChannel(
        'smart_khata/backup_documents',
      ).invokeMethod<String>('applicationId');
      if (applicationId != 'com.smartkhata.smart_khata_app.verification') {
        throw StateError(
          'UX audit must use the isolated verification package.',
        );
      }
      final dir = await getApplicationDocumentsDirectory();
      final out = Directory('${dir.path}/ux-audit')
        ..createSync(recursive: true);
      final screens = <Map<String, Object?>>[];
      final failures = <Map<String, String>>[];
      final checks = <String>[];
      final stamp = DateTime.now().microsecondsSinceEpoch;
      final dbName = 'ux_audit_$stamp';
      var db = ShopDatabase(name: dbName);
      final fresh = ShopDatabase(name: 'ux_fresh_$stamp');
      final appearance = AuditAppearance();
      var capture = GlobalKey();
      String section = 'First launch';

      Future<void> evidence(String status) async {
        final report = jsonEncode({
          'status': status,
          'package': applicationId,
          'screens': screens,
          'failures': failures,
          'checks': checks,
          'screenSource':
              'Flutter render captures on Vivo V2025, isolated debug app, actual device viewport',
          'ownerRecordsChanged': false,
          'atUtc': DateTime.now().toUtc().toIso8601String(),
        });
        await File(
          '${out.path}/manifest.json',
        ).writeAsString(report, flush: true);
        await const MethodChannel(
          'smart_khata/backup_documents',
        ).invokeMethod('verificationEvidence', {'json': report});
      }

      Future<void> settle() async {
        await tester.pumpAndSettle(
          const Duration(milliseconds: 100),
          EnginePhase.sendSemanticsUpdate,
          const Duration(seconds: 20),
        );
      }

      Future<void> shot(String name, {String note = ''}) async {
        await settle();
        final boundary =
            capture.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final pic = await boundary.toImage(pixelRatio: 2);
        final bytes = await pic.toByteData(format: ui.ImageByteFormat.png);
        final filename =
            '${(screens.length + 1).toString().padLeft(3, '0')}-$name.png';
        await File(
          '${out.path}/$filename',
        ).writeAsBytes(bytes!.buffer.asUint8List());
        pic.dispose();
        screens.add({
          'id': name,
          'file': 'device/$filename',
          'section': section,
          'note': note,
        });
        await evidence('running');
      }

      Future<void> mount(ShopDatabase database) async {
        capture = GlobalKey();
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              databaseProvider.overrideWithValue(database),
              appearanceStoreProvider.overrideWithValue(appearance),
            ],
            child: SmartKhataApp(
              builder: (_, child) =>
                  RepaintBoundary(key: capture, child: child!),
            ),
          ),
        );
        await settle();
      }

      NavigatorState nav() =>
          tester.state<NavigatorState>(find.byType(Navigator).first);
      Future<void> push(Widget page) async {
        unawaited(nav().push(MaterialPageRoute<void>(builder: (_) => page)));
        await settle();
      }

      Future<void> back() async {
        nav().pop();
        await settle();
      }

      Future<void> tap(String label) async {
        final f = find.text(label).last;
        if (f.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            f,
            150,
            scrollable: find.byType(Scrollable).first,
          );
        }
        await tester.ensureVisible(f);
        await settle();
        await tester.tap(f);
        await settle();
      }

      Future<void> field(String label, String value) async {
        final f = find.widgetWithText(TextField, label).last;
        if (f.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            f,
            150,
            scrollable: find.byType(Scrollable).first,
          );
        }
        await tester.ensureVisible(f);
        await tester.enterText(f, value);
        FocusManager.instance.primaryFocus?.unfocus();
        await settle();
      }

      Future<void> tooltip(String label) async {
        await tester.tap(find.byTooltip(label));
        await settle();
      }

      Future<void> tab(String label) async {
        await tester.tap(find.widgetWithText(NavigationDestination, label));
        await settle();
      }

      Future<void> attempt(String name, Future<void> Function() run) async {
        section = name;
        try {
          await run();
          checks.add(name);
        } catch (e, st) {
          failures.add({
            'section': name,
            'error': '$e',
            'trace': '$st'.substring(0, '$st'.length.clamp(0, 3000)),
          });
          try {
            await shot(
              'interrupted-${failures.length}',
              note:
                  'Audit automation could not complete this section; do not count as app defect without inspection.',
            );
          } catch (_) {}
        }
        await evidence('running');
      }

      await attempt('First launch', () async {
        await mount(fresh);
        await shot('welcome');
        await tap('Set up my shop');
        await shot('opening-blank-name');
        await tap('Review opening balances');
        await shot('opening-validation');
        await field('Business name', 'Audit Shop');
        await field('Opening cash (PKR)', '50000');
        await tap('Add product for existing stock');
        await shot('opening-add-product');
        await field('Product name', 'Opening Mouse');
        await field('Selling price (PKR)', '700');
        await tap('Save product');
        await field('Existing quantity - pieces', '5');
        await field('Actual unit cost - PKR', '500');
        await shot('opening-stock-filled');
        await tap('Review opening balances');
        await shot('opening-review');
        await tap('Confirm opening');
        await shot('opening-saved');
        await tap('Back to Home');
        await shot('day-one-home');
      });

      await db.addProduct('USB Mouse', 'M', 'Accessories', 70000, 5);
      await db.addProduct('Phone charger', 'CH', 'Accessories', 50000, 5);
      await db.addProduct('RGB Keyboard', 'K', 'Accessories', 250000, 2);
      await db.addProduct('Old adapter', 'OLD', 'Accessories', 35000, 1);
      var products = await db.products();
      String pid(String code) => products
          .firstWhere((p) => p.readNullable<String>('code') == code)
          .read<String>('id');
      final mouse = pid('M'), charger = pid('CH'), old = pid('OLD');
      await db.openShop('open', 'Audit Shop', 5000000, [
        OpeningLine(mouse, 15, 50000),
        OpeningLine(charger, 4, 30000),
        OpeningLine(old, 2, 20000),
      ]);
      final sale = await db.postTrade(
        operationId: 'sale',
        sale: true,
        lines: [TradeLine(mouse, 2, 70000)],
      );
      await db.postTrade(
        operationId: 'buy',
        sale: false,
        lines: [TradeLine(charger, 2, 30000)],
        freight: 5000,
      );
      await db.postCash(
        operationId: 'expense',
        kind: CashKind.expense,
        amount: 20000,
        category: 'Transport',
        reason: 'Delivery trip',
      );
      await db.postCash(
        operationId: 'withdrawal',
        kind: CashKind.withdrawal,
        amount: 50000,
        category: 'Owner',
        reason: 'Personal money',
      );
      await db.archive(old);
      products = await db.products();

      await attempt('Home and stock', () async {
        await mount(db);
        await shot('home-populated');
        await tab('Stock');
        await shot('stock-all');
        await tap('Low stock');
        await shot('stock-low');
        await tap('Archived');
        await shot('stock-archived');
        await tap('Old adapter');
        await shot('archived-product-detail');
        await tap('Unarchive product');
        await shot('unarchived-product-detail');
        await mount(db);
        await tab('Stock');
        await field('Search name or code', 'zzzz');
        await shot('stock-no-match');
        await field('Search name or code', '');
        await tooltip('Stock options');
        await shot('stock-options');
        await back();
        await tap('USB Mouse');
        await shot('product-detail');
        await tooltip('Edit product');
        await shot('edit-product');
        await field('Code (optional)', 'CH');
        await tap('Save changes');
        await shot('edit-duplicate-code');
        await field('Code (optional)', 'M');
        await field('Category (optional)', 'Computer');
        await tap('Save changes');
        await shot('product-edited');
        await tooltip('Product options');
        await shot('product-options');
        await tap('Archive product');
        await shot('archive-confirmation');
        await tap('Keep');
        await tap('Stock movements');
        await shot('stock-movements');
        await mount(db);
        await tab('Stock');
        await tap('Add product');
        await shot('add-product');
        await tap('Save product');
        await shot('add-product-required-name');
        await back();
        await tap('RGB Keyboard');
        await shot('out-of-stock-detail');
      });

      await attempt('Sale', () async {
        await mount(db);
        await tap('Sell');
        await shot('sale-empty');
        await field('Search products', 'zzzz');
        await shot('sale-search-no-match');
        await field('Search products', 'Mouse');
        await tap('USB Mouse');
        await shot('sale-product');
        await field('Quantity (pieces)', '999');
        await shot('sale-oversell');
        await field('Quantity (pieces)', '2');
        await field('Sale price per piece (PKR)', '100');
        await tap('Review sale');
        await shot('sale-below-cost-review');
        await tap('Confirm sale');
        await shot('sale-below-cost-warning');
        await tap('Back');
        await shot('sale-warning-cancelled');
        await tap('Back to edit');
        await field('Sale price per piece (PKR)', '700');
        await tap('Choose product');
        await shot('sale-product-picker');
        await tap('Phone charger');
        await shot('sale-multiple-products');
        await tap('Remove');
        await shot('sale-product-removed');
        await tap('More details');
        await shot('sale-more-details');
        await tap('Review sale');
        await shot('sale-review-sheet');
        await tap('Back to edit');
        await shot('sale-draft-retained');
        await tap('Review sale');
        await tap('Confirm sale');
        await shot('sale-saved-undo');
        await tap('Undo');
        await shot('sale-undone');
      });

      await attempt('Purchase', () async {
        await mount(db);
        await tap('Buy');
        await shot('purchase-empty');
        await field('Search products', 'Mouse');
        await tap('USB Mouse');
        await field('Cost per piece (PKR)', '500');
        await field('Quantity (pieces)', '999');
        await shot('purchase-insufficient-cash');
        await field('Quantity (pieces)', '3');
        await tap('Add freight cost (optional)');
        await field('Freight (PKR)', '50');
        await shot('purchase-freight-expanded');
        await tap('Add freight cost (optional)');
        await shot('purchase-freight-folded');
        await tap('Review purchase');
        await shot('purchase-review-sheet');
        await db.customStatement(
          "CREATE TRIGGER ux_audit_failure BEFORE INSERT ON transactions BEGIN SELECT RAISE(ABORT,'audit-only simulated storage failure'); END",
        );
        try {
          await tap('Confirm purchase');
          await shot(
            'purchase-save-failed',
            note:
                'Storage failure deliberately injected in isolated audit database to inspect the real error UI and retained draft.',
          );
        } finally {
          await db.customStatement('DROP TRIGGER ux_audit_failure');
        }
        await tap('Confirm purchase');
        await shot('purchase-saved-undo');
      });

      for (final kind in CashKind.values) {
        await attempt('Cash: ${kind.name}', () async {
          await mount(db);
          await tab('Cash');
          await shot('cash-hub-${kind.name}');
          await tap(cashLabel(kind));
          await shot('cash-${kind.name}-form');
          await tap('Review entry');
          await shot('cash-${kind.name}-validation');
          final amount = kind == CashKind.adjustment
              ? '${(await db.cash()) ~/ 100 - 2}'
              : '200';
          await field(
            kind == CashKind.adjustment
                ? 'Actual counted cash (PKR)'
                : 'Amount (PKR)',
            amount,
          );
          await tester.tap(find.byType(DropdownButtonFormField<String>));
          await settle();
          await tap(
            kind == CashKind.expense
                ? 'Rent'
                : kind == CashKind.income
                ? 'Services'
                : 'Owner',
          );
          await field('Reason / note', 'Audit ${kind.name}');
          await tap('Review entry');
          await shot('cash-${kind.name}-review');
          await tap('Confirm entry');
          await shot('cash-${kind.name}-saved');
        });
      }

      await attempt('Stock loss', () async {
        products = await db.products();
        await mount(db);
        await tab('Stock');
        await tap('USB Mouse');
        await tooltip('Product options');
        await tap('Record stock loss');
        await shot('stock-loss-form');
        await field('Quantity (pieces)', '1');
        await field('Reason / note', 'Damaged packaging');
        await tap('Review entry');
        await shot('stock-loss-review');
        await tap('Confirm entry');
        await shot('stock-loss-saved');
      });

      await attempt('Existing stock', () async {
        products = await db.products();
        await mount(db);
        await tab('Stock');
        await tooltip('Stock options');
        await tap('Add existing stock');
        await shot('existing-stock-empty');
        await tester.tap(find.byType(DropdownButtonFormField<String>));
        await settle();
        await tap('USB Mouse');
        await field('Quantity (pieces)', '2');
        await field('Cost per piece (PKR)', '500');
        await tap('Review existing stock');
        await shot('existing-stock-review');
        await tap('Confirm existing stock');
        await shot('existing-stock-saved');
      });

      await attempt('History and cancellation', () async {
        await mount(db);
        await tab('History');
        await shot('history');
        await tooltip('Filter history');
        await shot('history-filter');
        await back();
        await push(TransactionPage(db: db, id: sale));
        await shot('older-entry-guidance');
        await tap('Go to latest entry');
        await shot('latest-entry-detail');
        await tap('Cancel entry');
        await shot('cancel-reason');
        await field('Cancellation reason', 'Audit correction');
        await tap('Review cancellation');
        await shot('cancellation-review');
        await tap('Confirm cancellation');
        await shot('cancellation-saved');
        final reversal = (await db.history()).first.read<String>('id');
        await mount(db);
        await push(TransactionPage(db: db, id: reversal));
        await shot('reversal-detail');
        await tap('Create replacement');
        await shot('replacement-form');
        await mount(db);
        await push(
          TransactionPage(
            db: db,
            id: (await db.history()).last.read<String>('id'),
          ),
        );
        await shot('permanent-opening-detail');
      });

      await attempt('Reports', () async {
        await mount(db);
        await tab('More');
        await shot('more');
        await tap('Reports');
        await shot('reports-today');
        await tooltip('Date range');
        await shot('reports-presets');
        await tap('7 days');
        await shot('reports-seven-days');
        await tooltip('Date range');
        await tap('Custom');
        await shot('reports-custom-calendar');
        await back();
        await tooltip('Date range');
        await tap('Yesterday');
        await shot('reports-empty-day');
        await tooltip('Date range');
        await tap('All dates');
        await tap('View transactions');
        await shot('report-transactions');
      });

      await attempt('Settings and appearance', () async {
        await mount(db);
        await tab('More');
        await tap('Settings');
        await shot('settings');
        await tap('Shop name');
        await shot(
          'settings-shop-name-tapped',
          note:
              'The row is read-only; tapping does not open the shop-name editor shown in PDF page 25.',
        );
        await tap('Advanced');
        await shot('settings-advanced');
        await tap('Dark');
        await shot('settings-dark');
        await back();
        for (final label in ['Home', 'Stock', 'Cash', 'History', 'More']) {
          await tab(label);
          await shot('${label.toLowerCase()}-dark');
        }
        await tap('About Smart Khata');
        await shot('about');
        appearance.mode = ThemeMode.light;
        await mount(db);
      });

      await attempt('Backup and restore review', () async {
        final target = File('${dir.path}/$dbName.sqlite');
        await mount(db);
        final bad = File('${dir.path}/ux-audit-invalid.zip');
        await bad.writeAsString('Audit fixture: invalid backup');
        await push(
          BackupPage(
            db: db,
            target: target,
            onReopen: () {},
            documents: InvalidAuditDocuments(bad),
          ),
        );
        await tap('Restore backup');
        await shot(
          'restore-invalid-file',
          note:
              'Invalid file supplied by audit harness; real backup validator and error UI.',
        );
        await back();
        await push(BackupPage(db: db, target: target, onReopen: () {}));
        await shot('backup');
        await tap('Details');
        await shot('backup-details');
        await tap('Safety backups');
        await shot('safety-backups-empty');
        await tap('Close');
        final manager = BackupService(db, target);
        final artifact = await manager.createBackup();
        final preview = await manager.inspect(artifact.file);
        final cancelled = manager.restore(
          preview,
          (_) async =>
              await nav().push<bool>(
                MaterialPageRoute(
                  builder: (_) => RestoreReviewPage(preview: preview),
                ),
              ) ??
              false,
        );
        for (
          var i = 0;
          i < 60 && find.byType(RestoreReviewPage).evaluate().isEmpty;
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await shot(
          'restore-review',
          note:
              'Real backup validation and mandatory safety copy completed. File selection supplied by audit harness; isolated records only.',
        );
        await tap('Keep current records');
        await cancelled;
        await tap('Safety backups');
        await shot('safety-backups-with-copy');
        await tap('Close');
        final restored = manager.restore(
          preview,
          (_) async =>
              await nav().push<bool>(
                MaterialPageRoute(
                  builder: (_) => RestoreReviewPage(preview: preview),
                ),
              ) ??
              false,
        );
        for (
          var i = 0;
          i < 60 && find.byType(RestoreReviewPage).evaluate().isEmpty;
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tap('Restore and replace');
        await restored;
        db = ShopDatabase(name: dbName);
        await mount(db);
        await shot('restore-completed-home');
        await preview.file.delete();
        await artifact.file.delete();
      });

      await db.verifyLedger();
      await evidence('complete');
      // Leave a real backup screen for Android document-picker screenshots via ADB.
      await mount(db);
      await push(
        BackupPage(
          db: db,
          target: File('${dir.path}/$dbName.sqlite'),
          onReopen: () {},
        ),
      );
      await fresh.close();
      expect(failures, isEmpty, reason: jsonEncode(failures));
    },
    timeout: const Timeout(Duration(minutes: 15)),
  );
}
