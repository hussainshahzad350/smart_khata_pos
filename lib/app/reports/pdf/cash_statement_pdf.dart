import 'dart:typed_data';

import 'package:drift/drift.dart' show Variable;
import 'package:pdf/widgets.dart' as pw;

import '../../../core/display_dates.dart';
import '../../../core/finance.dart';
import '../../../data/shop_database.dart';
import 'owner_pdf_shell.dart';

/// One chronological cash movement line in the Cash statement PDF.
class CashStatementRow {
  const CashStatementRow({
    required this.localDay,
    required this.details,
    required this.cashInPaisa,
    required this.cashOutPaisa,
    required this.balancePaisa,
  });

  final String localDay;
  final String details;
  final int cashInPaisa;
  final int cashOutPaisa;
  final int balancePaisa;
}

/// Complete statement payload reconciling `Opening + Cash In - Cash Out == Closing`.
class CashStatementData {
  const CashStatementData({
    required this.shopName,
    required this.fromIso,
    required this.toIso,
    required this.openingPaisa,
    required this.totalCashInPaisa,
    required this.totalCashOutPaisa,
    required this.closingPaisa,
    required this.rows,
  });

  final String shopName;
  final String fromIso;
  final String toIso;
  final int openingPaisa;
  final int totalCashInPaisa;
  final int totalCashOutPaisa;
  final int closingPaisa;
  final List<CashStatementRow> rows;
}

String _formatTypeLabel(String type) => switch (type) {
  'OPENING' => 'Opening cash',
  'SALE' => 'Sale',
  'PURCHASE' => 'Purchase',
  'SALE_RETURN' => 'Sale return',
  'PURCHASE_RETURN' => 'Purchase return',
  'EXPENSE' => 'Expense',
  'INCOME' => 'Other income',
  'INVESTMENT' => 'Investment',
  'WITHDRAWAL' => 'Owner withdrawal',
  'CASH_ADJUSTMENT' => 'Cash count adjustment',
  'RECEIVE' => 'Received',
  'PAY' => 'Paid',
  'REVERSAL' => 'Reversal',
  _ => type,
};

String _cleanAscii(String text) => text
    .replaceAll('\u00b7', '-')
    .replaceAll('\u2013', '-')
    .replaceAll('\u2014', '-')
    .replaceAll('\u2212', '-')
    .trim();

/// Loads the cash statement ledger for `[fromIso, toIso]` (inclusive Asia/Karachi
/// days) with exact opening balance and running balance.
Future<CashStatementData> loadCashStatementData(
  ShopDatabase db, {
  required String fromIso,
  required String toIso,
}) async {
  final shopName = await loadPdfShopName(db);
  final openingRow = await db
      .customSelect(
        'SELECT COALESCE(SUM(m.signed_amount_paisa), 0) AS total '
        'FROM cash_movements m '
        'JOIN transactions t ON t.id = m.transaction_id '
        'WHERE t.local_day < ?',
        variables: [Variable(fromIso)],
      )
      .getSingle();
  final openingPaisa = openingRow.read<int>('total');

  final movementRows = await db
      .customSelect(
        'SELECT m.signed_amount_paisa, m.category, m.reason, '
        '  t.type, t.local_day, t.sequence, t.invoice_reference, t.note, '
        '  a.name AS account_name '
        'FROM cash_movements m '
        'JOIN transactions t ON t.id = m.transaction_id '
        'LEFT JOIN accounts a ON a.id = t.account_id '
        'WHERE t.local_day >= ? AND t.local_day <= ? '
        'ORDER BY t.local_day ASC, t.sequence ASC, m.rowid ASC',
        variables: [Variable(fromIso), Variable(toIso)],
      )
      .get();

  var running = BigInt.from(openingPaisa);
  var totalIn = BigInt.zero;
  var totalOut = BigInt.zero;
  final rows = <CashStatementRow>[];

  for (final r in movementRows) {
    final signed = r.read<int>('signed_amount_paisa');
    final cashIn = signed > 0 ? signed : 0;
    final cashOut = signed < 0 ? -signed : 0;
    totalIn += BigInt.from(cashIn);
    totalOut += BigInt.from(cashOut);
    running += BigInt.from(signed);

    final type = r.read<String>('type');
    final label = _formatTypeLabel(type);
    final category = _cleanAscii(r.read<String>('category'));
    final reason = _cleanAscii(r.readNullable<String>('reason') ?? '');
    final note = _cleanAscii(r.readNullable<String>('note') ?? '');
    final ref = _cleanAscii(r.readNullable<String>('invoice_reference') ?? '');
    final accountName = _cleanAscii(
      r.readNullable<String>('account_name') ?? '',
    );

    final detailParts = <String>[label];
    if (ref.isNotEmpty) {
      detailParts.add('($ref)');
    }
    if (type == 'EXPENSE' && category.isNotEmpty) {
      detailParts.add('- $category');
    } else if (accountName.isNotEmpty) {
      detailParts.add('- $accountName');
    }
    final extra = reason.isNotEmpty ? reason : note;
    if (extra.isNotEmpty && extra.toLowerCase() != category.toLowerCase()) {
      detailParts.add(': $extra');
    }

    rows.add(
      CashStatementRow(
        localDay: r.read<String>('local_day'),
        details: detailParts.join(' '),
        cashInPaisa: cashIn,
        cashOutPaisa: cashOut,
        balancePaisa: checkedSigned(running),
      ),
    );
  }

  return CashStatementData(
    shopName: shopName,
    fromIso: fromIso,
    toIso: toIso,
    openingPaisa: openingPaisa,
    totalCashInPaisa: checkedSigned(totalIn),
    totalCashOutPaisa: checkedSigned(totalOut),
    closingPaisa: checkedSigned(running),
    rows: rows,
  );
}

/// Renders the A4 portrait Cash Statement PDF bytes.
Future<Uint8List> buildCashStatementPdf(
  CashStatementData data, {
  DateTime? generatedAtUtc,
}) {
  final dateRangeLabel = data.fromIso == data.toIso
      ? readableDate(data.fromIso)
      : '${readableDate(data.fromIso)} - ${readableDate(data.toIso)}';

  final kpis = [
    PdfKpiItem(label: 'OPENING', value: formatPdfPkr(data.openingPaisa)),
    PdfKpiItem(
      label: 'CASH IN (+)',
      value: formatPdfPkr(data.totalCashInPaisa),
    ),
    PdfKpiItem(
      label: 'CASH OUT (-)',
      value: formatPdfPkr(data.totalCashOutPaisa),
    ),
    PdfKpiItem(
      label: 'CLOSING',
      value: formatPdfPkr(data.closingPaisa),
      isNegative: data.closingPaisa < 0,
    ),
  ];

  final content = <pw.Widget>[
    pw.Table(
      border: pw.TableBorder.all(color: OwnerPdfColors.border, width: 0.5),
      columnWidths: const {
        0: pw.FixedColumnWidth(22), // #
        1: pw.FixedColumnWidth(58), // Date
        2: pw.FlexColumnWidth(2.8), // Details
        3: pw.FixedColumnWidth(62), // Cash In (+)
        4: pw.FixedColumnWidth(62), // Cash Out (-)
        5: pw.FixedColumnWidth(66), // Balance
      },
      children: [
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: OwnerPdfColors.navy),
          repeat: true,
          children: [
            pdfHeaderCell('#', align: pw.TextAlign.center),
            pdfHeaderCell('Date'),
            pdfHeaderCell('Details'),
            pdfHeaderCell('Cash In (+)', align: pw.TextAlign.right),
            pdfHeaderCell('Cash Out (-)', align: pw.TextAlign.right),
            pdfHeaderCell('Balance', align: pw.TextAlign.right),
          ],
        ),
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: OwnerPdfColors.band),
          children: [
            pdfBodyCell('', align: pw.TextAlign.center),
            pdfBodyCell(readableDate(data.fromIso), fontSize: 7),
            pdfBodyCell('Opening balance', bold: true),
            pdfBodyCell('', align: pw.TextAlign.right),
            pdfBodyCell('', align: pw.TextAlign.right),
            pdfBodyCell(
              formatPdfAmount(data.openingPaisa),
              align: pw.TextAlign.right,
              bold: true,
            ),
          ],
        ),
        for (var i = 0; i < data.rows.length; i++)
          pw.TableRow(
            decoration: i.isOdd
                ? const pw.BoxDecoration(color: OwnerPdfColors.band)
                : null,
            children: [
              pdfBodyCell('${i + 1}', align: pw.TextAlign.center),
              pdfBodyCell(readableDate(data.rows[i].localDay), fontSize: 7),
              pdfBodyCell(data.rows[i].details),
              pdfBodyCell(
                data.rows[i].cashInPaisa > 0
                    ? formatPdfAmount(data.rows[i].cashInPaisa)
                    : '',
                align: pw.TextAlign.right,
              ),
              pdfBodyCell(
                data.rows[i].cashOutPaisa > 0
                    ? formatPdfAmount(data.rows[i].cashOutPaisa)
                    : '',
                align: pw.TextAlign.right,
              ),
              pdfBodyCell(
                formatPdfAmount(data.rows[i].balancePaisa),
                align: pw.TextAlign.right,
                color: data.rows[i].balancePaisa < 0
                    ? OwnerPdfColors.negative
                    : OwnerPdfColors.ink,
              ),
            ],
          ),
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: OwnerPdfColors.band),
          children: [
            pdfBodyCell('', align: pw.TextAlign.center),
            pdfBodyCell(readableDate(data.toIso), fontSize: 7),
            pdfBodyCell('Closing balance (PKR)', bold: true),
            pdfBodyCell(
              formatPdfAmount(data.totalCashInPaisa),
              align: pw.TextAlign.right,
              bold: true,
            ),
            pdfBodyCell(
              formatPdfAmount(data.totalCashOutPaisa),
              align: pw.TextAlign.right,
              bold: true,
            ),
            pdfBodyCell(
              formatPdfAmount(data.closingPaisa),
              align: pw.TextAlign.right,
              bold: true,
              color: data.closingPaisa < 0
                  ? OwnerPdfColors.negative
                  : OwnerPdfColors.ink,
            ),
          ],
        ),
      ],
    ),
    if (data.rows.isEmpty) ...[
      pw.SizedBox(height: 10),
      pdfEmptyNotice('No cash movements in this date range.'),
    ],
  ];

  return buildOwnerPdfDocument(
    shopName: data.shopName,
    title: 'Cash Statement',
    dateRangeLabel: dateRangeLabel,
    kpis: kpis,
    content: content,
    generatedAtUtc: generatedAtUtc,
  );
}
