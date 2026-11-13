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
      'home_info',
      'splash',
      'sell_empty',
      'search',
      'receipt_one',
      'receipt_one_cancelled',
      'receipt_six',
      'receipt_six_cancelled',
      'sell',
      'buy',
      'confirm_sale',
      'receipt',
      'history',
    ]) {
      for (final (width, scale) in [(360.0, 1.0), (360.0, 2.0), (320.0, 2.0)]) {
        testWidgets('$screen at 360x800, $themeName, scale $scale', (
          tester,
        ) async {
          tester.view.physicalSize = Size(width, 800);
          tester.view.devicePixelRatio = 1;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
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
            'splash' => const BrandSplash(),
            'home' || 'home_info' => Scaffold(
              appBar: AppBar(title: const BrandWordmark()),
              body: HomeRedesign(
                snapshot: home,
                business: 'Corner Shop',
                now: DateTime.utc(2024, 11, 11, 10, 30),
                info: screen == 'home_info'
                    ? 'Backup overdue. No backup yet'
                    : null,
                onInfo: () {},
                onReports: () {},
                onSell: () {},
                onBuy: () {},
                onHistory: () {},
                onEntry: (_) {},
              ),
            ),
            'sell_empty' ||
            'search' => TradePage(db: db, sale: true, products: products),
            'sell' || 'buy' || 'confirm_sale' => TradePage(
              db: db,
              sale: screen != 'buy',
              products: products,
              initialProduct: products.singleWhere(
                (row) => row.read<String>('id') == cableId,
              ),
            ),
            'receipt' => ReceiptScreen(db: db, transactionId: saleId),
            _ when screen.startsWith('receipt_') => Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ReceiptCard(
                  data: ReceiptData(
                    shop: receipt.shop,
                    number: receipt.number,
                    date: receipt.date,
                    time: receipt.time,
                    items: List.generate(
                      screen.contains('six') ? 6 : 1,
                      (i) => receipt.items[i % receipt.items.length],
                    ),
                    total: screen.contains('six')
                        ? receipt.total * 3
                        : receipt.items.first.amount,
                    cancelled: screen.endsWith('cancelled'),
                  ),
                ),
              ),
            ),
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
          await tester.runAsync(() async {
            await precacheImage(
              const AssetImage('assets/branding/ledger-mark.png'),
              capture.currentContext!,
            );
          });
          await tester.pumpAndSettle();

          if (screen == 'search') {
            await tester.enterText(
              find.widgetWithText(TextField, 'Search products'),
              'Desk',
            );
            await tester.pumpAndSettle();
            expect(find.byType(ProductResultTile), findsOneWidget);
          }
          if (screen == 'sell' || screen == 'confirm_sale') {
            await tester.enterText(
              find.widgetWithText(TextField, 'Search products'),
              'Desk Lamp',
            );
            await tester.pumpAndSettle();
            await tester.tap(
              find.widgetWithText(ProductResultTile, 'Desk Lamp'),
            );
            FocusManager.instance.primaryFocus?.unfocus();
            await tester.pumpAndSettle();
            expect(find.byType(LineItemCard), findsNWidgets(2));
            if (screen == 'sell') {
              final quantity = find.descendant(
                of: find.byType(QuantityStepper).first,
                matching: find.byType(TextField),
              );
              await tester.enterText(quantity, '15');
              FocusManager.instance.primaryFocus?.unfocus();
              await tester.pumpAndSettle();
            }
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
          if (width == 360) {
            await expectLater(
              find.byKey(capture),
              matchesGoldenFile(
                'goldens/visual_v1/${screen}_${themeName}_${(scale * 100).round()}.png',
              ),
            );
          }
          await tester.pumpWidget(const SizedBox());
        });
      }
    }
  }
}
