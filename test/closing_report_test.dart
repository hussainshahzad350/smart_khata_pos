import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/history_redesign.dart';
import 'package:smart_khata_app/app/reports/closing_report_models.dart';
import 'package:smart_khata_app/app/reports/closing_report_queries.dart';
import 'package:smart_khata_app/app/reports_page.dart';
import 'package:smart_khata_app/core/display_dates.dart';
import 'package:smart_khata_app/data/shop_database.dart';
import 'package:smart_khata_app/data/trade.dart';

void main() {
  late ShopDatabase db;

  setUp(() async {
    db = ShopDatabase.testing(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  Future<String> addProduct({
    required String name,
    required String code,
    required int price,
    TrackingMode mode = TrackingMode.quantity,
  }) async {
    await db.addProduct(name, code, '', price, null, trackingMode: mode);
    final rows = await db.products();
    return rows
        .firstWhere((r) => r.read<String>('code') == code)
        .read<String>('id');
  }

  Future<void> setLocalDay(String txId, String localDay, {String? utc}) async {
    if (utc != null) {
      await db.customStatement(
        'UPDATE transactions SET local_day=?, posted_at_utc=? WHERE id=?',
        [localDay, utc, txId],
      );
    } else {
      await db.customStatement(
        'UPDATE transactions SET local_day=? WHERE id=?',
        [localDay, txId],
      );
    }
  }

  void expectExactReconciliation(ClosingReportData data) {
    // 1. Net sales split matches ledger sales_paisa exactly.
    expect(
      data.mobiles.salesPaisa + data.accessories.salesPaisa,
      data.report.amounts['sales_paisa'],
    );
    // 2. Split cost + costVariance matches ledger cogs_paisa exactly.
    expect(
      data.mobiles.costPaisa +
          data.accessories.costPaisa +
          data.costVariancePaisa,
      data.report.amounts['cogs_paisa'],
    );
    // 3. Full Net Profit equation matches LedgerReport.profit to the single paisa.
    final reconstructed =
        (data.mobiles.profitPaisa + data.accessories.profitPaisa) -
        data.costVariancePaisa +
        data.otherIncomePaisa -
        data.expensePaisa -
        data.stockLossPaisa +
        data.cashAdjustmentPaisa;
    expect(reconstructed, data.report.profit);
    expect(reconstructed, data.netProfitPaisa);
    // 4. Expense breakdown sums exactly to expense_paisa.
    final expenseSum = data.expensesByCategory.fold<int>(
      0,
      (sum, row) => sum + row.amountPaisa,
    );
    expect(expenseSum, data.expensePaisa);
  }

  test(
    'Standard month reconciles to the single paisa and excludes non-profit types',
    () async {
      final phoneId = await addProduct(
        name: 'Galaxy A15',
        code: 'A15',
        price: 5500000,
        mode: TrackingMode.imei,
      );
      final cableId = await addProduct(
        name: 'USB Cable',
        code: 'USB1',
        price: 50000,
      );
      await db.openShop('open', 'Smart Khata', 20000000, []);

      // Buy 1 IMEI phone and 10 cables.
      await db.postTrade(
        operationId: 'buy-phone',
        sale: false,
        lines: [
          TradeLine(
            phoneId,
            1,
            4200000,
            imeiUnits: const [ImeiUnitInput(imei1: '353915100000019')],
          ),
        ],
      );
      await db.postTrade(
        operationId: 'buy-cables',
        sale: false,
        lines: [TradeLine(cableId, 10, 25033)],
      );

      final unitId = (await db.inStockImeiUnits(
        phoneId,
      )).single.read<String>('id');

      // Sell 1 phone and 3 cables (with odd paisa for exact reconciliation check).
      await db.postTrade(
        operationId: 'sell-phone',
        sale: true,
        lines: [
          TradeLine(phoneId, 1, 5150075, imeiUnitIds: [unitId]),
        ],
      );
      await db.postTrade(
        operationId: 'sell-cables',
        sale: true,
        lines: [TradeLine(cableId, 3, 50050)],
      );

      // Profit-affecting cash/stock entries.
      await db.postCash(
        operationId: 'inc-1',
        kind: CashKind.income,
        amount: 120025,
        category: 'Other income',
        reason: 'Repair tip',
      );
      await db.postCash(
        operationId: 'exp-1',
        kind: CashKind.expense,
        amount: 50000,
        category: 'Rent',
        reason: 'December rent',
      );
      await db.postStockLoss(
        operationId: 'loss-1',
        productId: cableId,
        quantity: 1,
        reason: 'Damaged',
      );
      final cashNow = await db.cash();
      await db.postCash(
        operationId: 'adj-1',
        kind: CashKind.adjustment,
        amount: cashNow + 505,
        category: 'Cash count',
        reason: 'Surplus coin',
      );

      // Non-profit types: ACCOUNT_OPENING, RECEIVE, PAY, INVESTMENT, WITHDRAWAL.
      final customerId = await db.createAccount(
        name: 'Ali',
        openingBalancePaisa: 300000,
        operationId: 'acct-open-ali',
      );
      await db.postReceive(
        operationId: 'recv-1',
        accountId: customerId,
        amountPaisa: 100000,
      );
      final supplierId = await db.createAccount(
        name: 'Supplier',
        openingBalancePaisa: -200000,
        operationId: 'acct-open-sup',
      );
      await db.postPay(
        operationId: 'pay-1',
        accountId: supplierId,
        amountPaisa: 50000,
      );
      await db.postCash(
        operationId: 'inv-1',
        kind: CashKind.investment,
        amount: 100000,
        category: 'Investment',
        reason: 'Extra cash',
      );
      await db.postCash(
        operationId: 'wd-1',
        kind: CashKind.withdrawal,
        amount: 25000,
        category: 'Owner',
        reason: 'Draw',
      );

      final data = await ClosingReportQueries(db).load();
      expectExactReconciliation(data);
      expect(data.costVariancePaisa, 0);
      expect(data.mobiles.salesPaisa, 5150075);
      expect(data.mobiles.costPaisa, 4200000);
      expect(data.accessories.salesPaisa, 150150);
      expect(data.otherIncomePaisa, 120025);
      expect(data.expensePaisa, 50000);
      expect(data.stockLossPaisa, 25033);
      expect(data.cashAdjustmentPaisa, 505);
      expect(data.ownerInvestedPaisa, 100000);
      expect(data.ownerWithdrewPaisa, 25000);
      expect(data.receivablesPaisa, 200000);
      expect(data.payablesPaisa, 150000);

      // Verify exact profit excludes RECEIVE, PAY, ACCOUNT_OPENING, INVESTMENT, WITHDRAWAL.
      final expectedProfit =
          (5150075 - 4200000) +
          (150150 - 3 * 25033) +
          120025 -
          50000 -
          25033 +
          505;
      expect(data.netProfitPaisa, expectedProfit);
      await db.verifyLedger();
    },
  );

  test('Archived IMEI and QUANTITY products remain split accurately', () async {
    final phoneId = await addProduct(
      name: 'Old Phone',
      code: 'OLD1',
      price: 3000000,
      mode: TrackingMode.imei,
    );
    final accId = await addProduct(
      name: 'Old Charger',
      code: 'CHG1',
      price: 100000,
    );
    await db.openShop('open', 'Shop', 10000000, []);
    await db.postTrade(
      operationId: 'bp',
      sale: false,
      lines: [
        TradeLine(
          phoneId,
          1,
          2000000,
          imeiUnits: const [ImeiUnitInput(imei1: '353915100000027')],
        ),
      ],
    );
    await db.postTrade(
      operationId: 'ba',
      sale: false,
      lines: [TradeLine(accId, 2, 60000)],
    );
    final unitId = (await db.inStockImeiUnits(
      phoneId,
    )).single.read<String>('id');
    await db.postTrade(
      operationId: 'sp',
      sale: true,
      lines: [
        TradeLine(phoneId, 1, 2500000, imeiUnitIds: [unitId]),
      ],
    );
    await db.postTrade(
      operationId: 'sa',
      sale: true,
      lines: [TradeLine(accId, 1, 90000)],
    );
    await db.archive(phoneId);
    await db.archive(accId);

    final data = await ClosingReportQueries(db).load();
    expectExactReconciliation(data);
    expect(data.mobiles.salesPaisa, 2500000);
    expect(data.mobiles.profitPaisa, 500000);
    expect(data.accessories.salesPaisa, 90000);
    expect(data.accessories.profitPaisa, 30000);
  });

  test(
    'Cross-month reversal, DAMAGED_LOSS return, PURCHASE_RETURN variance, and stock INVESTMENT reversal variance reconcile',
    () async {
      final phoneId = await addProduct(
        name: 'Pixel 7',
        code: 'PX7',
        price: 9000000,
        mode: TrackingMode.imei,
      );
      final cableId = await addProduct(
        name: 'Cable',
        code: 'CB1',
        price: 50000,
      );
      await db.openShop('open', 'Shop', 50000000, []);

      // 1. Cross-month IMEI sale (Nov) reversed in Dec.
      final buyPhoneId = await db.postTrade(
        operationId: 'buy-px',
        sale: false,
        freight: 50000, // freighted IMEI to test PURCHASE_RETURN variance too
        lines: [
          TradeLine(
            phoneId,
            2,
            5000000,
            imeiUnits: const [
              ImeiUnitInput(imei1: '353915100000035'),
              ImeiUnitInput(imei1: '353915100000043'),
            ],
          ),
        ],
      );
      await setLocalDay(buyPhoneId, '2026-11-10');
      final units = await db.inStockImeiUnits(phoneId);
      final u1 = units[0].read<String>('id');
      final u2 = units[1].read<String>('id');
      final origLineId = (await db.transactionLines(
        buyPhoneId,
      )).single.read<String>('id');

      final novSaleId = await db.postTrade(
        operationId: 'nov-sale',
        sale: true,
        lines: [
          TradeLine(phoneId, 1, 7000000, imeiUnitIds: [u1]),
        ],
      );
      await setLocalDay(novSaleId, '2026-11-28');

      final decRevId = await db.cancelLatest(
        operationId: 'dec-rev',
        originalId: novSaleId,
        reason: 'Cancelled in Dec',
      );
      await setLocalDay(decRevId, '2026-12-02');

      // 2. Freighted IMEI purchase return in Dec -> costVariance == 25000 (freight portion).
      final prId = await db.postPurchaseReturn(
        operationId: 'pr-px',
        originalPurchaseId: buyPhoneId,
        lines: [
          PurchaseReturnLineInput(
            originalLineId: origLineId,
            quantity: 1,
            imeiUnitIds: [u2],
          ),
        ],
        reason: 'Supplier defect',
      );
      await setLocalDay(prId, '2026-12-05');

      // 3. DAMAGED_LOSS sale return in Dec (no double-count!).
      final buyCableId = await db.postTrade(
        operationId: 'buy-cb',
        sale: false,
        lines: [TradeLine(cableId, 4, 20000)],
      );
      await setLocalDay(buyCableId, '2026-12-01');
      final saleCableId = await db.postTrade(
        operationId: 'sale-cb',
        sale: true,
        lines: [TradeLine(cableId, 2, 50000)],
      );
      await setLocalDay(saleCableId, '2026-12-03');
      final saleCableLineId = (await db.transactionLines(
        saleCableId,
      )).single.read<String>('id');
      final retDamagedId = await db.postSaleReturn(
        operationId: 'ret-dmg',
        originalSaleId: saleCableId,
        lines: [
          SaleReturnLineInput(
            originalLineId: saleCableLineId,
            quantity: 1,
            damagedLoss: true,
          ),
        ],
        reason: 'Broken pin',
      );
      await setLocalDay(retDamagedId, '2026-12-04');

      // 4. Stock-only INVESTMENT reversed after weighted-average cost drift.
      final invStockId = await db.postExistingStock(
        operationId: 'inv-stock',
        productId: cableId,
        quantity: 2,
        unitCost: 10000,
      );
      await setLocalDay(invStockId, '2026-12-06');
      final buyCable2Id = await db.postTrade(
        operationId: 'buy-cb2',
        sale: false,
        lines: [TradeLine(cableId, 2, 40000)],
      );
      await setLocalDay(buyCable2Id, '2026-12-07');
      final revInvId = await db.reverseEntry(
        operationId: 'rev-inv',
        originalId: invStockId,
        reason: 'Wrong count',
      );
      await setLocalDay(revInvId, '2026-12-08');

      final nov = await ClosingReportQueries(
        db,
      ).load(from: '2026-11-01', to: '2026-11-30');
      final dec = await ClosingReportQueries(
        db,
      ).load(from: '2026-12-01', to: '2026-12-31');
      final year = await ClosingReportQueries(
        db,
      ).load(from: '2026-01-01', to: '2026-12-31');

      expectExactReconciliation(nov);
      expectExactReconciliation(dec);
      expectExactReconciliation(year);

      // Cross-month reversal negated the mobile sale in December.
      expect(nov.mobiles.salesPaisa, 7000000);
      expect(dec.mobiles.salesPaisa, -7000000);
      expect(year.mobiles.salesPaisa, 0);

      // DAMAGED_LOSS return reduced net sales and put cost into stock_loss_paisa only once.
      expect(dec.accessories.salesPaisa, 50000); // 100000 - 50000
      expect(dec.totalReturnsPaisa, 50000);
      expect(dec.stockLossPaisa, 20000);

      // costVariance captures both the freighted IMEI purchase return and stock-only INVESTMENT reversal.
      expect(dec.costVariancePaisa, isNot(0));
      await db.verifyLedger();
    },
  );

  test(
    'Expenses breakdown keeps legacy Owner expense, excludes WITHDRAWAL, and nets reversals',
    () async {
      await db.openShop('open', 'Shop', 5000000, []);
      await db.postCash(
        operationId: 'exp-rent',
        kind: CashKind.expense,
        amount: 300000,
        category: 'Rent',
        reason: 'Shop rent',
      );
      await db.postCash(
        operationId: 'exp-owner-legacy',
        kind: CashKind.expense,
        amount: 75000,
        category: 'Owner',
        reason: 'Legacy expense',
      );
      final expReversedId = await db.postCash(
        operationId: 'exp-elec',
        kind: CashKind.expense,
        amount: 50000,
        category: 'Electricity',
        reason: 'Duplicate bill',
      );
      await db.reverseEntry(
        operationId: 'rev-elec',
        originalId: expReversedId,
        reason: 'Entered twice',
      );
      await db.postCash(
        operationId: 'wd-owner',
        kind: CashKind.withdrawal,
        amount: 100000,
        category: 'Owner',
        reason: 'Personal draw',
      );

      final data = await ClosingReportQueries(db).load();
      expectExactReconciliation(data);
      expect(data.expensePaisa, 375000);
      expect(data.ownerWithdrewPaisa, 100000);
      expect(
        {
          for (final row in data.expensesByCategory)
            row.category: row.amountPaisa,
        },
        {'Rent': 300000, 'Owner': 75000},
      );
    },
  );

  test(
    'Asia/Karachi UTC+05:00 boundary maps 2026-11-30T19:05:00Z to Dec 2026',
    () async {
      const utcInstant = '2026-11-30T19:05:00Z';
      final pktDay = karachiDay(DateTime.parse(utcInstant));
      expect(pktDay, '2026-12-01');

      await db.openShop('open', 'Shop', 1000000, []);
      final incId = await db.postCash(
        operationId: 'boundary-inc',
        kind: CashKind.income,
        amount: 42000,
        category: 'Other income',
        reason: 'Late night sale tip',
      );
      await setLocalDay(incId, pktDay, utc: utcInstant);

      final nov = await ClosingReportQueries(
        db,
      ).load(from: '2026-11-01', to: '2026-11-30');
      final dec = await ClosingReportQueries(
        db,
      ).load(from: '2026-12-01', to: '2026-12-31');

      expect(nov.otherIncomePaisa, 0);
      expect(dec.otherIncomePaisa, 42000);

      // Quick verification helper on raw SQL.
      final count =
          (await db
                  .customSelect(
                    'SELECT COUNT(*) AS n FROM transactions WHERE id=? AND local_day=?',
                    variables: [Variable(incId), const Variable('2026-12-01')],
                  )
                  .getSingle())
              .read<int>('n');
      expect(count, 1);
    },
  );

  test(
    'Margin % integer math rounds half-up and hides on non-positive sales',
    () {
      expect(computeMarginTenths(100, 0), isNull);
      expect(computeMarginTenths(100, -50), isNull);
      expect(computeMarginTenths(1425, 10000), 143); // 14.25% -> 14.3%
      expect(formatMarginTenths(143), '14.3%');
      expect(formatMarginTenths(-35), '\u22123.5%');
    },
  );

  testWidgets(
    'Closing report stepper, RTL chevrons, As of today badge, expandable Expenses, and filtered View transactions',
    (tester) async {
      final accId = await addProduct(
        name: 'Adapter',
        code: 'AD1',
        price: 100000,
      );
      await db.openShop('open', 'Shop', 1000000, []);
      await db.postTrade(
        operationId: 'buy-ad',
        sale: false,
        lines: [TradeLine(accId, 2, 40000)],
      );
      await db.postTrade(
        operationId: 'sell-ad',
        sale: true,
        lines: [TradeLine(accId, 1, 100000)],
      );
      await db.postCash(
        operationId: 'exp-rent',
        kind: CashKind.expense,
        amount: 20000,
        category: 'Rent',
        reason: 'Rent',
      );
      await db.postCash(
        operationId: 'exp-tea',
        kind: CashKind.expense,
        amount: 5000,
        category: 'Other',
        reason: 'Tea',
      );

      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.rtl,
          child: MaterialApp(
            theme: khataLightTheme(),
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: ReportsPage(db: db),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Initial frame lands on the calm Reports Hub.
      expect(tester.takeException(), isNull);
      expect(find.text('Business reports'), findsOneWidget);
      expect(find.text('Closing report'), findsOneWidget);
      expect(
        find.text('Monthly & yearly profit, mobiles vs accessories'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.text('View transactions'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('View transactions'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Closing report'),
        -150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Closing report'));
      await tester.pumpAndSettle();

      // Tap Closing report to push the dedicated ClosingReportPage.
      await tester.tap(find.text('Closing report'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Single pill row with exact 6 options.
      for (final pill in [
        'Month',
        'Year',
        'Today',
        '7 days',
        '30 days',
        'Custom',
      ]) {
        expect(find.widgetWithText(ChoiceChip, pill), findsOneWidget);
      }

      // Next button is disabled on current Asia/Karachi month.
      final nextBtn = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.navigate_next),
      );
      expect(nextBtn.onPressed, isNull);

      // Stepper hides when switching to a quick preset (Today) and returns on Month.
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Today'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Today'));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithIcon(IconButton, Icons.navigate_before),
        findsNothing,
      );
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Month'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Month'));
      await tester.pumpAndSettle();

      // Step back to previous month -> shows "As of today" badge and enables Next.
      await tester.tap(find.widgetWithIcon(IconButton, Icons.navigate_before));
      await tester.pumpAndSettle();
      final nextBtnAfter = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.navigate_next),
      );
      expect(nextBtnAfter.onPressed, isNotNull);
      await tester.scrollUntilVisible(
        find.text('As of today'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('As of today'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.widgetWithText(ChoiceChip, 'Year'),
        -150,
        scrollable: find.byType(Scrollable).first,
      );

      // Switch to Year mode and back to current month.
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Year'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Year'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Month'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Month'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.widgetWithIcon(IconButton, Icons.navigate_next),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithIcon(IconButton, Icons.navigate_next));
      await tester.pumpAndSettle();

      // Card 2 renamed to Sales & profit; Card 3 renamed to Profit breakdown with no repeating PKR on sub-rows.
      await tester.scrollUntilVisible(
        find.text('Sales & profit'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Sales & profit'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Profit breakdown'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Profit breakdown'), findsOneWidget);

      // Verify zero PKR prefixes inside Profit breakdown sub-rows.
      final breakdownCard = find.ancestor(
        of: find.text('Profit breakdown'),
        matching: find.byType(SectionCard),
      );
      final breakdownAmounts = tester.widgetList<AmountText>(
        find.descendant(of: breakdownCard, matching: find.byType(AmountText)),
      );
      for (final amt in breakdownAmounts) {
        expect(amt.currency, isEmpty);
      }

      // Expand Expenses breakdown on tap.
      expect(find.text('Rent'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Less: Expenses'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Less: Expenses'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Less: Expenses'));
      await tester.pumpAndSettle();
      expect(find.text('Rent'), findsOneWidget);
      expect(find.text('Other'), findsOneWidget);

      // Bottom card routes to HistoryRedesign filtered to the active period.
      final viewTxFinder = find.textContaining('transactions');
      await tester.scrollUntilVisible(
        viewTxFinder,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(viewTxFinder);
      await tester.pumpAndSettle();
      await tester.tap(viewTxFinder);
      await tester.pumpAndSettle();
      expect(find.byType(HistoryRedesign), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
