import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/app.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/redesign_widgets.dart';
import 'package:smart_khata_app/app/entry_card.dart';
import 'package:smart_khata_app/app/reports_page.dart';
import 'package:smart_khata_app/app/trade_page.dart';
import 'package:smart_khata_app/data/shop_database.dart';
import 'package:smart_khata_app/data/trade.dart';

void main() {
  late ShopDatabase db;
  setUp(() => db = ShopDatabase.testing(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<String> fixture() async {
    await db.addProduct('USB Mouse', 'M', 'Accessories', 70000, 1);
    final id = (await db.products()).single.read<String>('id');
    await db.openShop('opening', 'Shop', 5000000, [OpeningLine(id, 3, 50000)]);
    return id;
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

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  Future<void> sell(WidgetTester tester) async {
    await tap(tester, 'Sell');
    await tester.enterText(
      find.widgetWithText(TextField, 'Search products'),
      'Mouse',
    );
    await tester.pumpAndSettle();
    await tap(tester, 'USB Mouse');
    await tap(tester, 'Review sale');
    await tap(tester, 'Confirm sale');
    expect(find.text('Sale saved'), findsOneWidget);
  }

  for (final destination in ['tab', 'route']) {
    testWidgets('Undo is dismissed on $destination navigation', (tester) async {
      await fixture();
      await mount(tester);
      await sell(tester);
      await tap(tester, 'Done');
      if (destination == 'tab') {
        await tester.tap(find.widgetWithText(NavigationDestination, 'Stock'));
      } else {
        tester
            .state<NavigatorState>(find.byType(Navigator).first)
            .push(
              MaterialPageRoute<void>(
                builder: (_) => const Scaffold(body: Text('Next screen')),
              ),
            );
      }
      await tester.pumpAndSettle();
      expect(find.text('Undo'), findsNothing);
      expect(find.text('Sale saved'), findsNothing);
      expect(await db.cash(), 5070000);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('Home and History show sale product names', (tester) async {
    final id = await fixture();
    await db.postTrade(
      operationId: 'sale',
      sale: true,
      lines: [TradeLine(id, 2, 70000)],
    );
    await mount(tester);
    expect(find.text('USB Mouse'), findsOneWidget);
    expect(find.text('SALES TODAY'), findsOneWidget);
    final amount = tester.widget<AmountText>(find.byType(AmountText).first);
    expect(amount.amount, 5140000);
    await tester.tap(find.widgetWithText(NavigationDestination, 'History'));
    await tester.pumpAndSettle();
    expect(find.text('USB Mouse'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'older entry explains the cancellation order and opens the latest',
    (tester) async {
      final id = await fixture();
      final loss = await db.postStockLoss(
        operationId: 'loss',
        productId: id,
        quantity: 1,
        reason: 'Damaged display piece',
      );
      await db.postCash(
        operationId: 'withdraw',
        kind: CashKind.withdrawal,
        amount: 5000,
        category: 'Personal',
        reason: 'Household',
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: TransactionPage(db: db, id: loss),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Go to T001'), 200);
      expect(
        find.text('Only the latest entry can be cancelled. Cancel T001 first.'),
        findsOneWidget,
      );
      await tap(tester, 'Go to T001');
      expect(find.textContaining('Owner withdrawal'), findsWidgets);
      expect(find.widgetWithText(TextButton, 'Cancel entry'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'freight folds away without losing its value or changing the total',
    (tester) async {
      await fixture();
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
      expect(find.widgetWithText(TextField, 'Freight (PKR)'), findsNothing);
      await tester.enterText(
        find
            .descendant(
              of: find.byType(TradePriceField),
              matching: find.byType(TextField),
            )
            .first,
        '500',
      );
      await tap(tester, 'More details');
      await tester.enterText(
        find.widgetWithText(TextField, 'Freight (PKR)'),
        '12.50',
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<StickyTotalBar>(find.byType(StickyTotalBar)).total,
        51250,
      );
      await tap(tester, 'More details');
      expect(find.widgetWithText(TextField, 'Freight (PKR)'), findsNothing);
      expect(find.textContaining('Included in stock'), findsNothing);
      await tap(tester, 'More details');
      expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, 'Freight (PKR)'))
            .controller!
            .text,
        '12.50',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Freight (PKR)'),
        'bad',
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        tester.widget<StickyTotalBar>(find.byType(StickyTotalBar)).onReview,
        isNotNull, // Invalid characters are rejected; the valid draft is kept.
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'skip optional welcome name has separate setup actions at ${scale}x',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await mount(tester);
        await tester.showKeyboard(
          find.widgetWithText(TextField, 'Shop name (optional)'),
        );
        await tap(tester, 'Set up my shop');
        expect(find.text('Opening setup'), findsOneWidget);
        expect(find.byType(NavigationBar), findsNothing);
        expect(find.text('Restore a backup'), findsNothing);
        expect(tester.testTextInput.isVisible, isFalse);
        final addStock = find.widgetWithText(
          TextButton,
          'Add product for existing stock',
        );
        await tester.scrollUntilVisible(
          addStock,
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        final review = find.widgetWithText(
          PrimaryButton,
          'Review opening balances',
        );
        expect(
          tester.getRect(addStock).overlaps(tester.getRect(review)),
          isFalse,
        );
        expect(tester.takeException(), isNull);
        tester.state<NavigatorState>(find.byType(Navigator).first).pop();
        await tester.pumpAndSettle();
        expect(find.text('Set up my shop'), findsOneWidget);
        expect(await db.isOpen(), isFalse);
        expect(await db.history(), isEmpty);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  test(
    'activity summary includes quantities and handles multiple products',
    () async {
      final first = await fixture();
      await db.addProduct('Cable', 'C', '', 10000, null);
      await db.addProduct('Charger', 'CH', '', 20000, null);
      final products = await db.products();
      final second = products
          .firstWhere((p) => p.read<String>('name') == 'Cable')
          .read<String>('id');
      final third = products
          .firstWhere((p) => p.read<String>('name') == 'Charger')
          .read<String>('id');
      final purchase = await db.postTrade(
        operationId: 'multi',
        sale: false,
        lines: [
          TradeLine(first, 2, 50000),
          TradeLine(second, 5, 5000),
          TradeLine(third, 3, 10000),
        ],
      );
      final preview = (await entryItemSummaries(db))[purchase]!;
      expect(preview, contains('3 × Charger'));
      expect(preview, contains('5 × Cable'));
      expect(preview, contains('+1 more product'));
    },
  );
}
