import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/redesign_models.dart';
import 'package:smart_khata_app/app/reports_page.dart';
import 'package:smart_khata_app/app/trade_page.dart';
import 'package:smart_khata_app/app/transaction_detail.dart';
import 'package:smart_khata_app/data/shop_database.dart';
import 'package:smart_khata_app/data/trade.dart';

Widget _wrap(Widget child) => ProviderScope(
  child: MaterialApp(theme: khataLightTheme(), home: child),
);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late ShopDatabase db;
  late String cableId;

  setUp(() async {
    db = ShopDatabase.testing(NativeDatabase.memory());
    await db.addProduct('Cable', 'CAB1', 'Cables', 100000, 1); // Sale PKR 1,000
    cableId = (await db.products()).single.read<String>('id');
    // Opening: PKR 2,000 cash + 5 cables @ PKR 600 (PKR 3,000 stock).
    await db.openShop('op-open', 'Smart Khata Test', 200000, [
      OpeningLine(cableId, 5, 60000),
    ]);
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets(
    'Walk-in sale defaults to Walk-in (Cash sale) with no Paid now field',
    (tester) async {
      final products = await db.products();
      await tester.pumpWidget(
        _wrap(TradePage(db: db, sale: true, products: products)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Walk-in (Cash sale)'), findsOneWidget);
      expect(find.text('Paid now'), findsNothing);
    },
  );

  testWidgets(
    'Account-linked full udhaar Buy works with inline + New account creation and low cash',
    (tester) async {
      // Empty cash drawer to prove full udhaar Buy ignores total cash check.
      await db.postCash(
        operationId: 'empty',
        kind: CashKind.withdrawal,
        amount: await db.cash(),
        category: 'Owner',
        reason: 'Withdraw all',
      );
      expect(await db.cash(), 0);

      final products = await db.products();
      await tester.pumpWidget(
        _wrap(TradePage(db: db, sale: false, products: products)),
      );
      await tester.pumpAndSettle();

      // Open account picker -> tap New -> create Bilal Supplier.
      await tester.tap(find.text('Walk-in (Cash purchase)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Name *'),
        'Bilal Supplier',
      );
      await tester.tap(find.text('Save account'));
      await tester.pumpAndSettle();

      // Newly created account is immediately selected; Paid now stays hidden until an item is added.
      expect(find.text('Bilal Supplier'), findsOneWidget);
      expect(find.text('Paid now'), findsNothing);

      // Add a product and verify Paid now appears below ITEMS.
      await tester.enterText(find.byType(TextField).first, 'Cable');
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Cable').last);
      await tester.pumpAndSettle();
      expect(find.text('Paid now'), findsOneWidget);
      expect(find.text('Full udhaar'), findsOneWidget);
      expect(find.text('Checking cash'), findsNothing);

      // Enter a unit cost for the added product (draft requires a price > 0).
      await tester.enterText(find.byType(TextField).at(2), '80');
      await tester.pumpAndSettle();

      // Full udhaar (paidPaisa == 0) enables Review purchase without drawer cash check.
      await tester.tap(find.text('Full udhaar'));
      await tester.pumpAndSettle();
      expect(find.text('Checking cash'), findsNothing);
      final udhaarBtn = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Review purchase'),
      );
      expect(udhaarBtn.onPressed, isNotNull);
    },
  );

  testWidgets(
    'TransactionDetail shows Account / Paid now / On account and 2-option return toggle',
    (tester) async {
      final aliId = await db.createAccount(name: 'Ali');
      final saleId = await db.postTrade(
        operationId: 'u-sale',
        sale: true,
        lines: [TradeLine(cableId, 2, 100000)],
        accountId: aliId,
        paidPaisa: 50000,
      );

      await tester.pumpWidget(
        _wrap(TransactionDetailScreen(db: db, id: saleId)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Account: Ali'), findsOneWidget);
      expect(find.text('Paid now'), findsOneWidget);
      expect(find.text('On account'), findsOneWidget);

      // Open return sheet -> defaults to Adjust account balance since Ali owes PKR 1,500.
      await tester.tap(find.text('Return items'));
      await tester.pumpAndSettle();

      expect(find.text('Adjust account balance'), findsOneWidget);
      expect(find.text('Refund cash'), findsOneWidget);
      expect(find.textContaining('Cash refund: PKR 0'), findsOneWidget);

      // Switch to Refund cash -> updates preview text.
      await tester.tap(find.text('Refund cash'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Account unchanged'), findsOneWidget);
    },
  );

  testWidgets(
    'Reports Current shop value reflects Receivables and Payables without changing Profit',
    (tester) async {
      final aliId = await db.createAccount(
        name: 'Ali',
        openingBalancePaisa: 100000,
      ); // +1,000
      final bilalId = await db.createAccount(
        name: 'Bilal',
        openingBalancePaisa: -40000,
      ); // -400
      expect(aliId, isNotEmpty);
      expect(bilalId, isNotEmpty);

      // Opening was Cash 2,000 + Stock 3,000 = 5,000.
      // With Receivables +1,000 and Payables -400 -> Current shop value = PKR 5,600. Profit = PKR 0.
      await tester.pumpWidget(_wrap(ReportsPage(db: db)));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Closing report'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Shop position'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Shop position'), findsOneWidget);
      expect(find.text('To get'), findsOneWidget);
      expect(find.text('To give'), findsOneWidget);
      expect(find.textContaining('5,600'), findsWidgets);
    },
  );

  test(
    'Full-udhaar SALE and its REVERSAL show non-null signed amounts in ActivityItem',
    () async {
      final aliId = await db.createAccount(name: 'Ali');
      final saleId = await db.postTrade(
        operationId: 'u-sale-rev',
        sale: true,
        lines: [TradeLine(cableId, 1, 100000)],
        accountId: aliId,
        paidPaisa: 0,
      );
      await db.cancelLatest(
        operationId: 'op-rev-1',
        originalId: saleId,
        reason: 'Wrong entry',
      );

      final items = await RedesignQueries(db).activity();
      final revItem = items.firstWhere((i) => i.type == 'REVERSAL');
      final saleItem = items.firstWhere((i) => i.id == saleId);
      expect(saleItem.amount, 100000);
      expect(revItem.amount, -100000);
    },
  );
}
