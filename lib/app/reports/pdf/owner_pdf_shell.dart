import 'dart:typed_data';

import 'package:flutter/material.dart' show DateTimeRange;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/display_dates.dart';
import '../../../core/finance.dart';
import '../../../data/shop_database.dart';
import '../../design.dart' show roundedRupees;

/// Maximum inclusive date window permitted for owner A4 PDF exports.
const int maxPdfRangeDays = 31;

/// Palette constants matching Smart Khata Deep Navy brand tokens (ASCII-safe).
abstract final class OwnerPdfColors {
  static const navy = PdfColor.fromInt(0xFF1B365D);
  static const navyMuted = PdfColor.fromInt(0xFFD5DFEC);
  static const ink = PdfColor.fromInt(0xFF121A28);
  static const muted = PdfColor.fromInt(0xFF5B657A);
  static const border = PdfColor.fromInt(0xFFE1E6EF);
  static const band = PdfColor.fromInt(0xFFF4F6FA);
  static const negative = PdfColor.fromInt(0xFFBB263D);
}

/// Validates that [range] is at most [maxPdfRangeDays] inclusive calendar days.
String? validatePdfRange(DateTimeRange range) {
  final start = DateTime(range.start.year, range.start.month, range.start.day);
  final end = DateTime(range.end.year, range.end.month, range.end.day);
  if (end.isBefore(start)) {
    return 'End date must be on or after start date.';
  }
  final days = end.difference(start).inDays + 1;
  if (days > maxPdfRangeDays) {
    return 'PDF reports support up to $maxPdfRangeDays days. Pick a single month or shorter range.';
  }
  return null;
}

/// Formats integer paisa as whole rupees without a `PKR` prefix (ASCII `-`
/// so the built-in Helvetica PDF font renders cleanly without missing glyphs).
String formatPdfAmount(int paisa, {bool signed = false}) {
  final value = roundedRupees(paisa);
  final sign = value < 0
      ? '-'
      : signed && value > 0
      ? '+'
      : '';
  final raw = money(value).replaceFirst('PKR ', '').replaceFirst('-', '');
  return '$sign$raw';
}

/// Formats integer paisa with `PKR` prefix for KPI cards and headers only.
String formatPdfPkr(int paisa, {bool signed = false}) {
  final value = roundedRupees(paisa);
  final sign = value < 0
      ? '-'
      : signed && value > 0
      ? '+'
      : '';
  final raw = money(value).replaceFirst('PKR ', '').replaceFirst('-', '');
  return 'PKR $sign$raw';
}

/// Reads the owner's business name from `settings`.
Future<String> loadPdfShopName(ShopDatabase db) async {
  final row = await db
      .customSelect('SELECT business_name FROM settings WHERE id=1')
      .getSingleOrNull();
  final name = row?.readNullable<String>('business_name')?.trim();
  return (name == null || name.isEmpty) ? 'Smart Khata' : name;
}

/// Single KPI tile shown in the compact strip below the Deep Navy header.
class PdfKpiItem {
  const PdfKpiItem({
    required this.label,
    required this.value,
    this.isNegative = false,
  });

  final String label;
  final String value;
  final bool isNegative;
}

/// Shared A4 portrait shell for strictly owner-only Smart Khata PDF reports.
///
/// Features an edge-to-edge full-width Deep Navy header banner, compact KPI
/// strip, clean tabular content area, and minimal `Page X of Y` footer.
Future<Uint8List> buildOwnerPdfDocument({
  required String shopName,
  required String title,
  required String dateRangeLabel,
  required List<PdfKpiItem> kpis,
  required List<pw.Widget> content,
  DateTime? generatedAtUtc,
}) async {
  final generated = readableTimestamp(
    generatedAtUtc ?? DateTime.now().toUtc(),
  ).replaceAll('\u00b7', '-');
  final doc = pw.Document(
    title: title,
    author: shopName,
    creator: 'Smart Khata',
  );

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: pw.EdgeInsets.zero,
      header: (context) => _buildHeader(
        shopName: shopName,
        title: title,
        dateRangeLabel: dateRangeLabel,
        generated: generated,
        compact: context.pageNumber > 1,
      ),
      footer: (context) => _buildFooter(context),
      build: (context) => [
        pw.Padding(
          padding: const pw.EdgeInsets.fromLTRB(24, 16, 24, 16),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              if (kpis.isNotEmpty) ...[
                _buildKpiStrip(kpis),
                pw.SizedBox(height: 14),
              ],
              ...content,
            ],
          ),
        ),
      ],
    ),
  );

  return doc.save();
}

pw.Widget _buildHeader({
  required String shopName,
  required String title,
  required String dateRangeLabel,
  required String generated,
  required bool compact,
}) => pw.Container(
  width: double.infinity,
  color: OwnerPdfColors.navy,
  padding: pw.EdgeInsets.fromLTRB(24, compact ? 12 : 20, 24, compact ? 12 : 18),
  child: pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.end,
    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
    children: [
      pw.Expanded(
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            if (!compact) ...[
              pw.Text(
                shopName.toUpperCase(),
                style: pw.TextStyle(
                  color: OwnerPdfColors.navyMuted,
                  fontSize: 9,
                  fontWeight: pw.FontWeight.bold,
                  letterSpacing: 1.0,
                ),
              ),
              pw.SizedBox(height: 3),
            ],
            pw.Text(
              title,
              style: pw.TextStyle(
                color: PdfColors.white,
                fontSize: compact ? 13 : 19,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.end,
        children: [
          pw.Text(
            dateRangeLabel,
            style: pw.TextStyle(
              color: PdfColors.white,
              fontSize: 10,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          if (!compact) ...[
            pw.SizedBox(height: 2),
            pw.Text(
              'Generated $generated',
              style: const pw.TextStyle(
                color: OwnerPdfColors.navyMuted,
                fontSize: 8,
              ),
            ),
          ],
        ],
      ),
    ],
  ),
);

pw.Widget _buildKpiStrip(List<PdfKpiItem> kpis) => pw.Container(
  decoration: pw.BoxDecoration(
    color: OwnerPdfColors.band,
    border: pw.Border.all(color: OwnerPdfColors.border, width: 0.75),
    borderRadius: pw.BorderRadius.circular(4),
  ),
  padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
  child: pw.Row(
    children: [
      for (var i = 0; i < kpis.length; i++) ...[
        if (i > 0)
          pw.Container(
            width: 0.75,
            height: 24,
            color: OwnerPdfColors.border,
            margin: const pw.EdgeInsets.symmetric(horizontal: 10),
          ),
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                kpis[i].label,
                style: const pw.TextStyle(
                  fontSize: 7.5,
                  color: OwnerPdfColors.muted,
                ),
              ),
              pw.SizedBox(height: 2),
              pw.Text(
                kpis[i].value,
                style: pw.TextStyle(
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold,
                  color: kpis[i].isNegative
                      ? OwnerPdfColors.negative
                      : OwnerPdfColors.ink,
                ),
              ),
            ],
          ),
        ),
      ],
    ],
  ),
);

pw.Widget _buildFooterLogoLockup() => pw.Row(
  mainAxisSize: pw.MainAxisSize.min,
  crossAxisAlignment: pw.CrossAxisAlignment.center,
  children: [
    pw.Container(
      width: 13,
      height: 13,
      decoration: pw.BoxDecoration(
        color: OwnerPdfColors.navy,
        borderRadius: pw.BorderRadius.circular(3),
      ),
      child: pw.CustomPaint(
        size: const PdfPoint(13, 13),
        painter: (PdfGraphics canvas, PdfPoint size) {
          canvas
            ..setStrokeColor(PdfColors.white)
            ..setLineWidth(1.5)
            ..setLineCap(PdfLineCap.round)
            ..setLineJoin(PdfLineJoin.round)
            // Vertical stem of K (PDF coordinates: y=0 is bottom).
            ..moveTo(4.0, 3.2)
            ..lineTo(4.0, 9.8)
            // Upper arm.
            ..moveTo(4.4, 6.4)
            ..lineTo(9.0, 9.8)
            // Lower leg.
            ..moveTo(4.4, 6.4)
            ..lineTo(9.1, 3.0)
            ..strokePath();
        },
      ),
    ),
    pw.SizedBox(width: 5),
    pw.Text(
      'Smart Khata',
      style: pw.TextStyle(
        fontSize: 8,
        fontWeight: pw.FontWeight.bold,
        color: OwnerPdfColors.ink,
      ),
    ),
    pw.Text(
      ' - Owner Report',
      style: const pw.TextStyle(fontSize: 8, color: OwnerPdfColors.muted),
    ),
  ],
);

pw.Widget _buildFooter(pw.Context context) => pw.Container(
  decoration: const pw.BoxDecoration(
    border: pw.Border(
      top: pw.BorderSide(color: OwnerPdfColors.border, width: 0.5),
    ),
  ),
  padding: const pw.EdgeInsets.fromLTRB(24, 8, 24, 12),
  child: pw.Row(
    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
    crossAxisAlignment: pw.CrossAxisAlignment.center,
    children: [
      _buildFooterLogoLockup(),
      pw.Text(
        'Page ${context.pageNumber} of ${context.pagesCount}',
        style: const pw.TextStyle(fontSize: 8, color: OwnerPdfColors.muted),
      ),
    ],
  ),
);

/// Standard header cell for dense owner PDF tables.
pw.Widget pdfHeaderCell(
  String text, {
  pw.TextAlign align = pw.TextAlign.left,
}) => pw.Padding(
  padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 6),
  child: pw.Text(
    text,
    textAlign: align,
    style: pw.TextStyle(
      fontSize: 7.5,
      fontWeight: pw.FontWeight.bold,
      color: PdfColors.white,
    ),
  ),
);

/// Standard body cell for dense owner PDF tables.
pw.Widget pdfBodyCell(
  String text, {
  pw.TextAlign align = pw.TextAlign.left,
  bool bold = false,
  PdfColor color = OwnerPdfColors.ink,
  double fontSize = 7.5,
}) => pw.Padding(
  padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4.5),
  child: pw.Text(
    text,
    textAlign: align,
    style: pw.TextStyle(
      fontSize: fontSize,
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
      color: color,
    ),
  ),
);

/// Empty state message inside PDF body when a period has zero rows.
pw.Widget pdfEmptyNotice(String message) => pw.Container(
  padding: const pw.EdgeInsets.all(16),
  decoration: pw.BoxDecoration(
    color: OwnerPdfColors.band,
    border: pw.Border.all(color: OwnerPdfColors.border, width: 0.75),
    borderRadius: pw.BorderRadius.circular(4),
  ),
  child: pw.Text(
    message,
    style: const pw.TextStyle(fontSize: 9, color: OwnerPdfColors.muted),
  ),
);
