import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/trade_page.dart';
import 'package:smart_khata_app/data/shop_database.dart';
import 'package:smart_khata_app/data/trade.dart';

void main() {
  testWidgets(
    'Buy creates a product inline, keeps cost blank, and guards cash',
    (t) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.openShop('open', 'Shop', 10000, []);
      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: TradePage(db: db, sale: false, products: const []),
        ),
      );
      await t.pumpAndSettle();
      await t.enterText(
        find.widgetWithText(TextField, 'Search products'),
        'New cable',
      );
      await t.pumpAndSettle();
      await t.tap(find.text("Add 'New cable' as new product"));
      await t.pumpAndSettle();
      await t.enterText(
        find.widgetWithText(TextField, 'Default sale price (PKR)'),
        '200',
      );
      await t.tap(find.widgetWithText(FilledButton, 'Add product'));
      await t.pumpAndSettle();
      expect((await db.products()).single.read<String>('name'), 'New cable');
      final cost = find
          .descendant(
            of: find.byType(TradePriceField),
            matching: find.byType(TextField),
          )
          .first;
      expect(t.widget<TextField>(cost).controller!.text, isEmpty);
      await t.enterText(cost, '101');
      await t.pumpAndSettle();
      expect(find.text('Not enough cash. Available PKR 100'), findsOneWidget);
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Review purchase'),
            )
            .onPressed,
        isNull,
      );
      final id = (await db.products()).single.read<String>('id');
      await expectLater(
        db.postTrade(
          operationId: 'over',
          sale: false,
          lines: [TradeLine(id, 1, 10100)],
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'Not enough cash. Available PKR 100',
          ),
        ),
      );
      expect(await db.stock(), 0);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Buy search marks already-added product In cart without offering new product',
    (t) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.addProduct('HDMI Cable', 'HD1', 'Cables', 35000, null);
      await db.openShop('open', 'Shop', 100000, []);
      final products = await db.products();
      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: TradePage(
            db: db,
            sale: false,
            products: products,
            initialProduct: products.single,
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.enterText(
        find.widgetWithText(TextField, 'Search products'),
        'HDMI Cable',
      );
      await t.pumpAndSettle();
      expect(find.text('In cart'), findsOneWidget);
      expect(find.text("Add 'HDMI Cable' as new product"), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );
}
