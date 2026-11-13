import 'package:smart_khata_app/app/redesign_widgets.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/trade_page.dart';
import 'package:smart_khata_app/app/trade_review_sheet.dart';
import 'package:smart_khata_app/data/shop_database.dart';

void main() {
  testWidgets('purchase entry reviews full payment and commits stock', (
    tester,
  ) async {
    final db = ShopDatabase.testing(NativeDatabase.memory());
    await db.addProduct('Mouse', 'M', '', 70000, null);
    await db.openShop('open', 'Shop', 5000000, []);
    final products = await db.products();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            body: FilledButton(
              onPressed: () => Navigator.push<void>(
                c,
                MaterialPageRoute(
                  builder: (_) =>
                      TradePage(db: db, sale: false, products: products),
                ),
              ),
              child: const Text('Start'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Search products'),
      'Mouse',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ProductResultTile, 'Mouse'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find
          .descendant(
            of: find.byType(QuantityStepper),
            matching: find.byType(TextField),
          )
          .first,
      '20',
    );
    await tester.enterText(
      find
          .descendant(
            of: find.byType(TradePriceField),
            matching: find.byType(TextField),
          )
          .first,
      '500',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Review purchase'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Review purchase'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TradeReviewSheet>(find.byType(TradeReviewSheet)).total,
      1000000,
    );
    await tester.ensureVisible(
      find.widgetWithText(FilledButton, 'Confirm purchase'),
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm purchase'));
    await tester.pumpAndSettle();
    expect(await db.cash(), 4000000);
    expect(await db.stock(), 1000000);
    await tester.pumpWidget(const SizedBox());
    await db.close();
  });
}
