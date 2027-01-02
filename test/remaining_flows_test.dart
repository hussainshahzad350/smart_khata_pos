import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/ledger_view.dart';
import 'package:smart_khata_app/app/trade_page.dart';
import 'package:smart_khata_app/app/trade_review_sheet.dart';
import 'package:smart_khata_app/app/reports_page.dart';
import 'package:smart_khata_app/app/redesign_widgets.dart';
import 'package:smart_khata_app/data/shop_database.dart';

void main() {
  late ShopDatabase db;
  setUp(() {
    db = ShopDatabase.testing(NativeDatabase.memory());
  });
  tearDown(() async {
    await db.close();
  });
  test(
    'cancelled pairs appear once and retain reversal-day cash filters',
    () async {
      await db.openShop('opening', 'Shop', 100000, []);
      final expense = await db.postCash(
        operationId: 'expense',
        kind: CashKind.expense,
        amount: 1000,
        category: 'Rent',
        reason: 'Fixture',
      );
      final reversal = await db.cancelLatest(
        operationId: 'undo',
        originalId: expense,
        reason: 'Wrong entry',
      );
      for (final item in [
        ('opening', '2026-10-23'),
        ('expense', '2026-10-24'),
        ('undo', '2026-10-25'),
      ]) {
        await db.customStatement(
          'UPDATE transactions SET local_day=? WHERE operation_id=?',
          [item.$2, item.$1],
        );
      }
      final rows = await db.history();
      final cash = {
        for (final row in rows)
          row.read<String>('id'): (await db.cashDetails(
            row.read<String>('id'),
          )).fold<int>(0, (sum, r) => sum + r.read<int>('signed_amount_paisa')),
      };
      final all = ledgerEvents(rows, cash);
      expect(all.length, 2);
      expect(
        all.where((e) => e.cancelled).single.original.read<String>('id'),
        expense,
      );
      expect(
        all.where((e) => e.cancelled).single.reversal!.read<String>('id'),
        reversal,
      );
      final onCancelDay = ledgerEvents(
        rows,
        cash,
        from: '2026-10-25',
        to: '2026-10-25',
        filter: 'EXPENSE',
      );
      expect(onCancelDay.length, 1);
      expect(onCancelDay.single.cashEffect, 1000);
      expect(onCancelDay.single.displayCash, -1000);
      expect(onCancelDay.single.day, '2026-10-25');
      expect(
        ledgerEvents(
          rows,
          cash,
          from: '2026-10-24',
          to: '2026-10-24',
          filter: 'EXPENSE',
        ).single.cashEffect,
        -1000,
      );
      expect(ledgerEvents(rows, cash, filter: 'CASH'), isEmpty);
      expect((await db.history()).length, 3);
    },
  );
  test('posting day labels use Karachi and distinguish yesterday', () {
    final now = DateTime.utc(2026, 10, 24, 20); // 25 Oct in Karachi.
    expect(postingDayLabel('2026-10-25', now: now), 'Today');
    expect(postingDayLabel('2026-10-24', now: now), 'Yesterday');
    expect(postingDayLabel('2026-10-15', now: now), '15 Oct 2026');
    expect(postingDayLabel('2025-10-15', now: now), '15 Oct 2025');
  });
  Future<void> mountSale(WidgetTester tester, {int price = 20000}) async {
    await db.addProduct('Cable', 'C', 'Accessories', price, 1);
    final id = (await db.products()).single.read<String>('id');
    await db.openShop('opening', 'Shop', 100000, [OpeningLine(id, 3, 10000)]);
    final products = await db.products();
    await tester.pumpWidget(
      MaterialApp(
        theme: khataLightTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => TradePage(
                    db: db,
                    sale: true,
                    products: products,
                    initialProduct: products.single,
                  ),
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
  }

  Future<void> visibleTap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  Future<void> postSale(WidgetTester tester) async {
    await visibleTap(tester, 'Review sale');
    expect(find.byType(TradeReviewSheet), findsOneWidget);
    expect((await db.history()).length, 1);
    await visibleTap(tester, 'Confirm sale');
    expect(find.byType(TradePage), findsNothing);
    expect(find.text('Sale saved'), findsOneWidget);
  }

  testWidgets('saved sale has New sale and Done without unguarded Undo', (
    tester,
  ) async {
    await mountSale(tester);
    await postSale(tester);
    expect(await db.cash(), 120000);
    expect(await db.stock(), 20000);
    expect(find.text('New sale'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
    await db.verifyLedger();
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('zero-price sale requires explicit warning confirmation', (
    tester,
  ) async {
    await mountSale(tester, price: 0);
    await visibleTap(tester, 'Review sale');
    await visibleTap(tester, 'Confirm sale');
    expect(find.text('Some prices are below cost'), findsOneWidget);
    expect((await db.history()).length, 1);
    await visibleTap(tester, 'Continue anyway');
    expect(await db.cash(), 100000);
    expect(await db.stock(), 20000);
    expect((await db.report()).profit, -10000);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('History displays one cancelled event and one date heading', (
    tester,
  ) async {
    await db.openShop('opening', 'Shop', 100000, []);
    final id = await db.postCash(
      operationId: 'expense',
      kind: CashKind.expense,
      amount: 1000,
      category: 'Rent',
      reason: 'Fixture',
    );
    await db.cancelLatest(
      operationId: 'reverse',
      originalId: id,
      reason: 'Wrong entry',
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: khataLightTheme(),
        home: ReportsPage(db: db, history: true),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Expense'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
    expect(find.textContaining('Reversal'), findsNothing);
    expect(find.textContaining('E002'), findsNothing);
    expect((await db.history()).length, 3);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'Reports shows LoadingSkeleton, quick period chips, start-aligned cards, and yesterday filter',
    (tester) async {
      await db.openShop('opening', 'Shop', 100000, []);
      await db.postCash(
        operationId: 'expense',
        kind: CashKind.expense,
        amount: 1000,
        category: 'Rent',
        reason: 'Fixture',
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: ReportsPage(db: db),
        ),
      );
      // Initial frame shows LoadingSkeleton instead of a spinner.
      expect(find.byType(LoadingSkeleton), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.pumpAndSettle();

      // Lands on Reports Hub first.
      expect(find.text('Business reports'), findsOneWidget);
      expect(find.text('Closing report'), findsOneWidget);
      await tester.tap(find.text('Closing report'));
      await tester.pumpAndSettle();

      expect(find.text('Net profit'), findsWidgets);
      expect(find.text('Gross profit'), findsWidgets);
      expect(find.text('Add: Other income'), findsNothing);

      // Single scrollable pill row contains the 6 period options.
      for (final label in [
        'Month',
        'Year',
        'Today',
        '7 days',
        '30 days',
        'Custom',
      ]) {
        expect(find.widgetWithText(ChoiceChip, label), findsOneWidget);
      }

      // Hero Net profit and Shop position AmountTexts are start-aligned.
      final profitCard = find.ancestor(
        of: find.text('Net profit').first,
        matching: find.byType(SectionCard),
      );
      final profitHeroAmount = tester
          .widgetList<AmountText>(
            find.descendant(of: profitCard, matching: find.byType(AmountText)),
          )
          .first;
      expect(profitHeroAmount.textAlign, TextAlign.start);

      await tester.scrollUntilVisible(
        find.text('Shop position'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      final shopValueCard = find.ancestor(
        of: find.text('Shop position'),
        matching: find.byType(SectionCard),
      );
      final shopValueAmount = tester.widget<AmountText>(
        find
            .descendant(of: shopValueCard, matching: find.byType(AmountText))
            .first,
      );
      expect(shopValueAmount.textAlign, TextAlign.start);

      await tester.scrollUntilVisible(
        find.widgetWithText(ChoiceChip, '30 days'),
        -150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, '30 days'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, '30 days'));
      await tester.pumpAndSettle();
      expect(find.text('Last 30 days'), findsOneWidget);
      expect(find.text('No activity in this date range.'), findsNothing);

      await tester.pumpWidget(const SizedBox());
    },
  );
}
