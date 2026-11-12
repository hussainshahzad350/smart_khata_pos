import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:smart_khata_app/app/app.dart';
import 'package:smart_khata_app/app/appearance.dart';
import 'package:smart_khata_app/app/reports_page.dart';
import 'package:smart_khata_app/data/shop_database.dart';
import 'package:smart_khata_app/data/trade.dart';
import 'package:smart_khata_app/data/backup_service.dart';

// The visual run never changes the owner's appearance preference.
class VisualAppearance extends AppearanceStore {
  ThemeMode mode = ThemeMode.light;
  @override
  Future<ThemeMode> read() async => mode;
  @override
  Future<void> write(ThemeMode value) async {
    mode = value;
  }
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final started = DateTime.now().toUtc();
  final frameworkErrors = <String>[];
  unawaited(
    binding.allTestsPassed.future.then((passed) async {
      final dir = await getApplicationDocumentsDirectory();
      await File('${dir.path}/v4-device-result.json').writeAsString(
        jsonEncode({
          'passed': passed,
          'frameworkErrors': frameworkErrors,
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
    'v4 screens, Review/Saved Back and isolated recovery remain correct',
    (tester) async {
      final previousError = FlutterError.onError;
      FlutterError.onError = (details) {
        frameworkErrors.add(details.toString());
        previousError?.call(details);
      };
      final dir = await getApplicationDocumentsDirectory();
      final name = 'v4_visual_${DateTime.now().microsecondsSinceEpoch}';
      final db = ShopDatabase(name: name);
      final captureKey = GlobalKey();
      final viewport =
          ValueNotifier<({double width, double height, double scale})>((
            width: 390,
            height: 800,
            scale: 1,
          ));
      try {
        await db.addProduct('USB Mouse', 'MOU-01', 'Accessories', 70000, 5);
        await db.addProduct('Keyboard', 'KEY-01', 'Accessories', 150000, 2);
        final mouse = (await db.products())
            .firstWhere((p) => p.read<String>('code') == 'MOU-01')
            .read<String>('id');
        await db.openShop('open', 'Design validation shop', 5000000, []);
        await db.postTrade(
          operationId: 'buy',
          sale: false,
          lines: [TradeLine(mouse, 20, 50000)],
        );
        await db.postTrade(
          operationId: 'sale',
          sale: true,
          lines: [TradeLine(mouse, 5, 70000)],
        );
        final expense = await db.postCash(
          operationId: 'expense',
          kind: CashKind.expense,
          amount: 20000,
          category: 'Transport',
          reason: 'Local shop transport',
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              appearanceStoreProvider.overrideWithValue(VisualAppearance()),
            ],
            child: SmartKhataApp(
              builder: (c, child) => ValueListenableBuilder(
                valueListenable: viewport,
                builder: (c, v, _) => Align(
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    width: v.width,
                    height: v.height,
                    child: RepaintBoundary(
                      key: captureKey,
                      child: MediaQuery(
                        data: MediaQuery.of(c).copyWith(
                          size: Size(v.width, v.height),
                          textScaler: TextScaler.linear(v.scale),
                        ),
                        child: child!,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        Future<void> shot(String label) async {
          await tester.pumpAndSettle();
          final boundary =
              captureKey.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final picture = await boundary.toImage(pixelRatio: 2);
          final bytes = await picture.toByteData(
            format: ui.ImageByteFormat.png,
          );
          await File(
            '${dir.path}/v4-$label.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          picture.dispose();
        }

        Future<void> tab(String name) async {
          await tester.tap(find.widgetWithText(NavigationDestination, name));
          await tester.pumpAndSettle();
        }

        final container = ProviderScope.containerOf(
          tester.element(find.byType(ShopHome)),
        );
        Future<void> mode(ThemeMode value) async {
          await container.read(appearanceProvider.notifier).choose(value);
          await tester.pumpAndSettle();
        }

        Future<void> reports(String label) async {
          final navigator = tester.state<NavigatorState>(
            find.byType(Navigator).first,
          );
          navigator.push(
            MaterialPageRoute<void>(builder: (_) => ReportsPage(db: db)),
          );
          await tester.pumpAndSettle();
          await shot(label);
          viewport.value = (width: 360, height: 800, scale: 2);
          await tester.pumpAndSettle();
          await shot('$label-small-200');
          viewport.value = (width: 390, height: 800, scale: 1);
          navigator.pop();
          await tester.pumpAndSettle();
        }

        await shot('home');
        await tab('Stock');
        await shot('stock');
        await tab('Cash');
        await shot('cash');
        await tab('History');
        await shot('history');
        await tab('More');
        await shot('more');
        await reports('reports');
        await tester.tap(find.text('Settings'));
        await tester.pumpAndSettle();
        await shot('settings');
        await tester.tap(find.text('Dark'));
        await tester.pumpAndSettle();
        expect(
          Theme.of(tester.element(find.text('Appearance'))).brightness,
          Brightness.dark,
        );
        await shot('settings-dark');
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        for (final name in ['Home', 'Stock', 'Cash', 'History', 'More']) {
          await tab(name);
          await shot('${name.toLowerCase()}-dark');
        }
        await reports('reports-dark');
        await tab('Cash');
        await tester.tap(find.text('Record expense'));
        await tester.pumpAndSettle();
        await shot('expense-dark');
        await tester.tap(find.text('Review entry'));
        await tester.pumpAndSettle();
        await shot('expense-error-dark');
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tab('Home');
        viewport.value = (width: 360, height: 800, scale: 2);
        await tester.pumpAndSettle();
        await shot('home-dark-small-200');
        viewport.value = (width: 390, height: 800, scale: 1);
        await mode(ThemeMode.light);
        await tab('Home');
        viewport.value = (width: 360, height: 800, scale: 2);
        await tester.pumpAndSettle();
        await shot('home-small-200');
        await tab('History');
        await shot('history-small-200');
        viewport.value = (width: 390, height: 800, scale: 1);
        await tester.pumpAndSettle();
        await tab('Home');
        await tester.scrollUntilVisible(
          find.text('Buy'),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Buy'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add product'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('USB Mouse'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Cost per piece (PKR)'),
          '100',
        );
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Review purchase'));
        await tester.pumpAndSettle();
        await shot('review');
        await mode(ThemeMode.dark);
        await shot('review-dark');
        await mode(ThemeMode.light);
        viewport.value = (width: 360, height: 800, scale: 2);
        await tester.pumpAndSettle();
        await shot('review-small-200');
        await mode(ThemeMode.dark);
        await shot('review-dark-small-200');
        await mode(ThemeMode.light);
        viewport.value = (width: 390, height: 800, scale: 1);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Confirm purchase'));
        await tester.pumpAndSettle();
        expect(find.text('Purchase saved'), findsOneWidget);
        await shot('saved');
        await mode(ThemeMode.dark);
        await shot('saved-dark');
        viewport.value = (width: 360, height: 800, scale: 2);
        await tester.pumpAndSettle();
        await shot('saved-dark-small-200');
        await mode(ThemeMode.light);
        await shot('saved-small-200');
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Purchase saved'), findsNothing);
        expect(find.text('Smart Khata'), findsOneWidget);
        expect(await db.cash(), 4320000);
        expect(await db.stock(), 760000);
        expect((await db.totals()).profit, 80000);
        final purchase = (await db.history()).first.read<String>('id');
        await db.cancelLatest(
          operationId: 'undo-visual-purchase',
          originalId: purchase,
          reason: 'Validation reversal',
        );
        await db.cancelLatest(
          operationId: 'undo-expense',
          originalId: expense,
          reason: 'Duplicate expense',
        );
        expect(await db.cash(), 4350000);
        expect(await db.stock(), 750000);
        expect((await db.report()).profit, 100000);
        await db.verifyLedger();
        final service = BackupService(db, File('${dir.path}/$name.sqlite'));
        final backup = await service.createBackup();
        final preview = await service.inspect(backup.file);
        expect(preview.cash, 4350000);
        expect(preview.stock, 750000);
        await preview.file.delete();
        await backup.file.delete();
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox());
        await db.close();
        viewport.dispose();
        FlutterError.onError = previousError;
      }
    },
    timeout: const Timeout(Duration(minutes: 4)),
  );
}
