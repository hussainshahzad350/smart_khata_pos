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
import 'reports/closing_report_cards.dart';
import 'reports/closing_report_models.dart';
import 'reports/closing_report_queries.dart';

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

class _ReportsPageState extends State<ReportsPage> {
  DateTimeRange? range;
  String? type, product;
  int period = 0, limit = 50;
  ClosingPeriodMode closingMode = ClosingPeriodMode.month;
  late ClosingPeriod closingPeriod;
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
    closingPeriod = ClosingPeriod.currentMonth();
    if (widget.history) {
      period = 5;
      closingMode = ClosingPeriodMode.quick;
    } else {
      range = closingPeriod.toRange();
    }
    future = load();
  }

  String day(DateTime d) => d.toIso8601String().substring(0, 10);

  void _selectClosingMode(ClosingPeriodMode mode) {
    if (mode == closingMode) return;
    if (mode == ClosingPeriodMode.month) {
      closingMode = ClosingPeriodMode.month;
      final current = ClosingPeriod.currentMonth();
      closingPeriod = closingPeriod.year < current.year
          ? ClosingPeriod.month(closingPeriod.year, 12)
          : current;
      range = closingPeriod.toRange();
    } else if (mode == ClosingPeriodMode.year) {
      closingMode = ClosingPeriodMode.year;
      closingPeriod = ClosingPeriod.year(closingPeriod.year);
      range = closingPeriod.toRange();
    }
    refresh();
  }

  void _stepClosingPeriod(int delta) {
    if (delta < 0) {
      closingPeriod = closingPeriod.previous();
    } else if (closingPeriod.canGoNext()) {
      closingPeriod = closingPeriod.next();
    } else {
      return;
    }
    range = closingPeriod.toRange();
    refresh();
  }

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
    closingMode = ClosingPeriodMode.quick;
    refresh();
  }

  String _activePeriodLabel() {
    if (closingMode != ClosingPeriodMode.quick) {
      return closingPeriod.fullLabel;
    }
    if (period == 4 && range != null) {
      return day(range!.start) == day(range!.end)
          ? readableDate(day(range!.start))
          : '${readableDate(day(range!.start))} \u2013 ${readableDate(day(range!.end))}';
    }
    return periods[period];
  }

  bool _isPastActivePeriod() {
    if (closingMode != ClosingPeriodMode.quick) {
      return closingPeriod.isPastPeriod();
    }
    if (range == null) return false;
    return day(range!.end).compareTo(karachiDay(DateTime.now().toUtc())) < 0;
  }

  void refresh() => setState(() {
    limit = 50;
    future = load();
  });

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

  Widget _buildClosingControls(BuildContext context) {
    final palette = context.khata;
    final canGoNext = closingPeriod.canGoNext();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppTokens.innerGap,
          runSpacing: AppTokens.innerGap,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  label: const Text('Month'),
                  visualDensity: VisualDensity.compact,
                  selected: closingMode == ClosingPeriodMode.month,
                  onSelected: (_) =>
                      _selectClosingMode(ClosingPeriodMode.month),
                ),
                ChoiceChip(
                  label: const Text('Year'),
                  visualDensity: VisualDensity.compact,
                  selected: closingMode == ClosingPeriodMode.year,
                  onSelected: (_) => _selectClosingMode(ClosingPeriodMode.year),
                ),
              ],
            ),
            if (closingMode != ClosingPeriodMode.quick)
              Container(
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: palette.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Previous period',
                      constraints: const BoxConstraints(
                        minWidth: AppTokens.touch,
                        minHeight: AppTokens.touch,
                      ),
                      icon: const Icon(Icons.navigate_before),
                      onPressed: () => _stepClosingPeriod(-1),
                    ),
                    Flexible(
                      child: Padding(
                        padding: const EdgeInsetsDirectional.symmetric(
                          horizontal: 4,
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            closingPeriod.label,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            softWrap: false,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(fontWeight: AppTokens.weightMedium),
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Next period',
                      constraints: const BoxConstraints(
                        minWidth: AppTokens.touch,
                        minHeight: AppTokens.touch,
                      ),
                      icon: const Icon(Icons.navigate_next),
                      onPressed: canGoNext ? () => _stepClosingPeriod(1) : null,
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: AppTokens.innerGap),
      ],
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
          if (!widget.history) ...[
            _buildClosingControls(context),
            HorizontalEdgeFade(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsetsDirectional.only(end: 24),
                child: Row(
                  children: [
                    for (var i = 0; i < 5; i++)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 6),
                        child: Builder(
                          builder: (chipContext) => ChoiceChip(
                            avatar: i == 4
                                ? const Icon(
                                    Icons.calendar_today_outlined,
                                    size: 16,
                                  )
                                : null,
                            tooltip: i == 4 ? R.dateRange : null,
                            label: Text(i == 4 ? customLabel : periods[i]),
                            labelPadding: const EdgeInsetsDirectional.symmetric(
                              horizontal: 6,
                            ),
                            visualDensity: VisualDensity.compact,
                            selected:
                                closingMode == ClosingPeriodMode.quick &&
                                period == i,
                            onSelected: (_) {
                              selectPeriod(i);
                              Scrollable.ensureVisible(
                                chipContext,
                                alignment: 0.5,
                                duration: const Duration(milliseconds: 220),
                                curve: Curves.easeOut,
                              );
                            },
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ] else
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
        ];
        if (!widget.history) {
          final closing = d.closing!;
          final activeLabel = _activePeriodLabel();
          final isPast = _isPastActivePeriod();
          children.addAll([
            ClosingHeroCard(data: closing, periodLabel: activeLabel),
            const SizedBox(height: AppTokens.sectionGap),
            if (closing.hasNoActivity)
              const Padding(
                padding: EdgeInsetsDirectional.only(
                  bottom: AppTokens.sectionGap,
                ),
                child: Text('No activity in this date range.'),
              ),
            ClosingSalesSplitCard(data: closing),
            const SizedBox(height: AppTokens.sectionGap),
            ClosingAdjustmentsCard(data: closing),
            const SizedBox(height: AppTokens.sectionGap),
            ClosingShopPositionCard(
              data: closing,
              isPastPeriod: isPast,
              periodLabel: activeLabel,
            ),
            const SizedBox(height: AppTokens.sectionGap),
            ActionRow(
              icon: Icons.history,
              title: 'View transactions',
              onTap: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      _ReportHistoryPage(db: widget.db, initialRange: range),
                ),
              ),
            ),
          ]);
        } else {
          children.addAll([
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
          ]);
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
        }
        return ListView(
          padding: const EdgeInsets.all(AppTokens.gap),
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
