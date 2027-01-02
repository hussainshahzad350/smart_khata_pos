import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/reports/closing_report_queries.dart';
import 'package:smart_khata_app/app/reports/pdf/daywise_profit_pdf.dart';
import 'package:smart_khata_app/app/reports/pdf/owner_pdf_shell.dart';
import 'package:smart_khata_app/app/reports/pdf/pdf_report_page.dart';
import 'package:smart_khata_app/app/reports/pdf/sales_report_pdf.dart';
import 'package:smart_khata_app/app/reports_page.dart';
import 'package:smart_khata_app/core/display_dates.dart';
import 'package:smart_khata_app/data/shop_database.dart';
import 'package:smart_khata_app/data/trade.dart';

void main() {
  late ShopDatabase db;

  setUp(() {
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

  void expectPdfHeader(List<int> bytes) {
    expect(bytes.length, greaterThan(200));
    expect(ascii.decode(bytes.sublist(0, 5)), '%PDF-');
  }

  test('validatePdfRange enforces max 31 inclusive days', () {
    expect(
      validatePdfRange(
        DateTimeRange(start: DateTime(2026, 12, 1), end: DateTime(2026, 12, 1)),
      ),
      isNull,
    );
    expect(
      validatePdfRange(
        DateTimeRange(
          start: DateTime(2026, 12, 1),
          end: DateTime(2026, 12, 31),
        ),
      ),
      isNull,
    );
    expect(
      validatePdfRange(
        DateTimeRange(start: DateTime(2026, 12, 1), end: DateTime(2027, 1, 1)),
      ),
      isNotNull,
    );
    expect(
      validatePdfRange(
        DateTimeRange(
          start: DateTime(2026, 11, 1),
          end: DateTime(2026, 11, 30),
        ),
      ),
      isNull,
    );
  });

  test('Empty month PDFs generate valid non-empty %PDF- bytes', () async {
    await db.openShop('open', 'Al-Noor Mobiles', 500000, []);
    final salesData = await loadSalesReportData(
      db,
      fromIso: '2026-12-01',
      toIso: '2026-12-31',
    );
    final dayWiseData = await loadDayWiseProfitData(
      db,
      fromIso: '2026-12-01',
      toIso: '2026-12-31',
    );

    expect(salesData.lines, isEmpty);
    expect(salesData.totalSellPaisa, 0);
    expect(dayWiseData.days, isEmpty);

    expectPdfHeader(await buildSalesReportPdf(salesData));
    expectPdfHeader(await buildDayWiseProfitPdf(dayWiseData));
  });

  test(
    'Sales report & Day-wise profit reconcile to single paisa with ClosingReportQueries across returns, reversals, archived items, and Karachi boundaries',
    () async {
      final phoneId = await addProduct(
        name: 'Galaxy A15',
        code: 'A15',
        price: 5500000,
        mode: TrackingMode.imei,
      );
      final cableId = await addProduct(
        name: 'USB Cable',
        code: 'CB1',
        price: 50000,
      );
      await db.openShop('open', 'Al-Noor Mobiles', 50000000, []);

      final buyPhoneId = await db.postTrade(
        operationId: 'buy-phone',
        sale: false,
        freight: 50000,
        lines: [
          TradeLine(
            phoneId,
            2,
            4000000,
            imeiUnits: const [
              ImeiUnitInput(imei1: '353915100000019'),
              ImeiUnitInput(imei1: '353915100000027'),
            ],
          ),
        ],
      );
      await setLocalDay(buyPhoneId, '2026-11-25');
      final units = await db.inStockImeiUnits(phoneId);
      final u1 = units[0].read<String>('id');
      final u2 = units[1].read<String>('id');
      final buyPhoneLineId = (await db.transactionLines(
        buyPhoneId,
      )).single.read<String>('id');

      // Nov sale reversed in Dec (cross-month reversal).
      final novSaleId = await db.postTrade(
        operationId: 'nov-sale',
        sale: true,
        reference: 'INV-101',
        lines: [
          TradeLine(phoneId, 1, 5100050, imeiUnitIds: [u1]),
        ],
      );
      await setLocalDay(novSaleId, '2026-11-29');

      final decRevId = await db.cancelLatest(
        operationId: 'dec-rev',
        originalId: novSaleId,
        reason: 'Wrong invoice',
      );
      await setLocalDay(decRevId, '2026-12-01');

      // Freighted IMEI purchase return in Dec -> produces costVariancePaisa.
      final prId = await db.postPurchaseReturn(
        operationId: 'pr-phone',
        originalPurchaseId: buyPhoneId,
        lines: [
          PurchaseReturnLineInput(
            originalLineId: buyPhoneLineId,
            quantity: 1,
            imeiUnitIds: [u2],
          ),
        ],
        reason: 'Box defect',
      );
      await setLocalDay(prId, '2026-12-02');

      // Late-night UTC sale that belongs to 2026-12-01 in Asia/Karachi (+05:00).
      final buyCableId = await db.postTrade(
        operationId: 'buy-cable',
        sale: false,
        lines: [TradeLine(cableId, 5, 20033)],
      );
      await setLocalDay(buyCableId, '2026-11-28');

      final boundarySaleId = await db.postTrade(
        operationId: 'sale-boundary',
        sale: true,
        reference: 'INV-202',
        lines: [TradeLine(cableId, 3, 50075)],
      );
      const boundaryUtc = '2026-11-30T19:05:00Z';
      expect(karachiDay(DateTime.parse(boundaryUtc)), '2026-12-01');
      await setLocalDay(boundarySaleId, '2026-12-01', utc: boundaryUtc);

      final cableLineId = (await db.transactionLines(
        boundarySaleId,
      )).single.read<String>('id');
      final retId = await db.postSaleReturn(
        operationId: 'ret-cable',
        originalSaleId: boundarySaleId,
        lines: [
          SaleReturnLineInput(
            originalLineId: cableLineId,
            quantity: 1,
            damagedLoss: true,
          ),
        ],
        reason: 'Broken connector',
      );
      await setLocalDay(retId, '2026-12-05');

      // Archive both products; reporting must still include them.
      await db.archive(phoneId);
      await db.archive(cableId);

      // Profit adjustments in December.
      final incId = await db.postCash(
        operationId: 'inc-dec',
        kind: CashKind.income,
        amount: 40000,
        category: 'Other income',
        reason: 'Service tip',
      );
      await setLocalDay(incId, '2026-12-10');
      final expId = await db.postCash(
        operationId: 'exp-dec',
        kind: CashKind.expense,
        amount: 15000,
        category: 'Rent',
        reason: 'Shop rent',
      );
      await setLocalDay(expId, '2026-12-12');
      final cashNow = await db.cash();
      final adjId = await db.postCash(
        operationId: 'adj-dec',
        kind: CashKind.adjustment,
        amount: cashNow + 305,
        category: 'Cash count',
        reason: 'Surplus',
      );
      await setLocalDay(adjId, '2026-12-15');

      const fromIso = '2026-12-01';
      const toIso = '2026-12-31';

      final closing = await ClosingReportQueries(
        db,
      ).load(from: fromIso, to: toIso);
      final sales = await loadSalesReportData(
        db,
        fromIso: fromIso,
        toIso: toIso,
      );
      final dayWise = await loadDayWiseProfitData(
        db,
        fromIso: fromIso,
        toIso: toIso,
      );

      // Exact single-paisa reconciliation for Sales report.
      expect(sales.totalSellPaisa, closing.netSalesPaisa);
      expect(sales.totalCostPaisa, closing.totalSplitCostPaisa);
      expect(sales.totalProfitPaisa, closing.totalSplitProfitPaisa);
      // Verify IMEI number is populated on the reversed mobile sale line.
      expect(sales.lines.any((l) => l.imeis.contains('353915100000019')), true);
      expect(sales.lines.any((l) => l.invoiceNumber == 'INV-101'), true);
      expect(sales.lines.any((l) => l.invoiceNumber == 'INV-202'), true);

      // Exact single-paisa reconciliation for Day-wise profit.
      final sumAcc = dayWise.days.fold<int>(
        0,
        (s, d) => s + d.accessoriesProfitPaisa,
      );
      final sumMob = dayWise.days.fold<int>(
        0,
        (s, d) => s + d.mobilesProfitPaisa,
      );
      final sumTotal = dayWise.days.fold<int>(
        0,
        (s, d) => s + d.totalProfitPaisa,
      );
      expect(sumAcc, closing.accessories.profitPaisa);
      expect(sumMob, closing.mobiles.profitPaisa);
      expect(sumTotal, closing.totalSplitProfitPaisa);
      expect(dayWise.closing.netProfitPaisa, closing.netProfitPaisa);
      expect(dayWise.closing.costVariancePaisa, isNot(0));

      // Verify both PDFs render cleanly.
      expectPdfHeader(await buildSalesReportPdf(sales));
      expectPdfHeader(await buildDayWiseProfitPdf(dayWise));
      await db.verifyLedger();
    },
  );

  testWidgets(
    'Reports Hub shows all 3 live rows and opens Sales report & Day-wise profit PDF pages',
    (tester) async {
      await db.openShop('open', 'Al-Noor Mobiles', 1000000, []);
      await tester.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: ReportsPage(db: db),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Business reports'), findsOneWidget);
      expect(find.text('Closing report'), findsOneWidget);
      expect(find.text('Sales report'), findsOneWidget);
      expect(find.text('Day-wise profit'), findsOneWidget);

      await tester.tap(find.text('Sales report'));
      await tester.pumpAndSettle();
      expect(find.byType(PdfReportPage), findsOneWidget);
      expect(find.text('Share PDF'), findsOneWidget);
      expect(find.text('Save PDF'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Day-wise profit'));
      await tester.pumpAndSettle();
      expect(find.byType(PdfReportPage), findsOneWidget);
      expect(find.text('Share PDF'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
