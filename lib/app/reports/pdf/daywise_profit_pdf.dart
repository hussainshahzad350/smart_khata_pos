import 'dart:typed_data';

import 'package:drift/drift.dart' show Variable;
import 'package:pdf/widgets.dart' as pw;

import '../../../core/display_dates.dart';
import '../../../core/finance.dart';
import '../../../data/shop_database.dart';
import '../closing_report_models.dart';
import '../closing_report_queries.dart';
import 'owner_pdf_shell.dart';

/// One active `Asia/Karachi` calendar day in the Day-wise profit PDF.
class DayWiseProfitRow {
  const DayWiseProfitRow({
    required this.localDay,
    required this.accessoriesProfitPaisa,
    required this.mobilesProfitPaisa,
  });

  final String localDay;
  final int accessoriesProfitPaisa;
  final int mobilesProfitPaisa;

  int get totalProfitPaisa => checkedSigned(
    BigInt.from(accessoriesProfitPaisa) + BigInt.from(mobilesProfitPaisa),
  );
}

/// Complete data payload for the Day-wise profit PDF.
class DayWiseProfitData {
  const DayWiseProfitData({
    required this.shopName,
    required this.fromIso,
    required this.toIso,
    required this.days,
    required this.closing,
  });

  final String shopName;
  final String fromIso;
  final String toIso;
  final List<DayWiseProfitRow> days;
  final ClosingReportData closing;
}

/// Queries per-day gross profit split (`Accessories` / `Mobiles`) paired with
/// the exact [ClosingReportData] reconciliation summary.
Future<DayWiseProfitData> loadDayWiseProfitData(
  ShopDatabase db, {
  required String fromIso,
  required String toIso,
}) async {
  final shopName = await loadPdfShopName(db);
  final closing = await ClosingReportQueries(db).load(from: fromIso, to: toIso);

  final rows = await db
      .customSelect(
        'SELECT '
        '  t.local_day AS local_day, '
        '  p.tracking_mode AS tracking_mode, '
        '  COALESCE(SUM('
        '    CASE '
        "      WHEN COALESCE(orig.type, t.type) = 'SALE' THEN "
        "        CASE WHEN t.type = 'REVERSAL' THEN -(l.revenue_paisa - l.cost_paisa) ELSE (l.revenue_paisa - l.cost_paisa) END "
        "      WHEN COALESCE(orig.type, t.type) = 'SALE_RETURN' THEN "
        "        CASE WHEN t.type = 'REVERSAL' THEN (l.revenue_paisa - l.cost_paisa) ELSE -(l.revenue_paisa - l.cost_paisa) END "
        '      ELSE 0 '
        '    END'
        '  ), 0) AS profit_paisa '
        'FROM transactions t '
        'LEFT JOIN transactions orig ON orig.id = t.reverses_id '
        'JOIN transaction_lines l ON l.transaction_id = COALESCE(t.reverses_id, t.id) '
        'JOIN products p ON p.id = l.product_id '
        "WHERE COALESCE(orig.type, t.type) IN ('SALE', 'SALE_RETURN') "
        '  AND t.local_day >= ? '
        '  AND t.local_day <= ? '
        'GROUP BY t.local_day, p.tracking_mode '
        'ORDER BY t.local_day ASC',
        variables: [Variable(fromIso), Variable(toIso)],
      )
      .get();

  final byDay = <String, ({int acc, int mob})>{};
  for (final r in rows) {
    final day = r.read<String>('local_day');
    final mode = r.read<String>('tracking_mode');
    final profit = r.read<int>('profit_paisa');
    final prev = byDay[day] ?? (acc: 0, mob: 0);
    byDay[day] = mode == 'IMEI'
        ? (acc: prev.acc, mob: prev.mob + profit)
        : (acc: prev.acc + profit, mob: prev.mob);
  }

  final dayList = [
    for (final entry in byDay.entries)
      DayWiseProfitRow(
        localDay: entry.key,
        accessoriesProfitPaisa: entry.value.acc,
        mobilesProfitPaisa: entry.value.mob,
      ),
  ];

  return DayWiseProfitData(
    shopName: shopName,
    fromIso: fromIso,
    toIso: toIso,
    days: dayList,
    closing: closing,
  );
}

/// Renders the owner-only A4 Day-wise profit PDF bytes.
Future<Uint8List> buildDayWiseProfitPdf(
  DayWiseProfitData data, {
  DateTime? generatedAtUtc,
}) {
  final c = data.closing;
  final dateRangeLabel = data.fromIso == data.toIso
      ? readableDate(data.fromIso)
      : '${readableDate(data.fromIso)} - ${readableDate(data.toIso)}';

  final kpis = [
    PdfKpiItem(label: 'ACTIVE DAYS', value: '${data.days.length}'),
    PdfKpiItem(
      label: 'GROSS PROFIT',
      value: formatPdfPkr(c.totalSplitProfitPaisa, signed: true),
      isNegative: c.totalSplitProfitPaisa < 0,
    ),
    PdfKpiItem(
      label: 'EXPENSES',
      value: formatPdfPkr(-c.expensePaisa, signed: c.expensePaisa != 0),
    ),
    PdfKpiItem(
      label: 'NET PROFIT',
      value: formatPdfPkr(c.netProfitPaisa, signed: true),
      isNegative: c.netProfitPaisa < 0,
    ),
  ];

  final summaryRows = <({String label, int amount, bool bold})>[
    (label: 'Gross profit', amount: c.totalSplitProfitPaisa, bold: false),
    if (c.otherIncomePaisa != 0)
      (label: 'Add: Other income', amount: c.otherIncomePaisa, bold: false),
    (label: 'Less: Expenses', amount: -c.expensePaisa, bold: false),
    if (c.stockLossPaisa != 0)
      (label: 'Less: Stock loss', amount: -c.stockLossPaisa, bold: false),
    if (c.costVariancePaisa != 0)
      (label: 'Cost adjustments', amount: -c.costVariancePaisa, bold: false),
    if (c.cashAdjustmentPaisa != 0)
      (label: 'Cash difference', amount: c.cashAdjustmentPaisa, bold: false),
    (label: 'Net profit', amount: c.netProfitPaisa, bold: true),
  ];

  final content = <pw.Widget>[
    if (data.days.isEmpty)
      pdfEmptyNotice('No sales or return activity in this date range.')
    else
      pw.Table(
        border: pw.TableBorder.all(color: OwnerPdfColors.border, width: 0.5),
        columnWidths: const {
          0: pw.FixedColumnWidth(28), // #
          1: pw.FlexColumnWidth(1.5), // Date
          2: pw.FlexColumnWidth(1.3), // Accessories
          3: pw.FlexColumnWidth(1.3), // Mobiles
          4: pw.FlexColumnWidth(1.3), // Total
        },
        children: [
          pw.TableRow(
            decoration: const pw.BoxDecoration(color: OwnerPdfColors.navy),
            repeat: true,
            children: [
              pdfHeaderCell('#', align: pw.TextAlign.center),
              pdfHeaderCell('Date'),
              pdfHeaderCell('Accessories (PKR)', align: pw.TextAlign.right),
              pdfHeaderCell('Mobiles (PKR)', align: pw.TextAlign.right),
              pdfHeaderCell('Total (PKR)', align: pw.TextAlign.right),
            ],
          ),
          for (var i = 0; i < data.days.length; i++)
            pw.TableRow(
              decoration: i.isOdd
                  ? const pw.BoxDecoration(color: OwnerPdfColors.band)
                  : null,
              children: [
                pdfBodyCell('${i + 1}', align: pw.TextAlign.center),
                pdfBodyCell(readableDate(data.days[i].localDay)),
                pdfBodyCell(
                  formatPdfAmount(
                    data.days[i].accessoriesProfitPaisa,
                    signed: true,
                  ),
                  align: pw.TextAlign.right,
                ),
                pdfBodyCell(
                  formatPdfAmount(
                    data.days[i].mobilesProfitPaisa,
                    signed: true,
                  ),
                  align: pw.TextAlign.right,
                ),
                pdfBodyCell(
                  formatPdfAmount(data.days[i].totalProfitPaisa, signed: true),
                  align: pw.TextAlign.right,
                  bold: true,
                  color: data.days[i].totalProfitPaisa < 0
                      ? OwnerPdfColors.negative
                      : OwnerPdfColors.ink,
                ),
              ],
            ),
          pw.TableRow(
            decoration: const pw.BoxDecoration(color: OwnerPdfColors.band),
            children: [
              pdfBodyCell('', align: pw.TextAlign.center),
              pdfBodyCell('Gross profit total (PKR)', bold: true),
              pdfBodyCell(
                formatPdfAmount(c.accessories.profitPaisa, signed: true),
                align: pw.TextAlign.right,
                bold: true,
              ),
              pdfBodyCell(
                formatPdfAmount(c.mobiles.profitPaisa, signed: true),
                align: pw.TextAlign.right,
                bold: true,
              ),
              pdfBodyCell(
                formatPdfAmount(c.totalSplitProfitPaisa, signed: true),
                align: pw.TextAlign.right,
                bold: true,
                color: c.totalSplitProfitPaisa < 0
                    ? OwnerPdfColors.negative
                    : OwnerPdfColors.ink,
              ),
            ],
          ),
        ],
      ),
    pw.SizedBox(height: 16),
    pw.Container(
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: OwnerPdfColors.border, width: 0.75),
        borderRadius: pw.BorderRadius.circular(4),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Container(
            color: OwnerPdfColors.band,
            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'Profit reconciliation',
                  style: pw.TextStyle(
                    fontSize: 9,
                    fontWeight: pw.FontWeight.bold,
                    color: OwnerPdfColors.ink,
                  ),
                ),
                pw.Text(
                  'PKR',
                  style: const pw.TextStyle(
                    fontSize: 8,
                    color: OwnerPdfColors.muted,
                  ),
                ),
              ],
            ),
          ),
          for (final row in summaryRows)
            pw.Container(
              decoration: row.bold
                  ? const pw.BoxDecoration(
                      color: OwnerPdfColors.band,
                      border: pw.Border(
                        top: pw.BorderSide(
                          color: OwnerPdfColors.border,
                          width: 0.75,
                        ),
                      ),
                    )
                  : null,
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 5,
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    row.label,
                    style: pw.TextStyle(
                      fontSize: row.bold ? 9.5 : 8.5,
                      fontWeight: row.bold
                          ? pw.FontWeight.bold
                          : pw.FontWeight.normal,
                      color: OwnerPdfColors.ink,
                    ),
                  ),
                  pw.Text(
                    formatPdfAmount(row.amount, signed: true),
                    style: pw.TextStyle(
                      fontSize: row.bold ? 9.5 : 8.5,
                      fontWeight: row.bold
                          ? pw.FontWeight.bold
                          : pw.FontWeight.normal,
                      color: row.amount < 0
                          ? OwnerPdfColors.negative
                          : OwnerPdfColors.ink,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  ];

  return buildOwnerPdfDocument(
    shopName: data.shopName,
    title: 'Day-wise Profit Report',
    dateRangeLabel: dateRangeLabel,
    kpis: kpis,
    content: content,
    generatedAtUtc: generatedAtUtc,
  );
}
