import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/history_redesign.dart';
import 'package:smart_khata_app/app/transaction_detail.dart';
import 'package:smart_khata_app/app/customer_receipt.dart';
import 'package:smart_khata_app/app/redesign_models.dart';
import 'package:smart_khata_app/app/redesign_providers.dart';
import 'package:smart_khata_app/data/shop_database.dart';
import 'package:smart_khata_app/data/trade.dart';

void main() {
  test(
    'keyset pagination is stable when a newer entry arrives; Cash includes expenses',
    () async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.openShop('open', 'Shop', 1000000, []);
      for (var i = 0; i < 53; i++) {
        await db.postCash(
          operationId: 'e$i',
          kind: CashKind.expense,
          amount: 100,
          category: 'Transport',
          reason: 'Delivery',
        );
      }
      final q = RedesignQueries(db);
      final first = await q.activity(filter: 'CASH');
      expect(first.length, 50);
      expect(first.first.title, 'Expense, Transport');
      await db.postCash(
        operationId: 'later',
        kind: CashKind.investment,
        amount: 100,
        category: 'Owner',
        reason: 'Capital',
      );
      final second = await q.activity(
        filter: 'CASH',
        beforeSequence: first.last.sequence,
      );
      expect(second.length, 3);
      expect(
        {...first.map((e) => e.id), ...second.map((e) => e.id)}.length,
        53,
      );
      expect((await q.activity(filter: 'STOCK')).single.title, 'Opening stock');
      final headers = await db.history();
      final id = headers[2].read<String>('id');
      await db.customStatement(
        "UPDATE transactions SET local_day='2026-11-07', posted_at_utc='2026-11-07T18:59:00Z' WHERE id=?",
        [id],
      );
      final next = headers[1].read<String>('id');
      await db.customStatement(
        "UPDATE transactions SET local_day='2026-11-08',posted_at_utc='2026-11-07T19:01:00Z' WHERE id=?",
        [next],
      );
      final day = await q.activity(from: '2026-11-07', to: '2026-11-07');
      expect(day.map((e) => e.id), contains(id));
      expect(day.map((e) => e.id), isNot(contains(next)));
      expect(day.firstWhere((e) => e.id == id).subtitle, contains('11:59 PM'));
    },
  );
  testWidgets(
    'History filters and clear filters; detail is separate from receipt',
    (t) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.openShop('open', 'Shop', 100000, []);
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
      await t.tap(find.widgetWithText(ChoiceChip, 'Purchases'));
      await t.pumpAndSettle();
      expect(find.text('Nothing matches these filters'), findsOneWidget);
      await t.tap(find.text('Clear filters'));
      await t.pumpAndSettle();
      expect(find.text('Opening stock'), findsOneWidget);
      expect(find.byType(ReceiptCard), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'latest cancellation requires a reason, commits once, links reversal, and hides sensitive figures',
    (t) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.addProduct('Cable', 'C', '', 20000, null);
      final p = (await db.products()).single.read<String>('id');
      await db.openShop('open', 'Shop', 100000, [OpeningLine(p, 2, 10000)]);
      final sale = await db.postTrade(
        operationId: 'sale',
        sale: true,
        lines: [TradeLine(p, 1, 20000)],
      );
      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: TransactionDetailScreen(db: db, id: sale),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byType(ReceiptCard), findsNothing);
      expect(find.text('Sale S001'), findsOneWidget);
      expect(
        t.widget<StatusChip>(find.byType(StatusChip)).tone,
        StatusTone.positive,
      );
      expect(find.text('Profit'), findsOneWidget);
      expect(find.textContaining('cost'), findsNothing);
      await t.tap(find.text('Cancel entry'));
      await t.pumpAndSettle();
      final button = find.widgetWithText(FilledButton, 'Cancel entry');
      expect(t.widget<FilledButton>(button).onPressed, isNull);
      await t.enterText(
        find.widgetWithText(TextField, 'Cancellation reason'),
        'Wrong entry',
      );
      await t.pumpAndSettle();
      await t.tap(button);
      await t.tap(button);
      await t.pumpAndSettle();
      expect(await db.cash(), 100000);
      expect(await db.stock(), 20000);
      expect(
        (await db.history())
            .where((h) => h.read<String>('type') == 'REVERSAL')
            .length,
        1,
      );
      expect(
        t.widget<StatusChip>(find.byType(StatusChip)).tone,
        StatusTone.error,
      );
      expect(find.text('View cancellation'), findsOneWidget);
      expect(find.text('Cancel entry'), findsNothing);
      await t.tap(find.text('View cancellation'));
      await t.pumpAndSettle();
      expect(find.text('View original entry'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await db.verifyLedger();
    },
  );
  testWidgets(
    'older eligible entries offer Return / Reverse, older non-reversible entries link latest, and opening never offers cancellation',
    (t) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.openShop('open', 'Shop', 100000, []);
      final olderAdj = await db.postCash(
        operationId: 'adj',
        kind: CashKind.adjustment,
        amount: 99000,
        category: 'Count',
        reason: 'Evening count',
      );
      final olderExpense = await db.postCash(
        operationId: 'first',
        kind: CashKind.expense,
        amount: 100,
        category: 'Transport',
        reason: 'Delivery',
      );
      await db.postCash(
        operationId: 'last',
        kind: CashKind.expense,
        amount: 100,
        category: 'Transport',
        reason: 'Delivery',
      );
      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: TransactionDetailScreen(db: db, id: olderExpense),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Reverse entry'), findsOneWidget);
      expect(find.text('Cancel entry'), findsNothing);
      await t.pumpWidget(const SizedBox());

      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: TransactionDetailScreen(db: db, id: olderAdj),
        ),
      );
      await t.pumpAndSettle();
      expect(
        find.text('Only the latest entry can be cancelled. Cancel E002 first.'),
        findsOneWidget,
      );
      expect(find.text('Cancel entry'), findsNothing);
      expect(find.text('Return items'), findsNothing);
      await t.pumpWidget(const SizedBox());

      final opening = (await db.history()).last.read<String>('id');
      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: TransactionDetailScreen(db: db, id: opening),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Cancel entry'), findsNothing);
      expect(find.text('Return items'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );
  for (final dark in [false, true]) {
    testWidgets(
      'six-item detail actions remain reachable at 200 percent, dark $dark',
      (t) async {
        t.view.physicalSize = const Size(360, 800);
        t.view.devicePixelRatio = 1;
        t.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        final db = ShopDatabase.testing(NativeDatabase.memory());
        addTearDown(db.close);
        for (var i = 0; i < 6; i++) {
          await db.addProduct(
            'Long cable product model $i',
            'C$i',
            '',
            20000,
            null,
          );
        }
        final products = await db.products();
        await db.openShop('open', 'Shop', 100000, [
          for (final p in products) OpeningLine(p.read<String>('id'), 2, 10000),
        ]);
        final sale = await db.postTrade(
          operationId: 'sale',
          sale: true,
          lines: [
            for (final p in products) TradeLine(p.read<String>('id'), 1, 20000),
          ],
        );
        await t.pumpWidget(
          MaterialApp(
            theme: dark ? khataDarkTheme() : khataLightTheme(),
            home: TransactionDetailScreen(db: db, id: sale),
          ),
        );
        await t.pumpAndSettle();
        await t.scrollUntilVisible(
          find.text('View receipt'),
          300,
          maxScrolls: 30,
          scrollable: find.byType(Scrollable).first,
        );
        await t.pumpAndSettle();
        expect(find.text('View receipt').hitTestable(), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.tap(find.text('View receipt'));
        await t.pumpAndSettle();
        expect(find.byType(ReceiptCard), findsOneWidget);
        expect(find.text('Share receipt').hitTestable(), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets('stock-only record detail does not show internal valuation', (
    t,
  ) async {
    final db = ShopDatabase.testing(NativeDatabase.memory());
    addTearDown(db.close);
    await db.openShop('open', 'Shop', 100000, []);
    await db.addProduct('Cable', 'C', '', 20000, null);
    final product = (await db.products()).single.read<String>('id');
    final stock = await db.postExistingStock(
      operationId: 'stock',
      productId: product,
      quantity: 2,
      unitCost: 10000,
    );
    await t.pumpWidget(
      MaterialApp(
        home: TransactionDetailScreen(db: db, id: stock),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Total'), findsNothing);
    expect(find.text('Payment: Cash'), findsNothing);
    expect(find.text('Cable x 2'), findsOneWidget);
    expect(find.textContaining('cost'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'HistoryRedesign initialRange fetches filtered once, collapses single-day range, and wraps day groups in ActivityCard',
    (t) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.openShop('open', 'Shop', 100000, []);
      final exp1 = await db.postCash(
        operationId: 'e1',
        kind: CashKind.expense,
        amount: 500,
        category: 'Tea',
        reason: 'Morning',
      );
      final exp2 = await db.postCash(
        operationId: 'e2',
        kind: CashKind.expense,
        amount: 700,
        category: 'Transport',
        reason: 'Delivery',
      );
      await db.customStatement(
        "UPDATE transactions SET local_day='2026-12-17' WHERE type='OPENING'",
      );
      await db.customStatement(
        "UPDATE transactions SET local_day='2026-12-18' WHERE id=?",
        [exp1],
      );
      await db.customStatement(
        "UPDATE transactions SET local_day='2026-12-19' WHERE id=?",
        [exp2],
      );
      final queries = _CountingQueries(db);
      final singleDay = DateTimeRange(
        start: DateTime(2026, 12, 19),
        end: DateTime(2026, 12, 19),
      );
      await t.pumpWidget(
        ProviderScope(
          overrides: [redesignQueriesProvider(db).overrideWithValue(queries)],
          child: MaterialApp(
            theme: khataLightTheme(),
            home: Scaffold(
              body: HistoryRedesign(
                db: db,
                initialRange: singleDay,
                onEntry: (_) {},
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(queries.calls, 1);
      expect(queries.lastFrom, '2026-12-19');
      expect(queries.lastTo, '2026-12-19');
      expect(find.text('19 Dec 2026'), findsOneWidget);
      expect(find.text('19 Dec 2026 – 19 Dec 2026'), findsNothing);
      expect(find.byType(ActivityCard), findsOneWidget);
      expect(find.text('Expense, Transport'), findsOneWidget);
      expect(find.text('Expense, Tea'), findsNothing);

      final chipScroll = t.widget<SingleChildScrollView>(
        find.byType(SingleChildScrollView).first,
      );
      expect(
        chipScroll.padding,
        const EdgeInsetsDirectional.fromSTEB(
          AppTokens.gap,
          AppTokens.innerGap,
          AppTokens.gap + 16,
          AppTokens.innerGap,
        ),
      );

      await t.tap(find.text('Clear filters'));
      await t.pumpAndSettle();
      expect(find.byType(ActivityCard), findsNWidgets(3));
      expect(find.byType(DateBand), findsNWidgets(3));
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Purchase TransactionDetail shows SectionCard and Freight row, and CancelEntrySheet uses accessible destructive FilledButton',
    (t) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.addProduct('Cable', 'C', '', 20000, null);
      final p = (await db.products()).single.read<String>('id');
      await db.openShop('open', 'Shop', 200000, []);
      final purchase = await db.postTrade(
        operationId: 'buy-freight',
        sale: false,
        lines: [TradeLine(p, 2, 10000)],
        freight: 1500,
        reference: 'INV-42',
        note: 'Supplier delivery',
      );
      for (final dark in [false, true]) {
        await t.pumpWidget(
          MaterialApp(
            theme: dark ? khataDarkTheme() : khataLightTheme(),
            home: TransactionDetailScreen(db: db, id: purchase),
          ),
        );
        await t.pumpAndSettle();
        expect(find.byType(SectionCard), findsNWidgets(3));
        final freightRow = t.widget<MoneyRow>(
          find
              .ancestor(
                of: find.text('Freight'),
                matching: find.byType(MoneyRow),
              )
              .first,
        );
        expect(freightRow.amount, 1500);
        final totalRow = t.widget<MoneyRow>(
          find
              .ancestor(of: find.text('Total'), matching: find.byType(MoneyRow))
              .first,
        );
        expect(totalRow.amount, 21500);
        expect(find.text('Invoice reference: INV-42'), findsOneWidget);
        expect(find.text('Note: Supplier delivery'), findsOneWidget);

        await t.tap(find.text('Cancel entry'));
        await t.pumpAndSettle();
        final confirm = t.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Cancel entry'),
        );
        final bg = confirm.style!.backgroundColor!.resolve({})!;
        final fg = confirm.style!.foregroundColor!.resolve({})!;
        final palette = KhataPalette(dark: dark);
        expect(bg, palette.error);
        expect(fg, dark ? AppTokens.ink : VisualTokens.onHero);
        expect(_contrastRatio(fg, bg), greaterThanOrEqualTo(4.5));
        expect(
          t.getSize(find.widgetWithText(FilledButton, 'Cancel entry')).height,
          greaterThanOrEqualTo(AppTokens.touch),
        );
        await t.tap(find.text('Keep'));
        await t.pumpAndSettle();
        await t.pumpWidget(const SizedBox());
      }
    },
  );
}

class _CountingQueries extends RedesignQueries {
  _CountingQueries(super.db);
  int calls = 0;
  String? lastFrom, lastTo;

  @override
  Future<List<ActivityItem>> activity({
    String? filter,
    String? from,
    String? to,
    int limit = 50,
    int offset = 0,
    int? beforeSequence,
  }) {
    calls++;
    lastFrom = from;
    lastTo = to;
    return super.activity(
      filter: filter,
      from: from,
      to: to,
      limit: limit,
      offset: offset,
      beforeSequence: beforeSequence,
    );
  }
}

double _contrastRatio(Color a, Color b) {
  final l1 = a.computeLuminance();
  final l2 = b.computeLuminance();
  final light = l1 > l2 ? l1 : l2;
  final dark = l1 > l2 ? l2 : l1;
  return (light + 0.05) / (dark + 0.05);
}
