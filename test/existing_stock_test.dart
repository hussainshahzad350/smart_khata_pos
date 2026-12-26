import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/app.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/existing_stock_page.dart';
import 'package:smart_khata_app/app/reports_page.dart';
import 'package:smart_khata_app/data/shop_database.dart';
import 'package:smart_khata_app/data/trade.dart';

void main() {
  late ShopDatabase db;
  late String product;
  setUp(() async {
    db = ShopDatabase.testing(NativeDatabase.memory());
    await db.addProduct('Mouse', 'M', '', 70000, null);
    product = (await db.products()).single.read<String>('id');
    await db.openShop('open', 'Shop', 5000000, []);
  });
  tearDown(() => db.close());

  Future<String> add({String op = 'stock', int q = 10, int cost = 40050}) =>
      db.postExistingStock(
        operationId: op,
        productId: product,
        quantity: q,
        unitCost: cost,
        note: 'Skipped during setup',
      );

  test(
    'skipped inventory adds capital, preserves cash and supports retry/cancellation',
    () async {
      final id = await add();
      expect(await add(), id);
      expect(await db.cash(), 5000000);
      expect(await db.stock(), 400500);
      expect((await db.products()).single.read<int>('quantity'), 10);
      final report = await db.report();
      expect(report.amounts['investment_paisa'], 400500);
      expect(report.profit, 0);
      expect(report.cashChange, 5000000);
      expect((await db.history()).length, 2);
      await db.cancelLatest(
        operationId: 'cancel',
        originalId: id,
        reason: 'Wrong quantity',
      );
      expect(await db.stock(), 0);
      expect(await db.cash(), 5000000);
      expect((await db.report()).amounts['investment_paisa'], 0);
      await db.verifyLedger();
    },
  );

  test(
    'existing inventory uses weighted cost, preserves past costs and cancels in order',
    () async {
      await db.postTrade(
        operationId: 'buy',
        sale: false,
        lines: [TradeLine(product, 2, 10000)],
      );
      final addition = await add(q: 2, cost: 30000);
      expect(await db.stock(), 80000);
      final sale = await db.postTrade(
        operationId: 'sell',
        sale: true,
        lines: [TradeLine(product, 1, 70000)],
      );
      expect((await db.transactionHeader(sale)).read<int>('cogs_paisa'), 20000);
      expect(await db.stock(), 60000);
      await expectLater(
        db.cancelLatest(
          operationId: 'stale',
          originalId: addition,
          reason: 'Wrong',
        ),
        throwsStateError,
      );
      await db.cancelLatest(
        operationId: 'undo-sale',
        originalId: sale,
        reason: 'Wrong',
      );
      await db.cancelLatest(
        operationId: 'undo-add',
        originalId: addition,
        reason: 'Wrong',
      );
      expect(await db.stock(), 20000);
      expect(await db.cash(), 4980000);
      await db.verifyLedger();
    },
  );

  test(
    'invalid quantity, cost, archived product and overflow leave no entries',
    () async {
      for (final args in [
        (0, 10),
        (-1, 10),
        (1, -1),
        (2, 9223372036854775807),
      ]) {
        await expectLater(add(q: args.$1, cost: args.$2), throwsA(anything));
      }
      await db.archive(product);
      await expectLater(add(), throwsStateError);
      expect((await db.history()).length, 1);
      expect(await db.stock(), 0);
      expect(await db.cash(), 5000000);
    },
  );

  test(
    'failure after header insertion rolls back and can retry safely',
    () async {
      await db.customStatement(
        "CREATE TRIGGER fail_stock BEFORE INSERT ON stock_movements BEGIN SELECT RAISE(ABORT, 'injected'); END",
      );
      await expectLater(add(), throwsA(anything));
      expect((await db.history()).length, 1);
      expect((await db.products()).single.read<int>('quantity'), 0);
      await db.customStatement('DROP TRIGGER fail_stock');
      await add();
      expect(await db.stock(), 400500);
      await db.verifyLedger();
    },
  );

  test('zero-cost pieces can be sold and reversed exactly', () async {
    final id = await add(cost: 0);
    expect((await db.products()).single.read<int>('quantity'), 10);
    expect(await db.stock(), 0);
    await db.cancelLatest(
      operationId: 'cancel-zero',
      originalId: id,
      reason: 'Wrong',
    );
    expect((await db.products()).single.read<int>('quantity'), 0);
    await db.verifyLedger();
  });

  Future<void> tap(WidgetTester tester, String label) async {
    if (find.text(label).evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        find.text(label),
        200,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await tester.ensureVisible(find.text(label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  Future<void> mount(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const SmartKhataApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Stock menu adds missing inventory only after review and labels history',
    (tester) async {
      await mount(tester);
      await tester.tap(find.widgetWithText(NavigationDestination, 'Stock'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Stock options'));
      await tester.pumpAndSettle();
      await tap(tester, 'Add existing stock');
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mouse').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Quantity (pieces)'),
        '3',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Cost per piece (PKR)'),
        '1250.50',
      );
      expect(
        tester
            .widget<TextField>(
              find.widgetWithText(TextField, 'Cost per piece (PKR)'),
            )
            .controller!
            .text,
        '1,250.50',
      );
      await tap(tester, 'Review existing stock');
      expect(find.byType(ReviewPage), findsOneWidget);
      expect(await db.stock(), 0);
      final review = tester.widget<ReviewPage>(find.byType(ReviewPage));
      expect(review.before, isNull);
      expect(review.after, isNull);
      expect(find.text('Cash before'), findsNothing);
      expect(find.text('Cash after'), findsNothing);
      expect(review.amount, 375150);
      await tap(tester, 'Back to edit');
      expect(
        tester
            .widget<TextField>(
              find.widgetWithText(TextField, 'Quantity (pieces)'),
            )
            .controller!
            .text,
        '3',
      );
      await tap(tester, 'Review existing stock');
      await tap(tester, 'Confirm existing stock');
      expect(find.text('Existing stock added'), findsOneWidget);
      expect(await db.stock(), 375150);
      expect(await db.cash(), 5000000);
      expect((await db.report()).profit, 0);
      await tap(tester, 'View in History');
      expect(find.textContaining('Existing stock added T'), findsOneWidget);
      expect(find.text('Total'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'existing stock form fits 360dp at ${scale}x and adds a new product',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await mount(tester);
        tester
            .state<NavigatorState>(find.byType(Navigator).first)
            .push(
              MaterialPageRoute<void>(
                builder: (_) => ExistingStockPage(db: db, products: const []),
              ),
            );
        await tester.pumpAndSettle();
        await tap(tester, 'Add product');
        await tester.enterText(
          find.widgetWithText(TextField, 'Product name'),
          'Cable',
        );
        await tap(tester, 'Save product');
        expect(find.text('Cable'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'stock cancellation links back to its original without exposing valuation',
    (tester) async {
      final id = await add();
      final reversal = await db.cancelLatest(
        operationId: 'reverse',
        originalId: id,
        reason: 'Wrong',
      );
      await mount(tester);
      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .push(
            MaterialPageRoute<void>(
              builder: (_) => TransactionPage(db: db, id: reversal),
            ),
          );
      await tester.pumpAndSettle();
      await tap(tester, 'View original entry');
      expect(find.text('Cancelled'), findsOneWidget);
      expect(find.text('Total'), findsNothing);
      expect(find.byType(ExistingStockPage), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'ExistingStockPage formats errors cleanly and pluralizes 1 piece in review',
    (tester) async {
      final products = await db.products();
      await tester.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: ExistingStockPage(
            db: db,
            products: products,
            initialProductId: product,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tap(tester, 'Review existing stock');
      expect(find.textContaining('FormatException'), findsNothing);
      expect(
        find.text('Use a nonnegative amount with up to two decimals.'),
        findsOneWidget,
      );

      await tester.enterText(
        find.widgetWithText(TextField, 'Quantity (pieces)'),
        '1',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Cost per piece (PKR)'),
        '500',
      );
      await tap(tester, 'Review existing stock');
      expect(find.text('1 piece'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
