import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/display_dates.dart';
import '../../../data/shop_database.dart';
import '../../design.dart';
import '../../redesign_widgets.dart' show LoadingSkeleton;
import '../closing_report_models.dart';
import 'daywise_profit_pdf.dart';
import 'owner_pdf_shell.dart';
import 'sales_report_pdf.dart';

/// Supported owner-only A4 PDF reports (Batch 1).
enum PdfReportKind {
  sales('Sales report', 'sales-report'),
  dayWiseProfit('Day-wise profit', 'daywise-profit');

  const PdfReportKind(this.title, this.filePrefix);

  final String title;
  final String filePrefix;
}

/// Lightweight owner-only screen to pick a period (<= 31 days), preview key
/// totals, and share or save the generated A4 PDF report.
class PdfReportPage extends StatefulWidget {
  const PdfReportPage({super.key, required this.db, required this.kind});

  final ShopDatabase db;
  final PdfReportKind kind;

  @override
  State<PdfReportPage> createState() => _PdfReportPageState();
}

class _PdfPreviewPayload {
  const _PdfPreviewPayload({this.sales, this.dayWise});

  final SalesReportData? sales;
  final DayWiseProfitData? dayWise;
}

class _PdfReportPageState extends State<PdfReportPage> {
  static const _channel = MethodChannel('smart_khata/report_pdf');

  late ClosingPeriod _month;
  late DateTimeRange _range;
  bool _customMode = false;
  bool _busy = false;
  String? _rangeError;
  String? _actionError;
  late Future<_PdfPreviewPayload> _future;

  @override
  void initState() {
    super.initState();
    _month = ClosingPeriod.currentMonth();
    _range = _month.toRange();
    _future = _load();
  }

  String _iso(DateTime d) => d.toIso8601String().substring(0, 10);

  Future<_PdfPreviewPayload> _load() async {
    final fromIso = _iso(_range.start);
    final toIso = _iso(_range.end);
    if (widget.kind == PdfReportKind.sales) {
      final data = await loadSalesReportData(
        widget.db,
        fromIso: fromIso,
        toIso: toIso,
      );
      return _PdfPreviewPayload(sales: data);
    }
    final data = await loadDayWiseProfitData(
      widget.db,
      fromIso: fromIso,
      toIso: toIso,
    );
    return _PdfPreviewPayload(dayWise: data);
  }

  void _reload() => setState(() {
    _actionError = null;
    _future = _load();
  });

  void _stepMonth(int delta) {
    final next = delta < 0
        ? _month.previous()
        : (_month.canGoNext() ? _month.next() : _month);
    if (next == _month && _customMode == false) return;
    _month = next;
    _range = _month.toRange();
    _customMode = false;
    _rangeError = null;
    _reload();
  }

  Future<void> _pickCustomRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      initialDateRange: _range,
    );
    if (picked == null || !mounted) return;
    final validation = validatePdfRange(picked);
    if (validation != null) {
      setState(() => _rangeError = validation);
      return;
    }
    _range = picked;
    _customMode = true;
    _rangeError = null;
    _reload();
  }

  Future<void> _exportPdf({required bool save}) async {
    final validation = validatePdfRange(_range);
    if (validation != null) {
      setState(() => _rangeError = validation);
      return;
    }
    setState(() {
      _busy = true;
      _actionError = null;
    });
    try {
      final payload = await _future;
      final Uint8List bytes = widget.kind == PdfReportKind.sales
          ? await buildSalesReportPdf(payload.sales!)
          : await buildDayWiseProfitPdf(payload.dayWise!);
      final cacheRoot = await getTemporaryDirectory();
      final dir = Directory('${cacheRoot.path}/report-pdf');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final fileName =
          '${widget.kind.filePrefix}_${_iso(_range.start)}_${_iso(_range.end)}.pdf';
      final file = File('${dir.path}/$fileName');
      await file.writeAsBytes(bytes, flush: true);

      await _channel.invokeMethod<bool>(save ? 'save' : 'share', {
        'path': file.path,
        'fileName': fileName,
      });
    } on PlatformException catch (e) {
      if (mounted) {
        setState(
          () => _actionError = e.message ?? 'Could not export PDF report.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _actionError = 'Could not generate PDF report.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _buildPeriodControls(BuildContext context) {
    final palette = context.khata;
    final canGoNext = _month.canGoNext();
    final rangeLabel = _customMode
        ? '${readableDate(_iso(_range.start))} \u2013 ${readableDate(_iso(_range.end))}'
        : _month.fullLabel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: palette.border),
          ),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Previous month',
                constraints: const BoxConstraints(
                  minWidth: AppTokens.touch,
                  minHeight: AppTokens.touch,
                ),
                icon: const Icon(Icons.navigate_before),
                onPressed: _busy ? null : () => _stepMonth(-1),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsetsDirectional.symmetric(horizontal: 6),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      rangeLabel,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      softWrap: false,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: AppTokens.weightMedium,
                      ),
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Next month',
                constraints: const BoxConstraints(
                  minWidth: AppTokens.touch,
                  minHeight: AppTokens.touch,
                ),
                icon: const Icon(Icons.navigate_next),
                onPressed: !_busy && canGoNext ? () => _stepMonth(1) : null,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppTokens.innerGap),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: ActionChip(
            avatar: const Icon(Icons.calendar_today_outlined, size: 16),
            label: Text(_customMode ? 'Change custom range' : 'Custom range'),
            onPressed: _busy ? null : _pickCustomRange,
          ),
        ),
        if (_rangeError != null) ...[
          const SizedBox(height: AppTokens.innerGap),
          InfoBanner(_rangeError!, error: true),
        ],
      ],
    );
  }

  Widget _buildPreviewCard(BuildContext context, _PdfPreviewPayload payload) {
    final palette = context.khata;
    if (widget.kind == PdfReportKind.sales) {
      final data = payload.sales!;
      return SectionCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Summary', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: AppTokens.innerGap),
            MoneyRow(
              label: 'Net sales',
              amount: data.totalSellPaisa,
              wholeRupees: true,
            ),
            MoneyRow(
              label: 'Total cost',
              amount: -data.totalCostPaisa,
              signed: true,
              wholeRupees: true,
            ),
            const Divider(height: AppTokens.gap),
            MoneyRow(
              label: 'Gross profit',
              amount: data.totalProfitPaisa,
              signed: true,
              wholeRupees: true,
              color: data.totalProfitPaisa < 0 ? palette.error : palette.ink,
              numberStyle: const TextStyle(
                fontSize: AppTokens.listAmount,
                fontWeight: AppTokens.weightBold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${data.lines.length} line item${data.lines.length == 1 ? '' : 's'} \u00b7 Net qty ${data.totalQty}',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: palette.grey),
            ),
          ],
        ),
      );
    }

    final data = payload.dayWise!;
    final c = data.closing;
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Summary', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: AppTokens.innerGap),
          MoneyRow(
            label: 'Gross profit',
            amount: c.totalSplitProfitPaisa,
            signed: true,
            wholeRupees: true,
          ),
          if (c.otherIncomePaisa != 0)
            MoneyRow(
              label: 'Add: Other income',
              amount: c.otherIncomePaisa,
              signed: true,
              wholeRupees: true,
            ),
          MoneyRow(
            label: 'Less: Expenses',
            amount: -c.expensePaisa,
            signed: true,
            wholeRupees: true,
          ),
          if (c.stockLossPaisa != 0)
            MoneyRow(
              label: 'Less: Stock loss',
              amount: -c.stockLossPaisa,
              signed: true,
              wholeRupees: true,
            ),
          if (c.costVariancePaisa != 0)
            MoneyRow(
              label: 'Cost adjustments',
              amount: -c.costVariancePaisa,
              signed: true,
              wholeRupees: true,
            ),
          if (c.cashAdjustmentPaisa != 0)
            MoneyRow(
              label: 'Cash difference',
              amount: c.cashAdjustmentPaisa,
              signed: true,
              wholeRupees: true,
            ),
          const Divider(height: AppTokens.gap),
          MoneyRow(
            label: 'Net profit',
            amount: c.netProfitPaisa,
            signed: true,
            wholeRupees: true,
            color: c.netProfitPaisa < 0 ? palette.error : palette.ink,
            numberStyle: const TextStyle(
              fontSize: AppTokens.listAmount,
              fontWeight: AppTokens.weightBold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${data.days.length} active day${data.days.length == 1 ? '' : 's'} \u00b7 A4 portrait PDF',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: palette.grey),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => KhataScaffold(
    title: widget.kind.title,
    body: FutureBuilder<_PdfPreviewPayload>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return EmptyMessage(
            title: 'Could not load report',
            message: 'Your records are unchanged.',
            action: TextButton(onPressed: _reload, child: const Text('Retry')),
          );
        }
        if (!snapshot.hasData) {
          return const LoadingSkeleton();
        }
        return ListView(
          padding: const EdgeInsetsDirectional.all(AppTokens.gap),
          children: [
            _buildPeriodControls(context),
            const SizedBox(height: AppTokens.gap),
            _buildPreviewCard(context, snapshot.data!),
            if (_actionError != null) ...[
              const SizedBox(height: AppTokens.innerGap),
              InfoBanner(_actionError!, error: true),
            ],
            const SizedBox(height: AppTokens.sectionGap),
            PrimaryButton(
              onPressed: _busy ? null : () => _exportPdf(save: false),
              child: Text(_busy ? 'Generating PDF\u2026' : 'Share PDF'),
            ),
            const SizedBox(height: AppTokens.innerGap),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _exportPdf(save: true),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(AppTokens.touch),
              ),
              icon: const Icon(Icons.save_alt_outlined),
              label: const Text('Save PDF'),
            ),
          ],
        );
      },
    ),
  );
}
