import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/app.dart';
import 'package:smart_khata_app/data/shop_database.dart';
import 'package:smart_khata_app/data/trade.dart';

void main() {
  testWidgets(
    'populated v4 tabs scroll without overflow at 360dp and 200 percent',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final db = ShopDatabase.testing(NativeDatabase.memory());
      await db.addProduct('USB Mouse', 'M', 'Accessories', 70000, 5);
      final id = (await db.products()).single.read<String>('id');
      await db.openShop('open', 'Layout test shop', 5000000, []);
      await db.postTrade(
        operationId: 'buy',
        sale: false,
        lines: [TradeLine(id, 20, 50000)],
      );
      await db.postTrade(
        operationId: 'sale',
        sale: true,
        lines: [TradeLine(id, 5, 70000)],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: const SmartKhataApp(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Sell'), 150, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(find.text('Sell').hitTestable(), findsOneWidget);
      expect(find.text('Buy').hitTestable(), findsOneWidget);
      for (final name in ['Home', 'Stock', 'Cash', 'History', 'More']) {
        await tester.tap(find.widgetWithText(NavigationDestination, name));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: name);
        if (name == 'Stock') {
          final list = find.byType(ListView).first;
          final add = find.widgetWithText(FilledButton, 'Add product');
          expect(add.hitTestable(), findsOneWidget);
          expect(
            tester.getRect(list).bottom,
            lessThanOrEqualTo(tester.getRect(add).top),
            reason: 'Add product must not cover the scrollable product list',
          );
        }
        for (var i = 0; i < 6; i++) {
          await tester.drag(
            find.byType(Scrollable).first,
            const Offset(0, -300),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$name scroll $i');
        }
      }
      await tester.pumpWidget(const SizedBox());
      await db.close();
    },
  );
}

