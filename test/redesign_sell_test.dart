import 'package:smart_khata_app/app/redesign_widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:smart_khata_app/app/app.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/trade_page.dart';
import 'package:smart_khata_app/data/shop_database.dart';

void main() {
  testWidgets('double-tapping Confirm commits exactly one sale in Drift', (
    t,
  ) async {
    final db = ShopDatabase.testing(NativeDatabase.memory());
    addTearDown(db.close);
    await db.addProduct('Cable', 'C', '', 20000, null);
    final products = await db.products();
    await db.openShop('opening', 'Shop', 100000, [
      OpeningLine(products.single.read<String>('id'), 3, 10000),
    ]);
    await t.pumpWidget(
      MaterialApp(
        theme: khataLightTheme(),
        home: TradePage(
          db: db,
          sale: true,
          products: await db.products(),
          initialProduct: (await db.products()).single,
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Review sale'));
    await t.pumpAndSettle();
    expect(find.textContaining('Profit'), findsNothing);
    expect(find.textContaining('Cash before'), findsNothing);
    expect(find.text('Subtotal'), findsNothing);
    await t.tap(find.widgetWithText(FilledButton, 'Confirm sale'));
    await t.tap(find.widgetWithText(FilledButton, 'Confirm sale'));
    await t.pumpAndSettle();
    expect(
      (await db.history())
          .where((h) => h.read<String>('type') == 'SALE')
          .length,
      1,
    );
    expect(await db.cash(), 120000);
    expect(await db.stock(), 20000);
    await db.verifyLedger();
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('stock limit blocks typing and disables plus', (t) async {
    final db = ShopDatabase.testing(NativeDatabase.memory());
    addTearDown(db.close);
    await db.addProduct('Cable', 'C', '', 20000, null);
    final p = (await db.products()).single;
    await db.openShop('open', 'Shop', 100000, [
      OpeningLine(p.read<String>('id'), 1, 10000),
    ]);
    await t.pumpWidget(
      MaterialApp(
        theme: khataLightTheme(),
        home: TradePage(
          db: db,
          sale: true,
          products: await db.products(),
          initialProduct: (await db.products()).single,
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(
      t
          .widget<IconButton>(
            find.byWidgetPredicate(
              (w) => w is IconButton && w.tooltip == 'Increase quantity',
            ),
          )
          .onPressed,
      isNull,
    );
    await t.enterText(
      find
          .descendant(
            of: find.byType(QuantityStepper),
            matching: find.byType(TextField),
          )
          .first,
      '2',
    );
    await t.pumpAndSettle();
    expect(find.text('Only 1 piece in stock'), findsWidgets);
    expect(
      t
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Review sale'),
          )
          .onPressed,
      isNull,
    );
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('Done returns Home when the sale starts from another tab', (
    t,
  ) async {
    final db = ShopDatabase.testing(NativeDatabase.memory());
    addTearDown(db.close);
    await db.addProduct('Cable', 'C', '', 20000, null);
    final p = (await db.products()).single;
    await db.openShop('open', 'Shop', 100000, [
      OpeningLine(p.read<String>('id'), 2, 10000),
    ]);
    final current = (await db.products()).single;
    await t.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const SmartKhataApp(),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(NavigationDestination, 'Stock'));
    await t.pumpAndSettle();
    t
        .state<NavigatorState>(find.byType(Navigator).first)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => TradePage(
              db: db,
              sale: true,
              products: const [],
              initialProduct: current,
            ),
          ),
        );
    await t.pumpAndSettle();
    await t.tap(find.text('Review sale'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Confirm sale'));
    await t.pumpAndSettle();
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    expect(
      t.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      0,
    );
    await t.pumpWidget(const SizedBox());
  });
}
