import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/cash_page.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/history_redesign.dart';
import 'package:smart_khata_app/app/reports_page.dart';
import 'package:smart_khata_app/data/shop_database.dart';

void main() {
  late ShopDatabase db;
  setUp(() async {
    db = ShopDatabase.testing(NativeDatabase.memory());
    await db.openShop('open', 'Shop', 5000000, []);
  });
  tearDown(() => db.close());
  testWidgets('expense form reviews cash and profit effects then posts', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push<void>(
                c,
                MaterialPageRoute(
                  builder: (_) => CashPage(db: db, kind: CashKind.expense),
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
      find.widgetWithText(TextField, 'Amount (PKR)'),
      '200',
    );
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Transport').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Reason / note'),
      'Local delivery',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Review entry'));
    await tester.pumpAndSettle();
    expect(find.text('PKR 49,800'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Profit change: '),
      150,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Profit change: '), findsOneWidget);
    expect(find.text('PKR −200'), findsWidgets);
    await tester.tap(find.text('Confirm entry'));
    await tester.pumpAndSettle();
    expect(await db.cash(), 4980000);
    expect((await db.report()).profit, -20000);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('entry detail cancels with a reason and exact inverse', (
    tester,
  ) async {
    final id = await db.postCash(
      operationId: 'expense',
      kind: CashKind.expense,
      amount: 20000,
      category: 'Transport',
      reason: 'Delivery',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push<void>(
                c,
                MaterialPageRoute(
                  builder: (_) => TransactionPage(db: db, id: id),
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
    expect(find.textContaining('Expense E'), findsOneWidget);
    await tester.tap(find.text('Cancel entry'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Cancellation reason'),
      'Wrong amount',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Cancel entry'));
    await tester.pumpAndSettle();
    expect(await db.cash(), 5000000);
    expect((await db.report()).profit, 0);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('reports and history filters fit 360dp at double text size', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final history in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: ReportsPage(
              key: ValueKey(history),
              db: db,
              history: history,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'CashPage strips FormatException prefix and ReviewPage renders error once',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: CashPage(db: db, kind: CashKind.expense),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Review entry'));
      await tester.pumpAndSettle();
      expect(find.textContaining('FormatException'), findsNothing);
      expect(
        find.text('Use a nonnegative amount with up to two decimals.'),
        findsOneWidget,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ReviewPage(
            title: 'Review',
            amountLabel: 'Amount',
            amount: 10000,
            rows: const {'Item': 'Test'},
            before: 50000,
            after: 40000,
            onConfirm: () async => throw StateError('Not enough cash.'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Not saved. Not enough cash.'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('Reports View transactions routes to HistoryRedesign', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: khataLightTheme(),
        home: ReportsPage(db: db),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('View transactions'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('View transactions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View transactions'));
    await tester.pumpAndSettle();
    expect(find.byType(HistoryRedesign), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Count cash shows live difference preview, hides expense categories, and preserves Cash before/after',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: CashPage(db: db, kind: CashKind.adjustment),
        ),
      );
      await tester.pumpAndSettle();

      // Expense category dropdown must be hidden on Count cash.
      expect(find.byType(DropdownButtonFormField<String>), findsNothing);

      final countField = find.widgetWithText(
        TextField,
        'Actual counted cash (PKR)',
      );
      await tester.enterText(countField, '50500');
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(countField).controller!.text, '50,500');
      expect(find.text('Current cash'), findsOneWidget);
      expect(find.text('Entered count'), findsOneWidget);
      expect(find.text('Difference'), findsOneWidget);
      expect(find.text('Surplus'), findsOneWidget);
      expect(find.text('PKR +500'), findsOneWidget);

      await tester.enterText(countField, '49200');
      await tester.pumpAndSettle();
      expect(find.text('Shortage'), findsOneWidget);
      expect(find.text('PKR −800'), findsOneWidget);

      await tester.enterText(countField, '50000');
      await tester.pumpAndSettle();
      expect(find.text('Matches current cash'), findsOneWidget);

      await tester.enterText(countField, '50500');
      await tester.enterText(
        find.widgetWithText(TextField, 'Reason / note'),
        'Evening count',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Review entry'));
      await tester.pumpAndSettle();
      expect(find.byType(ReviewPage), findsOneWidget);
      expect(find.text('Cash before'), findsOneWidget);
      expect(find.text('Cash after'), findsOneWidget);
      await tester.tap(find.text('Confirm entry'));
      await tester.pumpAndSettle();
      expect(await db.cash(), 5050000);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final kind in [
    CashKind.investment,
    CashKind.withdrawal,
    CashKind.income,
  ]) {
    testWidgets(
      '${kind.name} hides expense categories, formats money, and preserves Cash before/after',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: khataLightTheme(),
            home: CashPage(db: db, kind: kind),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(DropdownButtonFormField<String>), findsNothing);
        final amountField = find.widgetWithText(TextField, 'Amount (PKR)');
        await tester.enterText(amountField, '1500');
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(amountField).controller!.text, '1,500');
        await tester.enterText(
          find.widgetWithText(TextField, 'Reason / note'),
          'Test ${kind.name}',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Review entry'));
        await tester.pumpAndSettle();
        expect(find.byType(ReviewPage), findsOneWidget);
        expect(find.text('Cash before'), findsOneWidget);
        expect(find.text('Cash after'), findsOneWidget);
        await tester.tap(find.text('Confirm entry'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'Stock loss filters out zero-stock items, shows stock qty, and omits Cash before/after',
    (tester) async {
      await db.addProduct('USB Mouse', 'M', '', 70000, null);
      await db.addProduct('Empty Cable', 'C', '', 20000, null);
      final productsBefore = await db.products();
      final mouseId = productsBefore
          .firstWhere((p) => p.read<String>('name') == 'USB Mouse')
          .read<String>('id');
      await db.postExistingStock(
        operationId: 'seed-mouse',
        productId: mouseId,
        quantity: 5,
        unitCost: 40000,
      );
      final products = await db.products();

      await tester.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: CashPage(db: db, products: products),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      expect(find.text('USB Mouse (In stock 5)'), findsWidgets);
      expect(find.textContaining('Empty Cable'), findsNothing);
      await tester.tap(find.text('USB Mouse (In stock 5)').last);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'Quantity (pieces)'),
        '2',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Reason / note'),
        'Damaged box',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Review entry'));
      await tester.pumpAndSettle();
      expect(find.byType(ReviewPage), findsOneWidget);
      final review = tester.widget<ReviewPage>(find.byType(ReviewPage));
      expect(review.before, isNull);
      expect(review.after, isNull);
      expect(find.text('Cash before'), findsNothing);
      expect(find.text('Cash after'), findsNothing);
      await tester.tap(find.text('Confirm entry'));
      await tester.pumpAndSettle();
      expect(await db.cash(), 5000000);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Stock loss shows empty state when no products have stock', (
    tester,
  ) async {
    await db.addProduct('Empty Cable', 'C', '', 20000, null);
    final products = await db.products();
    await tester.pumpWidget(
      MaterialApp(
        theme: khataLightTheme(),
        home: CashPage(db: db, products: products),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No stock in hand'), findsOneWidget);
    final reviewBtn = tester.widget<PrimaryButton>(find.byType(PrimaryButton));
    expect(reviewBtn.onPressed, isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
