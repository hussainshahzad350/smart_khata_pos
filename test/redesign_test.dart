import 'package:smart_khata_app/app/redesign_widgets.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/trade_page.dart';
import 'package:smart_khata_app/data/shop_database.dart';

void main() {
  testWidgets(
    'cash changing after Review rejects purchase and retains the draft',
    (tester) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      await db.addProduct('Mouse', 'M', '', 70000, null);
      await db.openShop('open', 'Shop', 5000000, []);
      final products = await db.products();
      await tester.pumpWidget(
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
      await tester.tap(find.text('Review purchase'));
      await tester.pumpAndSettle();
      await db.postCash(
        operationId: 'concurrent',
        kind: CashKind.withdrawal,
        amount: 4500000,
        category: 'Owner',
        reason: 'Changed after review',
      );
      await tester.ensureVisible(
        find.widgetWithText(FilledButton, 'Confirm purchase'),
      );
      await tester.ensureVisible(
        find.widgetWithText(FilledButton, 'Confirm purchase'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Confirm purchase'));
      await tester.pumpAndSettle();
      expect(find.textContaining("Purchase wasn't saved."), findsOneWidget);
      expect(find.text('Purchase saved'), findsNothing);
      expect(find.text('Not enough cash. Available PKR 5,000'), findsOneWidget);
      expect(await db.cash(), 500000);
      expect(await db.stock(), 0);
      expect((await db.history()).length, 2);
      await tester.ensureVisible(find.text('Back to edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Back to edit'));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(FilledButton, 'Confirm purchase'),
        findsNothing,
      );
      expect(
        tester
            .widget<TextField>(
              find
                  .descendant(
                    of: find.byType(QuantityStepper),
                    matching: find.byType(TextField),
                  )
                  .first,
            )
            .controller!
            .text,
        '20',
      );
      expect(
        tester
            .widget<TextField>(
              find
                  .descendant(
                    of: find.byType(TradePriceField),
                    matching: find.byType(TextField),
                  )
                  .first,
            )
            .controller!
            .text,
        '500',
      );
      await tester.pumpWidget(const SizedBox());
      await db.close();
    },
  );
}
