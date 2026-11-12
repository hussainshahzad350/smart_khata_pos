import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/customer_receipt.dart';
import 'package:smart_khata_app/app/reports_page.dart';
import 'package:smart_khata_app/data/shop_database.dart';
import 'package:smart_khata_app/data/trade.dart';

void main() {
  for (final scale in [1.0, 2.0]) {
    testWidgets(
      '31-item owner purchase detail stays safe and scrolls at $scale text',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final db = ShopDatabase.testing(NativeDatabase.memory());
        await db.openShop('open', 'Receipt shop', 100000000, []);
        for (var i = 0; i < 31; i++) {
          await db.addProduct(
            'Long product name with model $i',
            'P$i',
            '',
            70000,
            null,
          );
        }
        final products = await db.products();
        final lines = [
          for (var i = 0; i < products.length; i++)
            TradeLine(products[i].read<String>('id'), i + 1, 10001 + i),
        ];
        final subtotal = lines.fold<int>(
          0,
          (sum, line) => sum + line.quantity * line.price,
        );
        const freight = 3123;
        final id = await db.postTrade(
          operationId: 'buy',
          sale: false,
          lines: lines,
          freight: freight,
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: khataLightTheme(),
            home: TransactionPage(db: db, id: id),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(ReceiptCard), findsNothing);
        expect(find.text('Accounting details'), findsNothing);
        expect(find.text('Profit effect'), findsNothing);
        await tester.scrollUntilVisible(
          find.text('Total'),
          400,
          maxScrolls: 100,
        );
        await tester.pumpAndSettle();
        final totalRow = tester.widget<MoneyRow>(
          find
              .ancestor(of: find.text('Total'), matching: find.byType(MoneyRow))
              .first,
        );
        expect(totalRow.amount, subtotal + freight);
        expect(tester.takeException(), isNull);
        expect(find.text('Accounting details'), findsNothing);
        expect(find.text('Profit effect'), findsNothing);
        await tester.pumpWidget(const SizedBox());
        await db.close();
      },
    );
  }

  test(
    'report separates existing stock from cash and respects reversal dates',
    () async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.openShop('open', 'Shop', 5000000, []);
      await db.addProduct('Cable', 'C', '', 70000, null);
      final product = (await db.products()).single.read<String>('id');
      await db.postCash(
        operationId: 'cash',
        kind: CashKind.investment,
        amount: 100000,
        category: 'Capital',
        reason: 'Owner cash',
      );
      final stock = await db.postExistingStock(
        operationId: 'stock',
        productId: product,
        quantity: 3,
        unitCost: 20000,
      );
      await db.customStatement(
        'UPDATE transactions SET local_day=? WHERE id=?',
        ['2026-11-05', stock],
      );
      expect(await db.contributedStock(), 60000);
      expect((await db.report()).amounts['investment_paisa'], 160000);
      final reversal = await db.cancelLatest(
        operationId: 'reverse',
        originalId: stock,
        reason: 'Wrong stock',
      );
      await db.customStatement(
        'UPDATE transactions SET local_day=? WHERE id=?',
        ['2026-11-06', reversal],
      );
      expect(await db.contributedStock(), 0);
      expect(
        await db.contributedStock(from: '2026-11-05', to: '2026-11-05'),
        60000,
      );
      expect(
        await db.contributedStock(from: '2026-11-06', to: '2026-11-06'),
        -60000,
      );
      expect((await db.report()).amounts['investment_paisa'], 100000);
    },
  );
}
