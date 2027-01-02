import 'transaction_detail.dart';

import 'package:drift/drift.dart' show QueryRow;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/display_dates.dart';
import '../core/finance.dart';
import '../data/shop_database.dart';
import '../l10n/redesign_strings.dart';
import 'design.dart';
import 'entry_card.dart';
import 'history_redesign.dart';
import 'ledger_view.dart';
import 'redesign_widgets.dart';
import 'reports/closing_report_models.dart';
import 'reports/closing_report_page.dart';
import 'reports/closing_report_queries.dart';
import 'reports/pdf/pdf_report_page.dart';

/// Compatibility entry point: all transaction routes use the redesigned detail.
class TransactionPage extends TransactionDetailScreen {
  const TransactionPage({super.key, required super.db, required super.id});
}

class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key, required this.db, this.history = false});
  final ShopDatabase db;
  final bool history;
  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportData {
  const _ReportData(
    this.report,
    this.rows,
    this.products,
    this.cash,
    this.productTransactions,
    this.entryItems, {
    this.closing,
  });
  final LedgerReport report;
  final List<QueryRow> rows, products;
  final Map<String, int> cash;
  final Set<String>? productTransactions;
  final Map<String, String> entryItems;
  final ClosingReportData? closing;
}

class _ReportHubItem {
  const _ReportHubItem({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
}

class _ReportsPageState extends State<ReportsPage> {
  DateTimeRange? range;
  String? type, product;
  int period = 5, limit = 50;
  late ClosingPeriod currentMonth;
  late Future<_ReportData> future;
  static const periods = [
    'Today',
    'Yesterday',
    '7 days',
    '30 days',
    'Custom',
    'All dates',
  ];

  @override
  void initState() {
    super.initState();
    currentMonth = ClosingPeriod.currentMonth();
    if (!widget.history) {
      range = currentMonth.toRange();
    }
    future = load();
  }

  String day(DateTime d) => d.toIso8601String().substring(0, 10);

  void setRange(int p) {
    final now = DateTime.now().toUtc().add(const Duration(hours: 5));
    final end = DateTime(now.year, now.month, now.day);
    range = switch (p) {
      0 => DateTimeRange(start: end, end: end),
      1 => DateTimeRange(
        start: end.subtract(const Duration(days: 1)),
        end: end.subtract(const Duration(days: 1)),
      ),
      2 => DateTimeRange(
        start: end.subtract(const Duration(days: 6)),
        end: end,
      ),
      3 => DateTimeRange(
        start: end.subtract(const Duration(days: 29)),
        end: end,
      ),
      _ => null,
    };
  }

  Future<void> selectPeriod(int p) async {
    if (p == 4) {
      final picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2000),
        lastDate: DateTime(2100),
        initialDateRange: range,
      );
      if (picked == null || !mounted) return;
      range = picked;
    } else {
      setRange(p);
    }
    period = p;
    refresh();
  }

  void refresh() => setState(() {
    limit = 50;
    future = load();
  });

  void _openHistory([DateTimeRange? initialRange]) {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            _ReportHistoryPage(db: widget.db, initialRange: initialRange),
      ),
    );
  }

  void _openClosingReport() {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            ClosingReportPage(db: widget.db, onOpenHistory: _openHistory),
      ),
    );
  }

  void _openPdfReport(PdfReportKind kind) {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => PdfReportPage(db: widget.db, kind: kind),
      ),
    );
  }

  Future<_ReportData> load() async {
    final from = range == null ? null : day(range!.start);
    final to = range == null ? null : day(range!.end);
    final movements = await widget.db
        .customSelect(
          'SELECT transaction_id,SUM(signed_amount_paisa) n FROM cash_movements GROUP BY transaction_id',
        )
        .get();
    final products = await widget.db.products();
    Set<String>? matched;
    if (product != null) {
      final rows = await widget.db.filteredHistory(product: product);
      matched = {
        for (final r in rows)
          r.readNullable<String>('reverses_id') ?? r.read<String>('id'),
      };
    }
    final closing = widget.history
        ? null
        : await ClosingReportQueries(widget.db).load(from: from, to: to);
    return _ReportData(
      closing?.report ?? await widget.db.report(from: from, to: to),
      widget.history ? await widget.db.history() : [],
      products,
      {
        for (final m in movements)
          m.read<String>('transaction_id'): m.read<int>('n'),
      },
      matched,
      widget.history ? await entryItemSummaries(widget.db) : {},
      closing: closing,
    );
  }

  Widget _buildHubSummaryCard(BuildContext context, ClosingReportData closing) {
    final palette = context.khata;
    final margin = closing.marginLabel;
    final salesShort = money(
      roundedRupees(closing.netSalesPaisa),
    ).replaceFirst('PKR ', '');
    final shopShort = money(
      roundedRupees(closing.shopValuePaisa),
    ).replaceFirst('PKR ', '');

    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(AppTokens.radius),
      child: InkWell(
        onTap: _openClosingReport,
        borderRadius: BorderRadius.circular(AppTokens.radius),
        child: Ink(
          padding: const EdgeInsetsDirectional.all(AppTokens.gap),
          decoration: BoxDecoration(
            gradient: palette.heroGradient,
            borderRadius: BorderRadius.circular(AppTokens.radius),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppTokens.innerGap,
                runSpacing: 4,
                children: [
                  Text(
                    '${currentMonth.fullLabel} \u00b7 Net profit',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Colors.white.withValues(alpha: 0.85),
                    ),
                  ),
                  if (margin != null)
                    Container(
                      padding: const EdgeInsetsDirectional.symmetric(
                        horizontal: 10,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '$margin margin',
                        softWrap: false,
                        style: const TextStyle(
                          fontSize: AppTokens.caption,
                          fontWeight: AppTokens.weightMedium,
                          color: Colors.white,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: AppTokens.innerGap),
              AmountText(
                closing.netProfitPaisa,
                size: AppTokens.heroAmount,
                textAlign: TextAlign.start,
                wholeRupees: true,
                color: Colors.white,
                numberStyle: const TextStyle(
                  fontSize: AppTokens.heroAmount,
                  fontWeight: AppTokens.weightBold,
                ),
              ),
              const SizedBox(height: AppTokens.compactGap),
              Divider(height: 1, color: Colors.white.withValues(alpha: 0.2)),
              const SizedBox(height: AppTokens.innerGap),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: AppTokens.gap,
                runSpacing: 4,
                children: [
                  Text(
                    'Sales $salesShort',
                    softWrap: false,
                    style: TextStyle(
                      fontSize: AppTokens.caption,
                      color: Colors.white.withValues(alpha: 0.9),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    'Shop value $shopShort',
                    softWrap: false,
                    style: TextStyle(
                      fontSize: AppTokens.caption,
                      color: Colors.white.withValues(alpha: 0.9),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHubRow(BuildContext context, _ReportHubItem item) {
    final palette = context.khata;
    return InkWell(
      onTap: item.onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppTokens.touch + 16),
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(
            horizontal: AppTokens.gap,
            vertical: AppTokens.compactGap,
          ),
          child: Row(
            children: [
              Container(
                width: AppTokens.iconCircle,
                height: AppTokens.iconCircle,
                decoration: BoxDecoration(
                  color: palette.info,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(item.icon, size: 20, color: palette.violet),
              ),
              const SizedBox(width: AppTokens.compactGap),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        fontWeight: AppTokens.weightMedium,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.subtitle,
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(color: palette.grey),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppTokens.innerGap),
              Icon(Icons.navigate_next, size: 20, color: palette.grey),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => KhataScaffold(
    title: widget.history ? 'History' : 'Reports',
    body: FutureBuilder<_ReportData>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return EmptyMessage(
            title: 'Could not load records',
            message: 'Your records are unchanged.',
            action: TextButton(onPressed: refresh, child: const Text('Retry')),
          );
        }
        if (!snapshot.hasData) {
          return const LoadingSkeleton();
        }
        final d = snapshot.data!;
        if (!widget.history) {
          final closing = d.closing!;
          // Data-driven list of live business reports (future PDF reports drop in here).
          final businessReports = <_ReportHubItem>[
            _ReportHubItem(
              icon: Icons.assessment_outlined,
              title: 'Closing report',
              subtitle: 'Profit, mobiles vs accessories',
              onTap: _openClosingReport,
            ),
            _ReportHubItem(
              icon: Icons.receipt_long_outlined,
              title: 'Sales report',
              subtitle: 'Item-by-item cost, sell & profit PDF',
              onTap: () => _openPdfReport(PdfReportKind.sales),
            ),
            _ReportHubItem(
              icon: Icons.calendar_view_day_outlined,
              title: 'Day-wise profit',
              subtitle: 'Daily split & reconciliation PDF',
              onTap: () => _openPdfReport(PdfReportKind.dayWiseProfit),
            ),
            _ReportHubItem(
              icon: Icons.inventory_2_outlined,
              title: 'Stock count sheet',
              subtitle: 'Printable count sheet (staff-safe)',
              onTap: () => _openPdfReport(PdfReportKind.stockCount),
            ),
            _ReportHubItem(
              icon: Icons.account_balance_wallet_outlined,
              title: 'Cash statement',
              subtitle: 'Opening, cash in/out & closing PDF',
              onTap: () => _openPdfReport(PdfReportKind.cashStatement),
            ),
          ];
          return ListView(
            padding: const EdgeInsetsDirectional.all(AppTokens.gap),
            children: [
              _buildHubSummaryCard(context, closing),
              const SizedBox(height: AppTokens.sectionGap),
              Text(
                'Business reports',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: context.khata.grey,
                  fontWeight: AppTokens.weightMedium,
                  letterSpacing: 0.2,
                ),
              ),
              const SizedBox(height: AppTokens.innerGap),
              SectionCard(
                padding: EdgeInsetsDirectional.zero,
                child: Column(
                  children: [
                    for (var i = 0; i < businessReports.length; i++) ...[
                      if (i > 0) const Divider(height: 1),
                      _buildHubRow(context, businessReports[i]),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: AppTokens.sectionGap),
              SectionCard(
                padding: EdgeInsetsDirectional.zero,
                child: _buildHubRow(
                  context,
                  _ReportHubItem(
                    icon: Icons.history,
                    title: 'View transactions',
                    subtitle: 'Browse all activity in History',
                    onTap: () => _openHistory(),
                  ),
                ),
              ),
            ],
          );
        }

        final events = ledgerEvents(
          d.rows,
          d.cash,
          from: range == null ? null : day(range!.start),
          to: range == null ? null : day(range!.end),
          filter: type,
          productTransactions: d.productTransactions,
        );
        final customLabel = period == 4 && range != null
            ? day(range!.start) == day(range!.end)
                  ? readableDate(day(range!.start))
                  : '${readableDate(day(range!.start))} \u2013 ${readableDate(day(range!.end))}'
            : periods[4];
        final children = <Widget>[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: PopupMenuButton<int>(
              tooltip: R.dateRange,
              onSelected: selectPeriod,
              itemBuilder: (_) => [
                for (var i = 0; i < periods.length; i++)
                  PopupMenuItem(value: i, child: Text(periods[i])),
              ],
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: AppTokens.touch),
                child: Chip(
                  avatar: const Icon(Icons.calendar_today_outlined),
                  label: Text(period == 4 ? customLabel : periods[period]),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppTokens.gap),
          Wrap(
            spacing: AppTokens.innerGap,
            runSpacing: AppTokens.innerGap,
            children: [
              for (final f in <String?, String>{
                null: 'All',
                'SALE': 'Sales',
                'PURCHASE': 'Purchases',
                'CASH': 'Cash',
                'EXPENSE': 'Expenses',
              }.entries)
                ChoiceChip(
                  label: Text(f.value),
                  selected: type == f.key,
                  onSelected: (_) {
                    type = f.key;
                    refresh();
                  },
                ),
            ],
          ),
          ExpansionTile(
            title: const Text('More filters'),
            children: [
              DropdownButtonFormField<String>(
                initialValue: product,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Product'),
                items: [
                  const DropdownMenuItem<String>(
                    value: null,
                    child: Text('All products'),
                  ),
                  for (final p in d.products)
                    DropdownMenuItem(
                      value: p.read<String>('id'),
                      child: Text(p.read<String>('name')),
                    ),
                ],
                onChanged: (v) {
                  product = v;
                  refresh();
                },
              ),
            ],
          ),
          const SizedBox(height: AppTokens.gap),
          HistoryCashSummary(
            range: range,
            amount: checkedSigned(
              events.fold(
                BigInt.zero,
                (sum, e) => sum + BigInt.from(e.cashEffect),
              ),
            ),
          ),
          const SizedBox(height: AppTokens.gap),
        ];
        String? lastDay;
        for (final event in events.take(limit)) {
          if (lastDay != event.day) {
            children.add(
              Padding(
                padding: const EdgeInsetsDirectional.symmetric(
                  vertical: AppTokens.innerGap,
                ),
                child: Text(
                  postingDayLabel(event.day),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            );
            lastDay = event.day;
          }
          children.add(
            EntryCard(
              row: event.original,
              cash: event.displayCash,
              cancelled: event.cancelled,
              subtitleOverride: cancellationDescription(event),
              itemsSummary: d.entryItems[event.original.read<String>('id')],
              onTap: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => TransactionPage(
                    db: widget.db,
                    id: event.original.read<String>('id'),
                  ),
                ),
              ),
            ),
          );
          children.add(const SizedBox(height: AppTokens.innerGap));
        }
        if (events.isEmpty) {
          children.add(
            const Text('No matching entries. Try different filters.'),
          );
        }
        if (events.length > limit) {
          children.add(
            TextButton(
              onPressed: () => setState(() => limit += 50),
              child: const Text('Load more'),
            ),
          );
        }
        return ListView(
          padding: const EdgeInsetsDirectional.all(AppTokens.gap),
          children: children,
        );
      },
    ),
  );
}

class _ReportHistoryPage extends StatefulWidget {
  const _ReportHistoryPage({required this.db, this.initialRange});
  final ShopDatabase db;
  final DateTimeRange? initialRange;

  @override
  State<_ReportHistoryPage> createState() => _ReportHistoryPageState();
}

class _ReportHistoryPageState extends State<_ReportHistoryPage> {
  final _historyKey = GlobalKey<HistoryRedesignState>();

  @override
  Widget build(BuildContext context) => ProviderScope(
    child: KhataScaffold(
      title: R.history,
      actions: [
        IconButton(
          onPressed: () => _historyKey.currentState?.chooseDates(),
          icon: Icon(
            Icons.calendar_month_outlined,
            color: context.khata.violet,
          ),
          tooltip: R.dateRange,
        ),
      ],
      body: HistoryRedesign(
        key: _historyKey,
        db: widget.db,
        initialRange: widget.initialRange,
        onEntry: (id) => Navigator.push<void>(
          context,
          MaterialPageRoute(
            builder: (_) => TransactionPage(db: widget.db, id: id),
          ),
        ),
      ),
    ),
  );
}
