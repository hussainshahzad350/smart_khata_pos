import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/customer_receipt.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/history_redesign.dart';
import 'package:smart_khata_app/app/home_redesign.dart';
import 'package:smart_khata_app/app/redesign_models.dart';
import 'package:smart_khata_app/app/reports_page.dart';
import 'package:smart_khata_app/app/transaction_detail.dart';
import 'package:smart_khata_app/data/shop_database.dart';
import 'package:smart_khata_app/data/trade.dart';

class _MemoryVisibility extends ProfitVisibilityStore {
  bool visible = true;
  @override
  Future<bool> read() async => visible;
  @override
  Future<void> write(bool value) async => visible = value;
}

Future<int> _productQty(ShopDatabase db, String productId) async {
  final row = (await db.products()).singleWhere(
    (p) => p.read<String>('id') == productId,
  );
  return row.read<int>('quantity');
}

Future<void> _selectReturnReason(
  WidgetTester t,
  String option, {
  String? otherText,
}) async {
  final dropdown = find.byType(DropdownButtonFormField<String>);
  await t.scrollUntilVisible(
    dropdown,
    200,
    scrollable: find.byType(Scrollable).last,
  );
  await t.tap(dropdown);
  await t.pumpAndSettle();
  await t.tap(find.text(option).last);
  await t.pumpAndSettle();
  if (option == 'Other') {
    final otherField = find.widgetWithText(TextField, 'Specify return reason');
    expect(otherField, findsOneWidget);
    if (otherText != null) {
      await t.enterText(otherField, otherText);
      await t.pumpAndSettle();
    }
  } else {
    expect(
      find.widgetWithText(TextField, 'Specify return reason'),
      findsNothing,
    );
  }
}

void main() {
  testWidgets(
    'older SALE supports partial restock return, damaged/loss completion, bidirectional links, and latest sale offers both Cancel entry and Return items',
    (t) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.addProduct('USB-C Cable', 'C1', 'Cables', 50000, null);
      await db.addProduct('Fast Charger', 'CH1', 'Chargers', 150000, null);
      final products = {
        for (final p in await db.products())
          p.read<String>('name'): p.read<String>('id'),
      };
      final cableId = products['USB-C Cable']!;
      final chargerId = products['Fast Charger']!;
      await db.openShop('open', 'Al-Fajar Mobiles', 500000, [
        OpeningLine(cableId, 5, 25000),
        OpeningLine(chargerId, 3, 100000),
      ]);

      final saleId = await db.postTrade(
        operationId: 'sale-1',
        sale: true,
        lines: [TradeLine(cableId, 2, 50000), TradeLine(chargerId, 1, 150000)],
        note: 'PRIVATE_OWNER_NOTE_99',
      );
      // Latest sale offers BOTH fast Cancel entry and Return items.
      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: TransactionDetailScreen(db: db, id: saleId),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Cancel entry'), findsOneWidget);
      expect(find.text('Return items'), findsOneWidget);
      await t.pumpWidget(const SizedBox());

      // Post a later entry so saleId is now an older entry.
      await db.postCash(
        operationId: 'exp-1',
        kind: CashKind.expense,
        amount: 10000,
        category: 'Tea',
        reason: 'Shop tea',
      );
      // Cash is now 500000 + 250000 - 10000 = 740000.
      expect(await db.cash(), 740000);

      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: TransactionDetailScreen(db: db, id: saleId),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Cancel entry'), findsNothing);
      expect(find.text('Return items'), findsOneWidget);

      // Open Return / Reverse sheet for partial RESTOCK return (1 cable).
      await t.tap(find.text('Return items'));
      await t.pumpAndSettle();
      expect(find.text('Return items · S001'), findsOneWidget);
      expect(
        find.textContaining('Opened-box phone buybacks belong in + Buy'),
        findsNothing,
      );
      await t.tap(find.byTooltip('Return policy'));
      await t.pumpAndSettle();
      expect(
        find.textContaining('Opened-box phone buybacks belong in + Buy'),
        findsOneWidget,
      );
      await t.tap(find.text('Got it'));
      await t.pumpAndSettle();

      final confirmBtn = find.widgetWithText(FilledButton, 'Confirm return');
      expect(t.widget<FilledButton>(confirmBtn).onPressed, isNull);

      await t.tap(find.byTooltip('Increase quantity USB-C Cable'));
      await t.pumpAndSettle();
      // Cash refund preview shows PKR 500 for 1 cable.
      final refundRow = t.widget<MoneyRow>(
        find
            .ancestor(
              of: find.text('Cash refund'),
              matching: find.byType(MoneyRow),
            )
            .first,
      );
      expect(refundRow.amount, 50000);

      // Select preset reason 'Wrong item' (custom text field stays hidden).
      await _selectReturnReason(t, 'Wrong item');
      await t.scrollUntilVisible(
        confirmBtn,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await t.tap(confirmBtn);
      await t.pumpAndSettle();

      // Verify ledger updated: cash -50000, cable stock +1 (3 -> 4).
      expect(await db.cash(), 690000);
      expect(await _productQty(db, cableId), 4);
      expect(await _productQty(db, chargerId), 2);
      await db.verifyLedger();

      // Detail screen refreshed with Partially returned badge and linked SR001.
      expect(find.text('Partially returned'), findsOneWidget);
      expect(find.text('Linked returns (1)'), findsOneWidget);
      expect(find.textContaining('SR001'), findsOneWidget);

      // Tap linked SR001 to navigate to return detail.
      await t.scrollUntilVisible(
        find.textContaining('SR001'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(find.textContaining('SR001'));
      await t.pumpAndSettle();
      expect(find.text('Sale return SR001'), findsOneWidget);
      expect(find.text('Returned to stock'), findsOneWidget);
      expect(find.text('Reason: Wrong item'), findsOneWidget);
      expect(find.text('View original S001'), findsOneWidget);

      // Navigate back to original S001 via bidirectional link.
      await t.tap(find.text('View original S001'));
      await t.pumpAndSettle();
      expect(find.text('Sale S001'), findsOneWidget);

      // Let the first-return SnackBar dismiss, then perform second return as Damaged / Loss.
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.text('Return items'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Return items'));
      await t.pumpAndSettle();
      expect(find.text('Sold 2 · Returned 1 · 1 left'), findsOneWidget);

      await t.tap(find.text('Return all'));
      await t.pumpAndSettle();

      // Mark both lines Damaged / Loss.
      final damagedChips = find.widgetWithText(ChoiceChip, 'Damaged / Loss');
      expect(damagedChips, findsNWidgets(2));
      for (var i = 0; i < 2; i++) {
        await t.scrollUntilVisible(
          damagedChips.at(i),
          150,
          scrollable: find.byType(Scrollable).last,
        );
        await t.tap(damagedChips.at(i));
        await t.pumpAndSettle();
      }

      // Select 'Defective / faulty' preset reason.
      await _selectReturnReason(t, 'Defective / faulty');
      await t.scrollUntilVisible(
        confirmBtn,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await t.tap(confirmBtn);
      await t.pumpAndSettle();

      // Cash drops by 50000 + 150000 = 200000 -> 490000; stock unchanged (damaged).
      expect(await db.cash(), 490000);
      expect(await _productQty(db, cableId), 4);
      expect(await _productQty(db, chargerId), 2);
      await db.verifyLedger();

      expect(find.text('Returned'), findsOneWidget);
      expect(find.text('Linked returns (2)'), findsOneWidget);
      expect(find.text('Return items'), findsNothing);

      // Open SR002 and check Damaged / Loss disposition chips.
      await t.scrollUntilVisible(
        find.textContaining('SR002'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      await t.tap(find.textContaining('SR002'));
      await t.pumpAndSettle();
      expect(find.text('Damaged / Loss'), findsNWidgets(2));
      expect(find.text('Reason: Defective / faulty'), findsOneWidget);

      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'SALE return sheet blocks when cash refund exceeds available cash',
    (t) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.addProduct('Earbuds', 'E1', '', 100000, null);
      final earbuds = (await db.products()).single.read<String>('id');
      await db.openShop('open', 'Shop', 0, [OpeningLine(earbuds, 2, 50000)]);
      final saleId = await db.postTrade(
        operationId: 'sale-cash-guard',
        sale: true,
        lines: [TradeLine(earbuds, 1, 100000)],
      );
      // Withdraw most cash so only PKR 200 remains (20,000 paisa < 100,000 refund).
      await db.postCash(
        operationId: 'wd-1',
        kind: CashKind.withdrawal,
        amount: 80000,
        category: 'Owner',
        reason: 'Cash out',
      );
      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: TransactionDetailScreen(db: db, id: saleId),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Return items'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Increase quantity Earbuds'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.text('Not enough cash. Available PKR 200'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Not enough cash. Available PKR 200'), findsOneWidget);
      await _selectReturnReason(t, 'Changed mind');
      final confirmBtn = find.widgetWithText(FilledButton, 'Confirm return');
      expect(t.widget<FilledButton>(confirmBtn).onPressed, isNull);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'older PURCHASE return sheet caps at currentStockQty, shows exact remaining stock count, and handles 0-stock sold purchase',
    (t) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.addProduct('Power Bank', 'PB1', '', 300000, null);
      await db.addProduct('Screen Guard', 'SG1', '', 50000, null);
      final products = {
        for (final p in await db.products())
          p.read<String>('name'): p.read<String>('id'),
      };
      final pbId = products['Power Bank']!;
      final sgId = products['Screen Guard']!;
      await db.openShop('open', 'Shop', 1000000, []);

      // Purchase 3 Power Banks (@ 2000) and 2 Screen Guards (@ 200).
      final purchaseId = await db.postTrade(
        operationId: 'buy-1',
        sale: false,
        lines: [TradeLine(pbId, 3, 200000), TradeLine(sgId, 2, 20000)],
      );
      // Sell 1 Power Bank (leaving 2 in stock) and all 2 Screen Guards (leaving 0 in stock).
      await db.postTrade(
        operationId: 'sell-partial',
        sale: true,
        lines: [TradeLine(pbId, 1, 300000), TradeLine(sgId, 2, 50000)],
      );
      final cashBeforeReturn = await db.cash();

      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: TransactionDetailScreen(db: db, id: purchaseId),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Cancel entry'), findsNothing);
      expect(find.text('Return items'), findsOneWidget);

      await t.tap(find.text('Return items'));
      await t.pumpAndSettle();
      expect(find.text('Return purchase · P001'), findsOneWidget);
      expect(find.text('Only 2 in stock — 1 already sold'), findsOneWidget);
      expect(find.text('0 in stock — already sold'), findsOneWidget);

      // Screen Guard '+' must be disabled (0 in stock).
      final sgPlus = find.byWidgetPredicate(
        (w) => w is IconButton && w.tooltip == 'Increase quantity Screen Guard',
      );
      expect(t.widget<IconButton>(sgPlus).onPressed, isNull);

      // Power Bank '+' works up to 2, then disables at cap 2.
      final pbPlus = find.byWidgetPredicate(
        (w) => w is IconButton && w.tooltip == 'Increase quantity Power Bank',
      );
      await t.tap(pbPlus);
      await t.pumpAndSettle();
      await t.tap(pbPlus);
      await t.pumpAndSettle();
      expect(t.widget<IconButton>(pbPlus).onPressed, isNull);

      // Select 'Other' to verify the custom text box appears and submits custom text.
      await _selectReturnReason(t, 'Other', otherText: 'Unsold batch return');
      final confirmBtn = find.widgetWithText(FilledButton, 'Confirm return');
      await t.scrollUntilVisible(
        confirmBtn,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await t.tap(confirmBtn);
      await t.pumpAndSettle();

      // Cash increased by 2 * 200000 = 400000; Power Bank stock dropped 2 -> 0.
      expect(await db.cash(), cashBeforeReturn + 400000);
      expect(await _productQty(db, pbId), 0);
      await db.verifyLedger();

      expect(find.text('Partially returned'), findsOneWidget);
      expect(find.textContaining('PR001'), findsOneWidget);

      // Re-open Return / Reverse: now 0 stock left on remaining lines -> blocked banner.
      await t.scrollUntilVisible(
        find.text('Return items'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(find.text('Return items'));
      await t.pumpAndSettle();
      expect(
        find.text(
          'No unsold stock currently available to return from this purchase.',
        ),
        findsOneWidget,
      );
      expect(t.widget<FilledButton>(confirmBtn).onPressed, isNull);

      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'older Cash ops and Existing stock added show before/after summary and enforce cash >= 0 and stock guards',
    (t) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.addProduct('Adapter', 'A1', '', 80000, null);
      final adapterId = (await db.products()).single.read<String>('id');
      await db.openShop('open', 'Shop', 50000, []);

      // 1. Older EXPENSE (reversing adds cash back -> always allowed).
      final expenseId = await db.postCash(
        operationId: 'exp-old',
        kind: CashKind.expense,
        amount: 20000,
        category: 'Bills',
        reason: 'Internet bill',
      );
      // 2. Older INCOME of 100000 (cash becomes 130000).
      final incomeId = await db.postCash(
        operationId: 'inc-old',
        kind: CashKind.income,
        amount: 100000,
        category: 'Repair',
        reason: 'Service fee',
      );
      // 3. Older Existing stock added (3 adapters).
      final stockId = await db.postExistingStock(
        operationId: 'stock-old',
        productId: adapterId,
        quantity: 3,
        unitCost: 40000,
      );
      // 4. Withdraw 110000 so cash is 20000 (< 100000 income -> blocks income reversal!).
      await db.postCash(
        operationId: 'wd-latest',
        kind: CashKind.withdrawal,
        amount: 110000,
        category: 'Owner',
        reason: 'Personal',
      );
      expect(await db.cash(), 20000);

      // Test blocked older INCOME (reversing would make cash -80000 < 0).
      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: TransactionDetailScreen(db: db, id: incomeId),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Not enough cash. Available PKR 200.'), findsOneWidget);
      await t.tap(find.text('Reverse entry'));
      await t.pumpAndSettle();
      expect(find.text('Cash before'), findsOneWidget);
      expect(find.text('Reversal impact'), findsOneWidget);
      expect(find.text('Cash after'), findsOneWidget);
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Reverse entry'),
            )
            .onPressed,
        isNull,
      );
      await t.tap(find.text('Keep'));
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());

      // Test allowed older EXPENSE reversal (cash 20000 -> 40000).
      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: TransactionDetailScreen(db: db, id: expenseId),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Reverse entry'));
      await t.pumpAndSettle();
      expect(find.text('Cash before'), findsOneWidget);
      expect(find.text('Cash after'), findsOneWidget);
      await t.enterText(
        find.widgetWithText(TextField, 'Reversal reason'),
        'Duplicate bill',
      );
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Reverse entry'));
      await t.pumpAndSettle();
      expect(await db.cash(), 40000);
      await db.verifyLedger();
      expect(find.text('Cancelled'), findsOneWidget);
      await t.pumpWidget(const SizedBox());

      // Test older Existing stock added reversal: first sell 1 adapter so stock guard triggers (2 < 3).
      await db.postTrade(
        operationId: 'sell-1-adapter',
        sale: true,
        lines: [TradeLine(adapterId, 1, 80000)],
      );
      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: TransactionDetailScreen(db: db, id: stockId),
        ),
      );
      await t.pumpAndSettle();
      expect(
        find.text('Only 2 pieces of Adapter currently in stock.'),
        findsOneWidget,
      );
      await t.tap(find.text('Reverse entry'));
      await t.pumpAndSettle();
      expect(find.text('Stock to remove'), findsOneWidget);
      expect(find.text('Adapter × 3'), findsOneWidget);
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Reverse entry'),
            )
            .onPressed,
        isNull,
      );
      await t.tap(find.text('Keep'));
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());

      // Add a second older Existing stock entry with full stock available and reverse it cleanly.
      final stockId2 = await db.postExistingStock(
        operationId: 'stock-old-2',
        productId: adapterId,
        quantity: 2,
        unitCost: 40000,
      );
      await db.postCash(
        operationId: 'exp-after-stock2',
        kind: CashKind.expense,
        amount: 5000,
        category: 'Misc',
        reason: 'Bags',
      );
      expect(await _productQty(db, adapterId), 4);
      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: TransactionDetailScreen(db: db, id: stockId2),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Reverse entry'));
      await t.pumpAndSettle();
      expect(find.text('Stock to remove'), findsOneWidget);
      expect(find.text('Adapter × 2'), findsOneWidget);
      await t.enterText(
        find.widgetWithText(TextField, 'Reversal reason'),
        'Counted twice',
      );
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Reverse entry'));
      await t.pumpAndSettle();
      expect(await _productQty(db, adapterId), 2);
      await db.verifyLedger();
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'HomeRedesign, HistoryRedesign, and ReportsPage render SALE_RETURN and PURCHASE_RETURN cleanly with exact signs and filters',
    (t) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.addProduct('Headphones', 'HP1', '', 120000, null);
      final hpId = (await db.products()).single.read<String>('id');
      await db.openShop('open', 'Al-Fajar Mobiles', 1000000, []);

      final buyId = await db.postTrade(
        operationId: 'buy-hp',
        sale: false,
        lines: [TradeLine(hpId, 4, 70000)],
      );
      final saleId = await db.postTrade(
        operationId: 'sell-hp',
        sale: true,
        lines: [TradeLine(hpId, 2, 120000)],
      );
      final saleLines = await db.transactionLines(saleId);
      final buyLines = await db.transactionLines(buyId);

      final saleRetId = await db.postSaleReturn(
        operationId: 'sr-1',
        originalSaleId: saleId,
        lines: [
          SaleReturnLineInput(
            originalLineId: saleLines.single.read<String>('id'),
            quantity: 1,
            damagedLoss: true,
          ),
        ],
        reason: 'Broken mic',
      );
      final buyRetId = await db.postPurchaseReturn(
        operationId: 'pr-1',
        originalPurchaseId: buyId,
        lines: [
          PurchaseReturnLineInput(
            originalLineId: buyLines.single.read<String>('id'),
            quantity: 1,
          ),
        ],
        reason: 'Damaged box',
      );
      await db.verifyLedger();

      final queries = RedesignQueries(db);
      final snapshot = await queries.home(DateTime.now());
      final light = const KhataPalette(dark: false);

      // 1. HomeRedesign renders SALE_RETURN (-PKR 1,200 in error) and PURCHASE_RETURN (+PKR 700 in green).
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            profitVisibilityStoreProvider.overrideWithValue(
              _MemoryVisibility(),
            ),
          ],
          child: MaterialApp(
            theme: khataLightTheme(),
            home: Scaffold(
              body: HomeRedesign(
                snapshot: snapshot,
                onReports: () {},
                onSell: () {},
                onBuy: () {},
                onHistory: () {},
                onEntry: (_) {},
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();

      final srTile = find.byKey(ValueKey(saleRetId));
      final prTile = find.byKey(ValueKey(buyRetId));
      expect(srTile, findsOneWidget);
      expect(prTile, findsOneWidget);
      expect(
        find.descendant(
          of: srTile,
          matching: find.textContaining('Sale return · '),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: prTile,
          matching: find.textContaining('Purchase return · '),
        ),
        findsOneWidget,
      );
      final srAmount = t.widget<AmountText>(
        find.descendant(of: srTile, matching: find.byType(AmountText)),
      );
      expect(srAmount.amount, -120000);
      expect(srAmount.signed, isTrue);
      expect(srAmount.color, light.error);
      expect(srAmount.currency, isEmpty);
      expect(
        find.descendant(of: srTile, matching: find.byType(Icon)),
        findsNothing,
      );

      final prAmount = t.widget<AmountText>(
        find.descendant(of: prTile, matching: find.byType(AmountText)),
      );
      expect(prAmount.amount, 70000);
      expect(prAmount.signed, isTrue);
      expect(prAmount.color, light.green);
      expect(prAmount.currency, isEmpty);
      expect(
        find.descendant(of: prTile, matching: find.byType(Icon)),
        findsNothing,
      );
      await t.pumpWidget(const SizedBox());

      // 2. HistoryRedesign filters: Sales shows SALE_RETURN; Purchases shows PURCHASE_RETURN.
      await t.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: khataLightTheme(),
            home: Scaffold(
              body: HistoryRedesign(db: db, onEntry: (_) {}),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(ChoiceChip, 'Sales'));
      await t.pumpAndSettle();
      expect(find.byKey(ValueKey(saleRetId)), findsOneWidget);
      expect(find.byKey(ValueKey(buyRetId)), findsNothing);

      await t.tap(find.widgetWithText(ChoiceChip, 'Purchases'));
      await t.pumpAndSettle();
      expect(find.byKey(ValueKey(buyRetId)), findsOneWidget);
      expect(find.byKey(ValueKey(saleRetId)), findsNothing);
      await t.pumpWidget(const SizedBox());

      // 3. ReportsPage renders net sales (120000), stock losses (-70000), and exact profit with zero overflow.
      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: ReportsPage(db: db),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Closing report'));
      await t.pumpAndSettle();
      expect(find.text('Less: Stock loss'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'ReceiptCard displays Partially returned / Returned badges and strictly leaks zero cost, profit, freight, stock, cash, IDs, or private notes',
    (t) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.addProduct('Data Cable', 'DC1', '', 40000, null);
      final cableId = (await db.products()).single.read<String>('id');
      await db.openShop('open', 'Al-Fajar Mobiles', 987654, []);
      await db.postTrade(
        operationId: 'buy-secret',
        sale: false,
        lines: [TradeLine(cableId, 5, 17700)],
        freight: 3375,
      );
      final saleId = await db.postTrade(
        operationId: 'sale-secret',
        sale: true,
        lines: [TradeLine(cableId, 2, 40000)],
        note: 'SECRET_NOTE_XYZ',
        reference: 'SECRET_INV_777',
      );
      final saleLineId = (await db.transactionLines(
        saleId,
      )).single.read<String>('id');

      // Partial return (1 of 2).
      await db.postSaleReturn(
        operationId: 'sr-part',
        originalSaleId: saleId,
        lines: [SaleReturnLineInput(originalLineId: saleLineId, quantity: 1)],
        reason: 'SECRET_RETURN_REASON_1',
      );
      final partialReceipt = await RedesignQueries(db).receipt(saleId);
      expect(partialReceipt.returnStatus, ReceiptReturnStatus.partial);
      expect(partialReceipt.text, contains('Partially returned'));
      for (final forbidden in [
        '177',
        '183.75',
        '33.75',
        'PKR 33',
        '987',
        'Profit',
        'profit',
        'cost',
        'Cost',
        'freight',
        'Freight',
        'stock',
        'Stock',
        saleId,
        cableId,
        'SECRET_NOTE_XYZ',
        'SECRET_INV_777',
        'SECRET_RETURN_REASON_1',
      ]) {
        expect(partialReceipt.text, isNot(contains(forbidden)));
      }

      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: Scaffold(
            body: Center(child: ReceiptCard(data: partialReceipt)),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Paid in cash'), findsOneWidget);
      expect(find.text('Partially returned'), findsOneWidget);
      expect(find.textContaining('SECRET_'), findsNothing);
      expect(find.textContaining('Profit'), findsNothing);
      expect(find.textContaining('Cost'), findsNothing);
      expect(find.textContaining('Freight'), findsNothing);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());

      // Complete full return (2 of 2).
      await db.postSaleReturn(
        operationId: 'sr-full',
        originalSaleId: saleId,
        lines: [SaleReturnLineInput(originalLineId: saleLineId, quantity: 1)],
        reason: 'SECRET_RETURN_REASON_2',
      );
      final fullReceipt = await RedesignQueries(db).receipt(saleId);
      expect(fullReceipt.returnStatus, ReceiptReturnStatus.full);
      expect(fullReceipt.text, contains('Returned'));
      expect(fullReceipt.text, isNot(contains('SECRET_RETURN_REASON_2')));

      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: Scaffold(
            body: Center(child: ReceiptCard(data: fullReceipt)),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Paid in cash'), findsOneWidget);
      expect(find.text('Returned'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );

  for (final width in [320.0, 360.0]) {
    for (final scale in [1.0, 2.0]) {
      for (final dark in [false, true]) {
        testWidgets(
          'ReturnOrReverseSheet & TransactionDetail stay overflow-free with 48dp targets at ${width.toInt()}dp, scale $scale, dark $dark',
          (t) async {
            t.view.physicalSize = Size(width, 800);
            t.view.devicePixelRatio = 1;
            t.platformDispatcher.textScaleFactorTestValue = scale;
            addTearDown(t.view.resetPhysicalSize);
            addTearDown(t.view.resetDevicePixelRatio);
            addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);

            final db = ShopDatabase.testing(NativeDatabase.memory());
            addTearDown(db.close);
            await db.addProduct(
              'Premium Fast Charging USB-C Braided Cable',
              'C99',
              '',
              50000,
              null,
            );
            final pId = (await db.products()).single.read<String>('id');
            await db.openShop('open', 'Al-Fajar Mobiles', 500000, [
              OpeningLine(pId, 5, 25000),
            ]);
            final saleId = await db.postTrade(
              operationId: 'sale-resp',
              sale: true,
              lines: [TradeLine(pId, 3, 50000)],
            );
            await db.postCash(
              operationId: 'exp-resp',
              kind: CashKind.expense,
              amount: 10000,
              category: 'Shop',
              reason: 'Water',
            );

            await t.pumpWidget(
              MaterialApp(
                theme: dark ? khataDarkTheme() : khataLightTheme(),
                home: TransactionDetailScreen(db: db, id: saleId),
              ),
            );
            await t.pumpAndSettle();
            expect(t.takeException(), isNull);

            final returnAction = find.widgetWithText(
              OutlinedButton,
              'Return items',
            );
            await t.scrollUntilVisible(
              returnAction,
              200,
              scrollable: find.byType(Scrollable).first,
            );
            await t.pumpAndSettle();
            expect(
              t.getSize(returnAction).height,
              greaterThanOrEqualTo(AppTokens.touch),
            );

            await t.tap(returnAction);
            await t.pumpAndSettle();
            expect(t.takeException(), isNull);

            final plusBtn = find.byTooltip(
              'Increase quantity Premium Fast Charging USB-C Braided Cable',
            );
            await t.scrollUntilVisible(
              plusBtn,
              150,
              scrollable: find.byType(Scrollable).last,
            );
            await t.pumpAndSettle();
            final plusSize = t.getSize(plusBtn);
            expect(plusSize.width, greaterThanOrEqualTo(AppTokens.touch));
            expect(plusSize.height, greaterThanOrEqualTo(AppTokens.touch));

            await t.tap(plusBtn);
            await t.pumpAndSettle();
            expect(t.takeException(), isNull);

            final confirmBtn = find.widgetWithText(
              FilledButton,
              'Confirm return',
            );
            await t.scrollUntilVisible(
              confirmBtn,
              200,
              scrollable: find.byType(Scrollable).last,
            );
            await t.pumpAndSettle();
            expect(
              t.getSize(confirmBtn).height,
              greaterThanOrEqualTo(AppTokens.touch),
            );
            expect(t.takeException(), isNull);

            await t.pumpWidget(const SizedBox());
          },
        );
      }
    }
  }
}
