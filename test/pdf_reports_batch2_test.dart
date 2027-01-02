import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/reports/pdf/cash_statement_pdf.dart';
import 'package:smart_khata_app/app/reports/pdf/owner_pdf_shell.dart';
import 'package:smart_khata_app/app/reports/pdf/pdf_report_page.dart';
import 'package:smart_khata_app/app/reports/pdf/stock_count_pdf.dart';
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

  test(
    'Stock count sheet matches db.stock() to the single paisa, handles empty shop, and hides cost/value in staff mode',
    () async {
      await db.openShop('open', 'Al-Noor Mobiles', 5000000, []);

      // Empty shop PDF bytes generate cleanly.
      final emptyData = await loadStockCountData(db);
      expect(emptyData.rows, isEmpty);
      expect(emptyData.totalValuePaisa, 0);
      expect(emptyData.totalValuePaisa, await db.stock());
      expectPdfHeader(await buildStockCountPdf(emptyData));
      expectPdfHeader(await buildStockCountPdf(emptyData, hideCost: true));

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
      await db.postTrade(
        operationId: 'buy-phone',
        sale: false,
        freight: 12345,
        lines: [
          TradeLine(
            phoneId,
            1,
            4000000,
            imeiUnits: const [ImeiUnitInput(imei1: '353915100000019')],
          ),
        ],
      );
      await db.postTrade(
        operationId: 'buy-cable',
        sale: false,
        lines: [TradeLine(cableId, 3, 17733)],
      );
      // Archive a product that still holds stock; it must remain in the count sheet total.
      await db.archive(cableId);
      // Active zero-stock product must be excluded from rows and ITEMS count.
      await addProduct(name: 'Out of Stock Case', code: 'OOS1', price: 30000);

      final data = await loadStockCountData(db);
      expect(data.rows.length, 2);
      expect(data.rows.any((r) => r.code == 'OOS1'), isFalse);
      expect(data.rows.every((r) => r.quantity > 0), isTrue);
      expect(data.totalQty, 4);
      expect(data.totalValuePaisa, await db.stock());

      final ownerPdf = await buildStockCountPdf(data, hideCost: false);
      final staffPdf = await buildStockCountPdf(data, hideCost: true);
      expectPdfHeader(ownerPdf);
      expectPdfHeader(staffPdf);

      // Staff PDF strictly omits cost/value labels and totals.
      final staffRaw = latin1.decode(staffPdf);
      expect(staffRaw.contains('STOCK VALUE'), isFalse);
      expect(staffRaw.contains('Total (PKR)'), isFalse);
      expect(staffPdf.length, lessThan(ownerPdf.length));
      await db.verifyLedger();
    },
  );

  test(
    'Cash statement reconciles Opening + Cash In - Cash Out == Closing to the single paisa across all movement types and Karachi boundaries',
    () async {
      final cableId = await addProduct(
        name: 'Charger',
        code: 'CH1',
        price: 100000,
      );
      await db.openShop('open', 'Al-Noor Mobiles', 2000000, []);
      final openTxId = (await db.history()).single.read<String>('id');
      await setLocalDay(openTxId, '2026-11-20');

      final buyId = await db.postTrade(
        operationId: 'buy-1',
        sale: false,
        lines: [TradeLine(cableId, 5, 50000)],
      );
      await setLocalDay(buyId, '2026-11-25');

      // Boundary UTC instant maps to 2026-12-01 in Asia/Karachi (+05:00).
      const boundaryUtc = '2026-11-30T19:05:00Z';
      expect(karachiDay(DateTime.parse(boundaryUtc)), '2026-12-01');
      final saleId = await db.postTrade(
        operationId: 'sale-1',
        sale: true,
        reference: 'INV-10',
        lines: [TradeLine(cableId, 2, 100050)],
      );
      await setLocalDay(saleId, '2026-12-01', utc: boundaryUtc);

      final expId = await db.postCash(
        operationId: 'exp-1',
        kind: CashKind.expense,
        amount: 30025,
        category: 'Rent',
        reason: 'Shop rent',
      );
      await setLocalDay(expId, '2026-12-05');

      final revExpId = await db.reverseEntry(
        operationId: 'rev-exp-1',
        originalId: expId,
        reason: 'Duplicate entry',
      );
      await setLocalDay(revExpId, '2026-12-06');

      final customerId = await db.createAccount(
        name: 'Ali',
        openingBalancePaisa: 50000,
      );
      final recvId = await db.postReceive(
        operationId: 'recv-1',
        accountId: customerId,
        amountPaisa: 25000,
      );
      await setLocalDay(recvId.transactionId, '2026-12-08');

      final supplierId = await db.createAccount(
        name: 'Sup',
        openingBalancePaisa: -40000,
      );
      final payId = await db.postPay(
        operationId: 'pay-1',
        accountId: supplierId,
        amountPaisa: 15000,
      );
      await setLocalDay(payId.transactionId, '2026-12-09');

      final invId = await db.postCash(
        operationId: 'inv-1',
        kind: CashKind.investment,
        amount: 100000,
        category: 'Investment',
        reason: 'Owner top-up',
      );
      await setLocalDay(invId, '2026-12-10');

      final wdId = await db.postCash(
        operationId: 'wd-1',
        kind: CashKind.withdrawal,
        amount: 40000,
        category: 'Owner',
        reason: 'Draw',
      );
      await setLocalDay(wdId, '2026-12-11');

      final incId = await db.postCash(
        operationId: 'inc-1',
        kind: CashKind.income,
        amount: 12000,
        category: 'Other income',
        reason: 'Service fee',
      );
      await setLocalDay(incId, '2026-12-12');

      final nov = await loadCashStatementData(
        db,
        fromIso: '2026-11-01',
        toIso: '2026-11-30',
      );
      final dec = await loadCashStatementData(
        db,
        fromIso: '2026-12-01',
        toIso: '2026-12-31',
      );
      final throughToday = await loadCashStatementData(
        db,
        fromIso: '2026-11-20',
        toIso: karachiDay(DateTime.now().toUtc()),
      );

      // Opening invariant across months.
      expect(nov.openingPaisa, 0);
      expect(nov.closingPaisa, dec.openingPaisa);
      expect(
        dec.openingPaisa + dec.totalCashInPaisa - dec.totalCashOutPaisa,
        dec.closingPaisa,
      );
      expect(dec.rows.last.balancePaisa, dec.closingPaisa);
      // Matches live db.cash() when range includes today.
      expect(throughToday.closingPaisa, await db.cash());

      // PDF bytes generated cleanly.
      expectPdfHeader(await buildCashStatementPdf(dec));
      // 31-day range check reused for Cash statement.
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
          DateTimeRange(
            start: DateTime(2026, 12, 1),
            end: DateTime(2027, 1, 1),
          ),
        ),
        isNotNull,
      );
      await db.verifyLedger();
    },
  );

  testWidgets(
    'Reports Hub shows all 5 live rows and opens Stock count sheet (with Hide cost toggle) & Cash statement',
    (tester) async {
      await db.openShop('open', 'Al-Noor Mobiles', 1000000, []);
      await tester.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: ReportsPage(db: db),
        ),
      );
      await tester.pumpAndSettle();

      for (final title in [
        'Closing report',
        'Sales report',
        'Day-wise profit',
        'Stock count sheet',
        'Cash statement',
      ]) {
        await tester.scrollUntilVisible(
          find.text(title),
          120,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text(title), findsOneWidget);
      }

      // Open Stock count sheet and toggle Hide cost (for staff).
      await tester.scrollUntilVisible(
        find.text('Stock count sheet'),
        -120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Stock count sheet'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stock count sheet'));
      await tester.pumpAndSettle();
      expect(find.byType(PdfReportPage), findsOneWidget);
      expect(find.text('Hide cost (for staff)'), findsOneWidget);
      expect(find.text('Stock value'), findsOneWidget);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(find.text('Stock value'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Open Cash statement.
      await tester.scrollUntilVisible(
        find.text('Cash statement'),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Cash statement'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cash statement'));
      await tester.pumpAndSettle();
      expect(find.byType(PdfReportPage), findsOneWidget);
      expect(find.text('Opening balance'), findsOneWidget);
      expect(find.text('Closing balance'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
