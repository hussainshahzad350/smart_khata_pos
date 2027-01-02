import 'dart:typed_data';

import 'package:drift/drift.dart' show Variable;
import 'package:pdf/widgets.dart' as pw;

import '../../../core/display_dates.dart';
import '../../../core/finance.dart';
import '../../../data/shop_database.dart';
import 'owner_pdf_shell.dart';

/// One ungrouped line item in the owner-only Sales report PDF.
class SalesReportLine {
  const SalesReportLine({
    required this.invoiceNumber,
    required this.localDay,
    required this.itemName,
    required this.imeis,
    required this.quantity,
    required this.costPaisa,
    required this.sellPaisa,
    required this.isReturn,
    required this.isReversal,
  });

  final String invoiceNumber;
  final String localDay;
  final String itemName;
  final List<String> imeis;
  final int quantity;
  final int costPaisa;
  final int sellPaisa;
  final bool isReturn;
  final bool isReversal;

  int get profitPaisa =>
      checkedSigned(BigInt.from(sellPaisa) - BigInt.from(costPaisa));

  String get displayItem {
    final suffix = isReversal
        ? ' (Rev)'
        : isReturn
        ? ' (Ret)'
        : '';
    if (imeis.isEmpty) return '$itemName$suffix';
    return '$itemName$suffix\n${imeis.join(', ')}';
  }
}

/// Complete data payload for the Sales report PDF.
class SalesReportData {
  const SalesReportData({
    required this.shopName,
    required this.fromIso,
    required this.toIso,
    required this.lines,
    required this.totalQty,
    required this.totalCostPaisa,
    required this.totalSellPaisa,
    required this.totalProfitPaisa,
  });

  final String shopName;
  final String fromIso;
  final String toIso;
  final List<SalesReportLine> lines;
  final int totalQty;
  final int totalCostPaisa;
  final int totalSellPaisa;
  final int totalProfitPaisa;
}

/// Queries ungrouped exact line items for `SALE`, `SALE_RETURN`, and their
/// `REVERSAL`s using `COALESCE(t.reverses_id, t.id)` (including archived items).
Future<SalesReportData> loadSalesReportData(
  ShopDatabase db, {
  required String fromIso,
  required String toIso,
}) async {
  final shopName = await loadPdfShopName(db);
  final rows = await db
      .customSelect(
        'SELECT '
        '  t.id AS tx_id, '
        '  t.sequence AS tx_sequence, '
        '  t.type AS tx_type, '
        '  t.local_day AS local_day, '
        '  COALESCE(orig.type, t.type) AS base_type, '
        '  COALESCE(orig.sequence, t.sequence) AS base_sequence, '
        '  COALESCE(orig.invoice_reference, t.invoice_reference) AS invoice_ref, '
        '  l.id AS line_id, '
        '  l.quantity AS line_qty, '
        '  l.cost_paisa AS line_cost, '
        '  l.revenue_paisa AS line_sell, '
        '  p.name AS product_name '
        'FROM transactions t '
        'LEFT JOIN transactions orig ON orig.id = t.reverses_id '
        'JOIN transaction_lines l ON l.transaction_id = COALESCE(t.reverses_id, t.id) '
        'JOIN products p ON p.id = l.product_id '
        "WHERE COALESCE(orig.type, t.type) IN ('SALE', 'SALE_RETURN') "
        '  AND t.local_day >= ? '
        '  AND t.local_day <= ? '
        'ORDER BY t.local_day ASC, t.sequence ASC, l.rowid ASC',
        variables: [Variable(fromIso), Variable(toIso)],
      )
      .get();

  // Load linked IMEI numbers keyed by source line ID (handles reversals cleanly).
  final lineIds = {for (final r in rows) r.read<String>('line_id')}.toList();
  final imeisByLine = <String, List<String>>{};
  const chunkSize = 400;
  for (var start = 0; start < lineIds.length; start += chunkSize) {
    final end = start + chunkSize > lineIds.length
        ? lineIds.length
        : start + chunkSize;
    final chunk = lineIds.sublist(start, end);
    final placeholders = List.filled(chunk.length, '?').join(',');
    final imeiRows = await db
        .customSelect(
          'SELECT l.line_id AS line_id, u.imei1 AS imei1 '
          'FROM transaction_imei_links l '
          'JOIN imei_units u ON u.id = l.imei_unit_id '
          "WHERE l.event IN ('OUT', 'RETURN_RESTOCK', 'RETURN_DAMAGED') "
          '  AND l.line_id IN ($placeholders) '
          'ORDER BY l.rowid ASC',
          variables: chunk.map(Variable.new).toList(),
        )
        .get();
    for (final r in imeiRows) {
      imeisByLine
          .putIfAbsent(r.read<String>('line_id'), () => [])
          .add(r.read<String>('imei1'));
    }
  }

  final lines = <SalesReportLine>[];
  var totalQty = 0;
  var totalCost = BigInt.zero;
  var totalSell = BigInt.zero;

  for (final r in rows) {
    final txType = r.read<String>('tx_type');
    final baseType = r.read<String>('base_type');
    final isReversal = txType == 'REVERSAL';
    final isReturn = baseType == 'SALE_RETURN';
    final sign = (isReturn ? -1 : 1) * (isReversal ? -1 : 1);

    final qty = sign * r.read<int>('line_qty');
    final cost = sign * r.read<int>('line_cost');
    final sell = sign * r.read<int>('line_sell');
    final rawRef = r.readNullable<String>('invoice_ref')?.trim();
    final inv = (rawRef != null && rawRef.isNotEmpty)
        ? rawRef
        : '#${r.read<int>('base_sequence')}';

    totalQty += qty;
    totalCost += BigInt.from(cost);
    totalSell += BigInt.from(sell);

    lines.add(
      SalesReportLine(
        invoiceNumber: inv,
        localDay: r.read<String>('local_day'),
        itemName: r.read<String>('product_name'),
        imeis: imeisByLine[r.read<String>('line_id')] ?? const [],
        quantity: qty,
        costPaisa: cost,
        sellPaisa: sell,
        isReturn: isReturn,
        isReversal: isReversal,
      ),
    );
  }

  final costInt = checkedSigned(totalCost);
  final sellInt = checkedSigned(totalSell);
  final profitInt = checkedSigned(totalSell - totalCost);

  return SalesReportData(
    shopName: shopName,
    fromIso: fromIso,
    toIso: toIso,
    lines: lines,
    totalQty: totalQty,
    totalCostPaisa: costInt,
    totalSellPaisa: sellInt,
    totalProfitPaisa: profitInt,
  );
}

/// Renders the owner-only A4 Sales report PDF bytes.
Future<Uint8List> buildSalesReportPdf(
  SalesReportData data, {
  DateTime? generatedAtUtc,
}) {
  final dateRangeLabel = data.fromIso == data.toIso
      ? readableDate(data.fromIso)
      : '${readableDate(data.fromIso)} - ${readableDate(data.toIso)}';

  final kpis = [
    PdfKpiItem(label: 'NET QTY', value: '${data.totalQty}'),
    PdfKpiItem(label: 'TOTAL COST', value: formatPdfPkr(data.totalCostPaisa)),
    PdfKpiItem(label: 'NET SALES', value: formatPdfPkr(data.totalSellPaisa)),
    PdfKpiItem(
      label: 'GROSS PROFIT',
      value: formatPdfPkr(data.totalProfitPaisa, signed: true),
      isNegative: data.totalProfitPaisa < 0,
    ),
  ];

  final content = <pw.Widget>[
    if (data.lines.isEmpty)
      pdfEmptyNotice('No sales or return lines in this date range.')
    else
      pw.Table(
        border: pw.TableBorder.all(color: OwnerPdfColors.border, width: 0.5),
        columnWidths: const {
          0: pw.FixedColumnWidth(22), // #
          1: pw.FixedColumnWidth(46), // Inv #
          2: pw.FixedColumnWidth(58), // Date
          3: pw.FlexColumnWidth(3.2), // Item / IMEI
          4: pw.FixedColumnWidth(30), // Qty
          5: pw.FixedColumnWidth(58), // Cost
          6: pw.FixedColumnWidth(58), // Sell
          7: pw.FixedColumnWidth(58), // Profit
        },
        children: [
          pw.TableRow(
            decoration: const pw.BoxDecoration(color: OwnerPdfColors.navy),
            repeat: true,
            children: [
              pdfHeaderCell('#', align: pw.TextAlign.center),
              pdfHeaderCell('Inv #'),
              pdfHeaderCell('Date'),
              pdfHeaderCell('Item / IMEI'),
              pdfHeaderCell('Qty', align: pw.TextAlign.right),
              pdfHeaderCell('Cost', align: pw.TextAlign.right),
              pdfHeaderCell('Sell', align: pw.TextAlign.right),
              pdfHeaderCell('Profit', align: pw.TextAlign.right),
            ],
          ),
          for (var i = 0; i < data.lines.length; i++)
            pw.TableRow(
              decoration: i.isOdd
                  ? const pw.BoxDecoration(color: OwnerPdfColors.band)
                  : null,
              children: [
                pdfBodyCell('${i + 1}', align: pw.TextAlign.center),
                pdfBodyCell(data.lines[i].invoiceNumber),
                pdfBodyCell(readableDate(data.lines[i].localDay), fontSize: 7),
                pdfBodyCell(data.lines[i].displayItem),
                pdfBodyCell(
                  '${data.lines[i].quantity}',
                  align: pw.TextAlign.right,
                ),
                pdfBodyCell(
                  formatPdfAmount(data.lines[i].costPaisa),
                  align: pw.TextAlign.right,
                ),
                pdfBodyCell(
                  formatPdfAmount(data.lines[i].sellPaisa),
                  align: pw.TextAlign.right,
                ),
                pdfBodyCell(
                  formatPdfAmount(data.lines[i].profitPaisa, signed: true),
                  align: pw.TextAlign.right,
                  color: data.lines[i].profitPaisa < 0
                      ? OwnerPdfColors.negative
                      : OwnerPdfColors.ink,
                ),
              ],
            ),
          pw.TableRow(
            decoration: const pw.BoxDecoration(color: OwnerPdfColors.band),
            children: [
              pdfBodyCell('', align: pw.TextAlign.center),
              pdfBodyCell(''),
              pdfBodyCell(''),
              pdfBodyCell('Total (PKR)', bold: true),
              pdfBodyCell(
                '${data.totalQty}',
                align: pw.TextAlign.right,
                bold: true,
              ),
              pdfBodyCell(
                formatPdfAmount(data.totalCostPaisa),
                align: pw.TextAlign.right,
                bold: true,
              ),
              pdfBodyCell(
                formatPdfAmount(data.totalSellPaisa),
                align: pw.TextAlign.right,
                bold: true,
              ),
              pdfBodyCell(
                formatPdfAmount(data.totalProfitPaisa, signed: true),
                align: pw.TextAlign.right,
                bold: true,
                color: data.totalProfitPaisa < 0
                    ? OwnerPdfColors.negative
                    : OwnerPdfColors.ink,
              ),
            ],
          ),
        ],
      ),
  ];

  return buildOwnerPdfDocument(
    shopName: data.shopName,
    title: 'Sales Report',
    dateRangeLabel: dateRangeLabel,
    kpis: kpis,
    content: content,
    generatedAtUtc: generatedAtUtc,
  );
}
