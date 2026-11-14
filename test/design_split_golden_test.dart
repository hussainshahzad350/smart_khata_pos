import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/customer_receipt.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/history_redesign.dart';
import 'package:smart_khata_app/app/home_redesign.dart';
import 'package:smart_khata_app/app/redesign_models.dart';
import 'package:smart_khata_app/app/redesign_widgets.dart';
import 'package:smart_khata_app/app/trade_page.dart';
import 'package:smart_khata_app/app/trade_review_sheet.dart';
import 'package:smart_khata_app/data/shop_database.dart';
import 'package:smart_khata_app/data/trade.dart';

class _FixedProfitVisibility extends ProfitVisibilityStore {
  @override
  Future<bool> read() async => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final config =
        jsonDecode(await File('.dart_tool/package_config.json').readAsString())
            as Map<String, dynamic>;
    final root = Uri.parse('${config['flutterRoot']}/');
    final roboto = FontLoader('Roboto');
    for (final weight in ['regular', 'medium', 'bold']) {
      roboto.addFont(
        File.fromUri(
          root.resolve('bin/cache/artifacts/material_fonts/roboto-$weight.ttf'),
        ).readAsBytes().then(ByteData.sublistView),
      );
    }
    await roboto.load();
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
    final themeName = dark ? 'dark' : 'light';
    for (final screen in [
      'home',
      'sell',
      'buy',
      'confirm_sale',
      'receipt',
      'history',
    ]) {
      testWidgets('$screen at 360 dp, $themeName, 200% text', (tester) async {
        tester.view.physicalSize = const Size(360, 1000);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        final db = ShopDatabase.testing(NativeDatabase.memory());
        addTearDown(db.close);
        await db.addProduct('USB Cable', 'C', 'Accessories', 70000, 2);
        await db.addProduct('Desk Lamp', 'L', 'Lighting', 150000, 2);
        // Line queries can read rows in product ID order.
        await db.customStatement(
          "UPDATE products SET id='cable' WHERE code='C'",
        );
        await db.customStatement(
          "UPDATE products SET id='lamp' WHERE code='L'",
        );
        final catalog = await db.products();
        final cable = catalog.singleWhere(
          (row) => row.read<String>('code') == 'C',
        );
        final lamp = catalog.singleWhere(
          (row) => row.read<String>('code') == 'L',
        );
        final cableId = cable.read<String>('id');
        final lampId = lamp.read<String>('id');
        await db.openShop('opening', 'Corner Shop', 5000000, [
          OpeningLine(cableId, 12, 30000),
          OpeningLine(lampId, 6, 100000),
        ]);
        await db.postTrade(
          operationId: 'purchase',
          sale: false,
          lines: [TradeLine(cableId, 5, 35000)],
        );
        final saleId = await db.postTrade(
          operationId: 'sale',
          sale: true,
          lines: [TradeLine(cableId, 2, 70000), TradeLine(lampId, 1, 150000)],
        );
        await db.customStatement(
          "UPDATE transactions SET local_day='2024-11-11', posted_at_utc='2024-11-11T10:30:00Z'",
        );
        final query = RedesignQueries(db);
        final home = await query.home(DateTime.utc(2024, 11, 11, 10, 30));
        final receipt = await query.receipt(saleId);
        final products = await db.products();

        final page = switch (screen) {
          'home' => Scaffold(
            appBar: AppBar(title: const BrandWordmark()),
            body: HomeRedesign(
              snapshot: home,
              business: 'Corner Shop',
              now: DateTime.utc(2024, 11, 11, 10, 30),
              onReports: () {},
              onSell: () {},
              onBuy: () {},
              onHistory: () {},
              onEntry: (_) {},
            ),
          ),
          'sell' || 'buy' || 'confirm_sale' => TradePage(
            db: db,
            sale: screen != 'buy',
            products: products,
            initialProduct: products.singleWhere(
              (row) => row.read<String>('id') == cableId,
            ),
          ),
          'receipt' => ReceiptScreen(db: db, transactionId: saleId),
          _ => Scaffold(
            appBar: AppBar(title: const Text('History')),
            body: HistoryRedesign(db: db, onEntry: (_) {}),
          ),
        };
        final capture = GlobalKey();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              profitVisibilityStoreProvider.overrideWithValue(
                _FixedProfitVisibility(),
              ),
            ],
            child: MaterialApp(
              theme: dark ? khataDarkTheme() : khataLightTheme(),
              builder: (_, child) =>
                  RepaintBoundary(key: capture, child: child!),
              home: page,
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (screen == 'receipt') {
          await tester.runAsync(() async {
            await precacheImage(
              const AssetImage('assets/branding/ledger-mark.png'),
              capture.currentContext!,
            );
          });
          await tester.pumpAndSettle();
        }

        if (screen == 'sell' || screen == 'confirm_sale') {
          await tester.enterText(
            find.widgetWithText(TextField, 'Search products'),
            'Desk Lamp',
          );
          await tester.pumpAndSettle();
          await tester.tap(find.widgetWithText(ProductResultTile, 'Desk Lamp'));
          FocusManager.instance.primaryFocus?.unfocus();
          await tester.pumpAndSettle();
          expect(find.byType(LineItemCard), findsNWidgets(2));
        }
        if (screen == 'buy') {
          final cost = find
              .descendant(
                of: find.byType(TradePriceField),
                matching: find.byType(TextField),
              )
              .first;
          await tester.enterText(cost, '375');
          FocusManager.instance.primaryFocus?.unfocus();
          await tester.pumpAndSettle();
          expect(find.byType(LineItemCard), findsOneWidget);
        }
        if (screen == 'confirm_sale') {
          await tester.tap(find.widgetWithText(FilledButton, 'Review sale'));
          await tester.pumpAndSettle();
          expect(find.byType(TradeReviewSheet), findsOneWidget);
        }
        if (screen == 'receipt') {
          expect(
            tester.widget<ReceiptCard>(find.byType(ReceiptCard)).data.number,
            receipt.number,
          );
        }

        expect(tester.takeException(), isNull);
        await expectLater(
          find.byKey(capture),
          matchesGoldenFile(
            'goldens/design_split/${screen}_${themeName}_200.png',
          ),
        );
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
}
