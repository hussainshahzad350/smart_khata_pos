import 'dart:typed_data';

import 'package:pdf/widgets.dart' as pw;

import '../../../core/display_dates.dart';
import '../../../core/finance.dart';
import '../../../data/shop_database.dart';
import 'owner_pdf_shell.dart';

/// One product row in the Stock Count Sheet PDF (snapshot as of today).
class StockCountRow {
  const StockCountRow({
    required this.name,
    required this.code,
    required this.trackingMode,
    required this.quantity,
    required this.valuePaisa,
    required this.active,
  });

  final String name;
  final String? code;
  final String trackingMode;
  final int quantity;
  final int valuePaisa;
  final bool active;

  int get unitCostPaisa =>
      quantity > 0 ? stockCost(valuePaisa, quantity, 1) : 0;

  String get displayName {
    final parts = <String>[name];
    if (code != null && code!.trim().isNotEmpty) {
      parts.add('(${code!.trim()})');
    }
    if (!active) {
      parts.add('[Archived]');
    }
    return parts.join(' ');
  }
}

/// Complete snapshot payload for the Stock Count Sheet PDF.
class StockCountData {
  const StockCountData({
    required this.shopName,
    required this.asOfDay,
    required this.rows,
    required this.totalQty,
    required this.totalValuePaisa,
  });

  final String shopName;
  final String asOfDay;
  final List<StockCountRow> rows;
  final int totalQty;
  final int totalValuePaisa;
}

/// Loads the live stock snapshot across active products and any archived
/// product that still holds positive stock so totals reconcile with `db.stock()`.
Future<StockCountData> loadStockCountData(ShopDatabase db) async {
  final shopName = await loadPdfShopName(db);
  final asOfDay = karachiDay(DateTime.now().toUtc());
  final rows = await db
      .customSelect(
        'SELECT p.name, p.code, p.tracking_mode, p.active, '
        '  COALESCE(b.quantity, 0) AS quantity, '
        '  COALESCE(b.value_paisa, 0) AS value_paisa '
        'FROM products p '
        'LEFT JOIN product_balances b ON b.product_id = p.id '
        'WHERE p.active = 1 OR COALESCE(b.quantity, 0) > 0 '
        'ORDER BY p.normalized_name ASC',
      )
      .get();

  final items = <StockCountRow>[];
  var totalQty = 0;
  var totalValue = BigInt.zero;

  for (final r in rows) {
    final qty = r.read<int>('quantity');
    final value = r.read<int>('value_paisa');
    totalQty += qty;
    totalValue += BigInt.from(value);
    items.add(
      StockCountRow(
        name: r.read<String>('name'),
        code: r.readNullable<String>('code'),
        trackingMode: r.read<String>('tracking_mode'),
        quantity: qty,
        valuePaisa: value,
        active: r.read<int>('active') == 1,
      ),
    );
  }

  return StockCountData(
    shopName: shopName,
    asOfDay: asOfDay,
    rows: items,
    totalQty: totalQty,
    totalValuePaisa: checkedSigned(totalValue),
  );
}

/// Renders the A4 portrait Stock Count Sheet PDF bytes.
///
/// When [hideCost] is true (staff-safe mode), `Cost`, `Value`, and total stock
/// value are strictly omitted from both the KPI strip and the table.
Future<Uint8List> buildStockCountPdf(
  StockCountData data, {
  bool hideCost = false,
  DateTime? generatedAtUtc,
}) {
  final dateLabel = 'As of ${readableDate(data.asOfDay)}';

  final kpis = <PdfKpiItem>[
    PdfKpiItem(label: 'ITEMS', value: '${data.rows.length}'),
    PdfKpiItem(label: 'TOTAL QTY', value: '${data.totalQty}'),
    if (!hideCost)
      PdfKpiItem(
        label: 'STOCK VALUE',
        value: formatPdfPkr(data.totalValuePaisa),
      ),
  ];

  final content = <pw.Widget>[
    if (data.rows.isEmpty)
      pdfEmptyNotice('No products in stock.')
    else if (hideCost)
      _buildStaffTable(data)
    else
      _buildOwnerTable(data),
  ];

  return buildOwnerPdfDocument(
    shopName: data.shopName,
    title: hideCost ? 'Stock Count Sheet (Staff)' : 'Stock Count Sheet',
    dateRangeLabel: dateLabel,
    kpis: kpis,
    content: content,
    generatedAtUtc: generatedAtUtc,
  );
}

pw.Widget _buildOwnerTable(StockCountData data) => pw.Table(
  border: pw.TableBorder.all(color: OwnerPdfColors.border, width: 0.5),
  columnWidths: const {
    0: pw.FixedColumnWidth(24), // #
    1: pw.FlexColumnWidth(3.2), // Item
    2: pw.FixedColumnWidth(36), // Qty
    3: pw.FixedColumnWidth(62), // Cost
    4: pw.FixedColumnWidth(68), // Value
    5: pw.FixedColumnWidth(52), // Counted
    6: pw.FixedColumnWidth(44), // Diff
  },
  children: [
    pw.TableRow(
      decoration: const pw.BoxDecoration(color: OwnerPdfColors.navy),
      repeat: true,
      children: [
        pdfHeaderCell('#', align: pw.TextAlign.center),
        pdfHeaderCell('Item'),
        pdfHeaderCell('Qty', align: pw.TextAlign.right),
        pdfHeaderCell('Cost', align: pw.TextAlign.right),
        pdfHeaderCell('Value', align: pw.TextAlign.right),
        pdfHeaderCell('Counted', align: pw.TextAlign.center),
        pdfHeaderCell('Diff', align: pw.TextAlign.center),
      ],
    ),
    for (var i = 0; i < data.rows.length; i++)
      pw.TableRow(
        decoration: i.isOdd
            ? const pw.BoxDecoration(color: OwnerPdfColors.band)
            : null,
        children: [
          pdfBodyCell('${i + 1}', align: pw.TextAlign.center),
          pdfBodyCell(data.rows[i].displayName),
          pdfBodyCell('${data.rows[i].quantity}', align: pw.TextAlign.right),
          pdfBodyCell(
            data.rows[i].quantity > 0
                ? formatPdfAmount(data.rows[i].unitCostPaisa)
                : '-',
            align: pw.TextAlign.right,
          ),
          pdfBodyCell(
            formatPdfAmount(data.rows[i].valuePaisa),
            align: pw.TextAlign.right,
          ),
          pdfBodyCell('', align: pw.TextAlign.center),
          pdfBodyCell('', align: pw.TextAlign.center),
        ],
      ),
    pw.TableRow(
      decoration: const pw.BoxDecoration(color: OwnerPdfColors.band),
      children: [
        pdfBodyCell('', align: pw.TextAlign.center),
        pdfBodyCell('Total (PKR)', bold: true),
        pdfBodyCell('${data.totalQty}', align: pw.TextAlign.right, bold: true),
        pdfBodyCell(''),
        pdfBodyCell(
          formatPdfAmount(data.totalValuePaisa),
          align: pw.TextAlign.right,
          bold: true,
        ),
        pdfBodyCell(''),
        pdfBodyCell(''),
      ],
    ),
  ],
);

pw.Widget _buildStaffTable(StockCountData data) => pw.Table(
  border: pw.TableBorder.all(color: OwnerPdfColors.border, width: 0.5),
  columnWidths: const {
    0: pw.FixedColumnWidth(26), // #
    1: pw.FlexColumnWidth(4.0), // Item
    2: pw.FixedColumnWidth(50), // Qty
    3: pw.FixedColumnWidth(72), // Counted
    4: pw.FixedColumnWidth(64), // Diff
  },
  children: [
    pw.TableRow(
      decoration: const pw.BoxDecoration(color: OwnerPdfColors.navy),
      repeat: true,
      children: [
        pdfHeaderCell('#', align: pw.TextAlign.center),
        pdfHeaderCell('Item'),
        pdfHeaderCell('Qty', align: pw.TextAlign.right),
        pdfHeaderCell('Counted', align: pw.TextAlign.center),
        pdfHeaderCell('Diff', align: pw.TextAlign.center),
      ],
    ),
    for (var i = 0; i < data.rows.length; i++)
      pw.TableRow(
        decoration: i.isOdd
            ? const pw.BoxDecoration(color: OwnerPdfColors.band)
            : null,
        children: [
          pdfBodyCell('${i + 1}', align: pw.TextAlign.center),
          pdfBodyCell(data.rows[i].displayName),
          pdfBodyCell('${data.rows[i].quantity}', align: pw.TextAlign.right),
          pdfBodyCell('', align: pw.TextAlign.center),
          pdfBodyCell('', align: pw.TextAlign.center),
        ],
      ),
    pw.TableRow(
      decoration: const pw.BoxDecoration(color: OwnerPdfColors.band),
      children: [
        pdfBodyCell('', align: pw.TextAlign.center),
        pdfBodyCell('Total', bold: true),
        pdfBodyCell('${data.totalQty}', align: pw.TextAlign.right, bold: true),
        pdfBodyCell(''),
        pdfBodyCell(''),
      ],
    ),
  ],
);
