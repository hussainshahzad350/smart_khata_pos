import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/display_dates.dart';
import '../core/finance.dart' show money;
import '../data/shop_database.dart';
import 'customer_receipt.dart' show ReceiptShare, receiptShareProvider;
import 'design.dart';

/// Customer-safe statement line item. Never carries cost, profit, freight,
/// stock count, cash drawer balance, private notes, or internal UUIDs.
class StatementEntry {
  const StatementEntry({
    required this.date,
    required this.label,
    required this.amountPaisa,
    this.summary,
    this.cancelled = false,
  });

  final String date;
  final String label;
  final int amountPaisa;
  final String? summary;
  final bool cancelled;
}

/// Customer-safe account statement data rendered to PNG via [StatementCard].
class StatementData {
  const StatementData({
    required this.shopName,
    required this.generatedDate,
    required this.accountName,
    required this.balancePaisa,
    required this.entries,
    this.phone,
  });

  static const int maxEntries = 15;

  final String shopName;
  final String generatedDate;
  final String accountName;
  final String? phone;

  /// Positive = customer owes shop ("Balance due"); negative = "Advance credit".
  final int balancePaisa;
  final List<StatementEntry> entries;

  /// Maps an account + recent history to customer-safe [StatementData].
  ///
  /// Intentionally strips all owner-only fields: cost, profit, freight, stock
  /// count, cash drawer balance, private `note`s, and internal database UUIDs.
  factory StatementData.fromAccount({
    required String shopName,
    required AccountSummary account,
    required List<AccountHistoryEntry> history,
    DateTime? generatedAt,
  }) {
    final now = (generatedAt ?? DateTime.now()).toUtc().add(
      const Duration(hours: 5),
    );
    final generatedDay = now.toIso8601String().substring(0, 10);
    final visible = history.take(maxEntries).toList();
    return StatementData(
      shopName: shopName,
      generatedDate: generatedDay,
      accountName: account.name,
      phone: account.phone,
      balancePaisa: account.balancePaisa,
      entries: [
        for (final entry in visible)
          StatementEntry(
            date: entry.localDay,
            label: _publicLabel(entry),
            amountPaisa: entry.accountDeltaPaisa != 0
                ? entry.accountDeltaPaisa
                : entry.totalPaisa,
            summary: _publicSummary(entry),
            cancelled: entry.cancelled,
          ),
      ],
    );
  }

  static String _publicLabel(AccountHistoryEntry entry) {
    final prefix = switch (entry.type) {
      'SALE' => 'S',
      'PURCHASE' => 'P',
      'SALE_RETURN' => 'SR',
      'PURCHASE_RETURN' => 'PR',
      'ACCOUNT_OPENING' => 'AO',
      'RECEIVE' => 'RC',
      'PAY' => 'PY',
      'REVERSAL' => 'R',
      _ => 'T',
    };
    final ref = '$prefix${entry.sequence.toString().padLeft(3, '0')}';
    final kind = switch (entry.type) {
      'SALE' => 'Sale',
      'PURCHASE' => 'Purchase',
      'SALE_RETURN' => 'Return',
      'PURCHASE_RETURN' => 'Return',
      'ACCOUNT_OPENING' => 'Opening balance',
      'RECEIVE' => 'Payment received',
      'PAY' => 'Payment',
      'REVERSAL' => 'Cancelled',
      _ => 'Entry',
    };
    return '$kind $ref';
  }

  static String? _publicSummary(AccountHistoryEntry entry) {
    final parts = <String>[];
    if (entry.lines.isNotEmpty) {
      final items = entry.lines
          .take(2)
          .map((l) => '${l.read<int>('quantity')}× ${l.read<String>('name')}')
          .join(', ');
      parts.add(
        entry.lines.length > 2 ? '$items +${entry.lines.length - 2}' : items,
      );
    }
    if (entry.imeiUnits.isNotEmpty) {
      final first = entry.imeiUnits.first.read<String>('imei1');
      final extra = entry.imeiUnits.length > 1
          ? ' +${entry.imeiUnits.length - 1}'
          : '';
      parts.add('IMEI $first$extra');
    }
    return parts.isEmpty ? null : parts.join(' · ');
  }
}

/// Customer-only statement rendering. Uses a fixed light theme and receipt width
/// so PNG exports match [ReceiptCard] quality in both light and dark modes.
class StatementCard extends StatelessWidget {
  const StatementCard({super.key, required this.data});
  final StatementData data;

  @override
  Widget build(BuildContext context) => Theme(
    data: khataLightTheme(),
    child: Builder(
      builder: (context) {
        final p = context.khata;
        final bal = data.balancePaisa;
        final statusLabel = bal > 0
            ? 'Balance due'
            : bal < 0
            ? 'Advance credit'
            : 'Settled';
        final statusBg = bal > 0
            ? p.amberTint
            : bal < 0
            ? p.greenTint
            : p.info;
        final statusFg = bal > 0
            ? p.amber
            : bal < 0
            ? p.green
            : p.ink;
        final shownEntries = data.entries
            .take(StatementData.maxEntries)
            .toList();

        return SizedBox(
          width: AppTokens.receiptWidth,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              color: p.surface,
              boxShadow: [
                BoxShadow(
                  color: p.ink.withValues(alpha: VisualTokens.receiptShadow),
                  offset: const Offset(0, 2),
                  blurRadius: 12,
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                VisualTokens.receiptBandInset,
                24,
                VisualTokens.receiptBandInset,
                16,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    data.shopName,
                    textAlign: TextAlign.center,
                    style: VisualTokens.receiptBusiness.copyWith(color: p.ink),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Account statement · ${readableDate(data.generatedDate)}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: AppTokens.caption,
                      color: p.grey,
                      fontWeight: AppTokens.weightRegular,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    data.accountName,
                    textAlign: TextAlign.center,
                    style: VisualTokens.title15.copyWith(color: p.ink),
                  ),
                  if (data.phone != null && data.phone!.trim().isNotEmpty)
                    Text(
                      data.phone!.trim(),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: AppTokens.caption,
                        color: p.grey,
                        fontWeight: AppTokens.weightRegular,
                      ),
                    ),
                  const Padding(
                    padding: EdgeInsetsDirectional.symmetric(vertical: 14),
                    child: Padding(
                      padding: EdgeInsetsDirectional.symmetric(horizontal: 14),
                      child: ReceiptRule(),
                    ),
                  ),
                  if (shownEntries.isEmpty)
                    Padding(
                      padding: const EdgeInsetsDirectional.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      child: Text(
                        'No recent entries',
                        style: TextStyle(
                          fontSize: AppTokens.caption,
                          color: p.grey,
                        ),
                      ),
                    )
                  else
                    for (var i = 0; i < shownEntries.length; i++) ...[
                      if (i > 0) const SizedBox(height: 10),
                      Padding(
                        padding: const EdgeInsetsDirectional.symmetric(
                          horizontal: 14,
                        ),
                        child: _StatementRow(entry: shownEntries[i]),
                      ),
                    ],
                  const SizedBox(height: 16),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: p.info,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Padding(
                      padding: const EdgeInsetsDirectional.symmetric(
                        vertical: 12,
                        horizontal: 14,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              statusLabel.toUpperCase(),
                              style: VisualTokens.micro.copyWith(color: p.grey),
                            ),
                          ),
                          Expanded(
                            child: AmountText(
                              bal.abs(),
                              numberStyle: VisualTokens.receiptTotal,
                              color: p.ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  DecoratedBox(
                    decoration: ShapeDecoration(
                      color: statusBg,
                      shape: const StadiumBorder(),
                    ),
                    child: Padding(
                      padding: const EdgeInsetsDirectional.symmetric(
                        vertical: 5,
                        horizontal: 12,
                      ),
                      child: Text(
                        bal == 0
                            ? 'Settled'
                            : '$statusLabel: ${money(bal.abs())}',
                        style: TextStyle(
                          fontSize: AppTokens.caption,
                          fontWeight: AppTokens.weightMedium,
                          color: statusFg,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const BrandMark(size: 14),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'Statement by Smart Khata',
                          style: TextStyle(
                            fontSize: VisualTokens.micro.fontSize,
                            color: p.grey,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

class _StatementRow extends StatelessWidget {
  const _StatementRow({required this.entry});
  final StatementEntry entry;

  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    final sub = [
      readableDate(entry.date),
      if (entry.summary != null) entry.summary!,
    ].join(' · ');
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: VisualTokens.receiptNameFlex,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                entry.label,
                style: VisualTokens.title15.copyWith(
                  color: entry.cancelled ? p.grey : p.ink,
                  decoration: entry.cancelled
                      ? TextDecoration.lineThrough
                      : null,
                ),
              ),
              Text(
                sub,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppTokens.caption,
                  color: p.grey,
                  fontWeight: AppTokens.weightRegular,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: AmountText(
            entry.amountPaisa,
            signed: entry.amountPaisa != 0,
            numberStyle: VisualTokens.numRow,
            rowCurrency: true,
            color: entry.cancelled ? p.grey : p.ink,
            decoration: entry.cancelled ? TextDecoration.lineThrough : null,
          ),
        ),
      ],
    );
  }
}

/// Preview and PNG share screen reusing [ReceiptShare] and Android FileProvider.
class StatementPreviewScreen extends ConsumerStatefulWidget {
  const StatementPreviewScreen({super.key, required this.data});
  final StatementData data;

  @override
  ConsumerState<StatementPreviewScreen> createState() =>
      _StatementPreviewScreenState();
}

class _StatementPreviewScreenState
    extends ConsumerState<StatementPreviewScreen> {
  final _boundaryKey = GlobalKey();
  bool _sharing = false;
  String? _error;

  Future<void> _sharePng() async {
    if (_sharing) return;
    setState(() {
      _sharing = true;
      _error = null;
    });
    File? file;
    ui.Image? captured;
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final renderObject = _boundaryKey.currentContext?.findRenderObject();
      if (renderObject is! RenderRepaintBoundary) {
        setState(() => _error = 'Could not capture statement image.');
        return;
      }
      captured = await renderObject.toImage(pixelRatio: AppTokens.receiptRatio);
      final bytes = await captured.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) {
        if (mounted) {
          setState(() => _error = 'Could not capture statement image.');
        }
        return;
      }
      final ReceiptShare service = ref.read(receiptShareProvider);
      file = await service.temporaryPng(bytes.buffer.asUint8List());
      if (!mounted) return;
      await service.image(file);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not share statement. Try again.');
      }
    } finally {
      captured?.dispose();
      if (file != null && await file.exists()) await file.delete();
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_sharing,
    child: KhataScaffold(
      title: 'Statement',
      compactBack: true,
      titleWidget: const Text('Statement', style: VisualTokens.tradeTitle),
      footerPadding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 24),
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null) InfoBanner(_error!, error: true),
          SizedBox(
            height: AppTokens.touch,
            child: FilledButton.icon(
              onPressed: _sharing ? null : _sharePng,
              style: FilledButton.styleFrom(textStyle: VisualTokens.actionText),
              icon: const Icon(Icons.share_outlined, size: 18),
              label: const Text('Share statement'),
            ),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, bounds) => Stack(
          clipBehavior: Clip.none,
          children: [
            if (_sharing)
              PositionedDirectional(
                top: 0,
                start: 0,
                width: AppTokens.receiptWidth + 48,
                child: ExcludeSemantics(
                  child: RepaintBoundary(
                    key: _boundaryKey,
                    child: ColoredBox(
                      color: VisualTokens.receiptExportBackground,
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: StatementCard(data: widget.data),
                      ),
                    ),
                  ),
                ),
              ),
            Positioned.fill(
              child: ColoredBox(
                color: context.khata.canvas,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.topCenter,
                      child: StatementCard(data: widget.data),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(width: bounds.maxWidth, height: bounds.maxHeight),
          ],
        ),
      ),
    ),
  );
}
