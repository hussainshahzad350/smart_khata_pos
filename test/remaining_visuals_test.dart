import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:smart_khata_app/app/app.dart';
import 'package:smart_khata_app/app/home_redesign.dart';
import 'package:smart_khata_app/app/appearance.dart';
import 'package:smart_khata_app/app/reports_page.dart';
import 'package:smart_khata_app/app/trade_page.dart';
import 'package:smart_khata_app/app/existing_stock_page.dart';
import 'package:smart_khata_app/data/shop_database.dart';
import 'package:smart_khata_app/data/trade.dart';

class VisualMode extends AppearanceStore {
  VisualMode(this.mode);
  ThemeMode mode;
  @override
  Future<ThemeMode> read() async => mode;
  @override
  Future<void> write(ThemeMode value) async {
    mode = value;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final config =
        jsonDecode(await File('.dart_tool/package_config.json').readAsString())
            as Map<String, dynamic>;
    final root = Uri.parse('${config['flutterRoot']}/');
    final font = FontLoader('Roboto');
    for (final weight in ['regular', 'medium', 'bold']) {
      font.addFont(
        File.fromUri(
          root.resolve('bin/cache/artifacts/material_fonts/roboto-$weight.ttf'),
        ).readAsBytes().then(ByteData.sublistView),
      );
    }
    await font.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(
        File.fromUri(
          root.resolve(
            'bin/cache/artifacts/material_fonts/materialicons-regular.otf',
          ),
        ).readAsBytes().then(ByteData.sublistView),
      );
    await icons.load();
  });
  for (final dark in [false, true]) {
    for (final scale in [1.0, 2.0]) {
      final label = '${dark ? 'dark' : 'light'}-${scale == 1 ? '100' : '200'}';
      testWidgets('populated daily screens at 360dp $label', (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final db = ShopDatabase.testing(NativeDatabase.memory());
        await db.addProduct('USB Mouse', 'M', 'Accessories', 70000, 10);
        final id = (await db.products()).single.read<String>('id');
        await db.openShop('opening', 'Visual verification', 5000000, []);
        await db.postTrade(
          operationId: 'purchase',
          sale: false,
          lines: [TradeLine(id, 10, 50000)],
        );
        await db.postTrade(
          operationId: 'sale',
          sale: true,
          lines: [TradeLine(id, 2, 70000)],
        );
        final expense = await db.postCash(
          operationId: 'expense',
          kind: CashKind.expense,
          amount: 20000,
          category: 'Transport',
          reason: 'Wrong amount',
        );
        await db.cancelLatest(
          operationId: 'reverse',
          originalId: expense,
          reason: 'Wrong amount',
        );
        // Stable posting timestamps make these goldens independent of run date/time.
        final today = DateTime.now()
            .toUtc()
            .add(const Duration(hours: 5))
            .toIso8601String()
            .substring(0, 10);
        await db.customStatement('UPDATE transactions SET posted_at_utc=?', [
          '${today}T05:00:00.000Z',
        ]);
        final key = GlobalKey();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              homeClockProvider.overrideWithValue(
                () => DateTime.utc(2024, 11, 11),
              ),
              databaseProvider.overrideWithValue(db),
              appearanceStoreProvider.overrideWithValue(
                VisualMode(dark ? ThemeMode.dark : ThemeMode.light),
              ),
            ],
            child: SmartKhataApp(
              builder: (_, child) => RepaintBoundary(key: key, child: child!),
            ),
          ),
        );
        await tester.pumpAndSettle();
        Future<void> shot(String name) async {
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: name);
          await expectLater(
            find.byKey(key),
            matchesGoldenFile('goldens/remaining_${name}_$label.png'),
          );
        }

        await shot('home');
        for (final tab in ['Stock', 'Cash', 'History']) {
          await tester.tap(find.widgetWithText(NavigationDestination, tab));
          await shot(tab.toLowerCase());
        }
        final navigator = tester.state<NavigatorState>(
          find.byType(Navigator).first,
        );
        navigator.push(
          MaterialPageRoute<void>(builder: (_) => ReportsPage(db: db)),
        );
        await shot('reports');
        navigator.pop();
        await tester.pumpAndSettle();
        // Receipt/detail goldens use a fixed display date, independent of today.
        await db.customStatement(
          "UPDATE transactions SET local_day='2026-11-07'",
        );
        final posted = await db.history();
        for (final type in ['PURCHASE', 'SALE']) {
          final id = posted
              .firstWhere((row) => row.read<String>('type') == type)
              .read<String>('id');
          navigator.push(
            MaterialPageRoute<void>(
              builder: (_) => TransactionPage(db: db, id: id),
            ),
          );
          await shot('${type.toLowerCase()}_detail');
          navigator.pop();
          await tester.pumpAndSettle();
        }
        final products = await db.products();
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => TradePage(
              db: db,
              sale: true,
              products: products,
              initialProduct: products.single,
            ),
          ),
        );
        await shot('sell');
        await tester.ensureVisible(find.text('Review sale'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Review sale'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.widgetWithText(FilledButton, 'Confirm sale'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await shot('review');
        await tester.pumpWidget(const SizedBox());
        await db.close();
      });
      testWidgets('existing stock and review at 360dp $label', (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final db = ShopDatabase.testing(NativeDatabase.memory());
        await db.openShop('open', 'Shop', 5000000, []);
        await db.addProduct('USB Mouse', 'M', '', 70000, null);
        final products = await db.products();
        final key = GlobalKey();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              appearanceStoreProvider.overrideWithValue(
                VisualMode(dark ? ThemeMode.dark : ThemeMode.light),
              ),
            ],
            child: SmartKhataApp(
              builder: (_, child) => RepaintBoundary(key: key, child: child!),
            ),
          ),
        );
        await tester.pumpAndSettle();
        tester
            .state<NavigatorState>(find.byType(Navigator).first)
            .push(
              MaterialPageRoute<void>(
                builder: (_) => ExistingStockPage(
                  db: db,
                  products: products,
                  initialProductId: products.single.read<String>('id'),
                ),
              ),
            );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await expectLater(
          find.byKey(key),
          matchesGoldenFile('goldens/existing_stock_$label.png'),
        );
        await tester.scrollUntilVisible(
          find.widgetWithText(TextField, 'Quantity (pieces)'),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Quantity (pieces)'),
          '3',
        );
        await tester.scrollUntilVisible(
          find.widgetWithText(TextField, 'Cost per piece (PKR)'),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Cost per piece (PKR)'),
          '1250.50',
        );
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Review existing stock'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await expectLater(
          find.byKey(key),
          matchesGoldenFile('goldens/existing_stock_review_$label.png'),
        );
        await tester.pumpWidget(const SizedBox());
        await db.close();
      });
      testWidgets('archived stock and product editing at 360dp $label', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final db = ShopDatabase.testing(NativeDatabase.memory());
        await db.addProduct('USB Mouse', 'M', 'Accessories', 125050, 3);
        final p = (await db.products()).single;
        await db.openShop('open', 'Shop', 5000000, [
          OpeningLine(p.read<String>('id'), 5, 40000),
        ]);
        await db.archive(p.read<String>('id'));
        final key = GlobalKey();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              appearanceStoreProvider.overrideWithValue(
                VisualMode(dark ? ThemeMode.dark : ThemeMode.light),
              ),
            ],
            child: SmartKhataApp(
              builder: (_, child) => RepaintBoundary(key: key, child: child!),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(NavigationDestination, 'Stock'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Archived'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await expectLater(
          find.byKey(key),
          matchesGoldenFile('goldens/product_archived_list_$label.png'),
        );
        await tester.ensureVisible(find.text('USB Mouse'));
        await tester.tap(find.text('USB Mouse'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await expectLater(
          find.byKey(key),
          matchesGoldenFile('goldens/product_archived_detail_$label.png'),
        );
        await tester.tap(find.byTooltip('Edit product'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await expectLater(
          find.byKey(key),
          matchesGoldenFile('goldens/product_edit_$label.png'),
        );
        await tester.pumpWidget(const SizedBox());
        await db.close();
      });
      testWidgets('fresh setup and review at 360dp $label', (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final db = ShopDatabase.testing(NativeDatabase.memory());
        final key = GlobalKey();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              appearanceStoreProvider.overrideWithValue(
                VisualMode(dark ? ThemeMode.dark : ThemeMode.light),
              ),
            ],
            child: SmartKhataApp(
              builder: (_, child) => RepaintBoundary(key: key, child: child!),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Set up my shop'));
        await tester.tap(find.text('Set up my shop'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await expectLater(
          find.byKey(key),
          matchesGoldenFile('goldens/polish_opening_$label.png'),
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Business name'),
          'My shop',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Opening cash (PKR)'),
          '50000',
        );
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Review opening balances'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await expectLater(
          find.byKey(key),
          matchesGoldenFile('goldens/polish_opening_review_$label.png'),
        );
        await tester.pumpWidget(const SizedBox());
        await db.close();
      });
    }
  }
}
