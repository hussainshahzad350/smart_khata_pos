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
    this.worth,
    this.productTransactions,
    this.entryItems,
    this.ownerStock, {
    this.cashBalance = 0,
    this.stockBalance = 0,
    this.receivables = 0,
    this.payables = 0,
  });
  final LedgerReport report;
  final List<QueryRow> rows, products;
  final Map<String, int> cash;
  final int worth;
  final Set<String>? productTransactions;
  final Map<String, String> entryItems;
  final int ownerStock;
  final int cashBalance;
  final int stockBalance;
  final int receivables;
  final int payables;
}

class _ReportsPageState extends State<ReportsPage> {
  DateTimeRange? range;
  String? type, product;
  int period = 0, limit = 50;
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
    if (widget.history) {
      period = 5;
    } else {
      setRange(0);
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
  Future<_ReportData> load() async {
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
    final cashBalance = await widget.db.cash();
    final stockBalance = await widget.db.stock();
    final overview = await widget.db.accountsOverview(includeArchived: true);
    final worth = checkedSigned(
      BigInt.from(cashBalance) +
          BigInt.from(stockBalance) +
          BigInt.from(overview.totalReceivablesPaisa) -
          BigInt.from(overview.totalPayablesPaisa),
    );
    return _ReportData(
      await widget.db.report(
        from: range == null ? null : day(range!.start),
        to: range == null ? null : day(range!.end),
      ),
      widget.history ? await widget.db.history() : [],
      products,
      {
        for (final m in movements)
          m.read<String>('transaction_id'): m.read<int>('n'),
      },
      worth,
      matched,
      widget.history ? await entryItemSummaries(widget.db) : {},
      widget.history
          ? 0
          : await widget.db.contributedStock(
              from: range == null ? null : day(range!.start),
              to: range == null ? null : day(range!.end),
            ),
      cashBalance: cashBalance,
      stockBalance: stockBalance,
      receivables: overview.totalReceivablesPaisa,
      payables: overview.totalPayablesPaisa,
    );
  }

  Widget group(String title, Map<String, int> values) {
    final nonzero = values.entries.where((e) => e.value != 0).toList();
    if (nonzero.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsetsDirectional.only(bottom: AppTokens.sectionGap),
      child: SectionCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: AppTokens.innerGap),
            for (final e in nonzero)
              Padding(
                padding: const EdgeInsetsDirectional.symmetric(
                  vertical: AppTokens.innerGap,
                ),
                child: MoneyRow(label: e.key, amount: e.value),
              ),
          ],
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
                  : '${readableDate(day(range!.start))} – ${readableDate(day(range!.end))}'
            : periods[4];
        final children = <Widget>[
          if (!widget.history)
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
                            selected: period == i,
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
            )
          else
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
          final calculation = <String, int>{
            'Sales': d.report.amounts['sales_paisa']!,
            AppStrings.costOfItemsSold: -d.report.amounts['cogs_paisa']!,
            'Expenses': -d.report.amounts['expense_paisa']!,
            if (d.report.amounts['other_income_paisa'] != 0)
              'Other income': d.report.amounts['other_income_paisa']!,
            if (d.report.amounts['stock_loss_paisa'] != 0)
              'Stock losses': -d.report.amounts['stock_loss_paisa']!,
            if (d.report.amounts['cash_adjustment_paisa'] != 0)
              'Cash differences': d.report.amounts['cash_adjustment_paisa']!,
          };
          children.addAll([
            SectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(AppStrings.profit),
                  const SizedBox(height: AppTokens.innerGap),
                  AmountText(
                    d.report.profit,
                    size: AppTokens.heroAmount,
                    textAlign: TextAlign.start,
                    wholeRupees: true,
                  ),
                  const Divider(height: AppTokens.sectionGap),
                  for (final item in calculation.entries)
                    Padding(
                      padding: const EdgeInsetsDirectional.symmetric(
                        vertical: 4,
                      ),
                      child: MoneyRow(
                        label: item.key,
                        amount: item.value,
                        signed: true,
                        wholeRupees: item.key == AppStrings.costOfItemsSold,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: AppTokens.sectionGap),
            group('Owner funds', {
              'Existing stock added': d.ownerStock,
              'Cash added': checkedSigned(
                BigInt.from(d.report.amounts['investment_paisa']!) -
                    BigInt.from(d.ownerStock),
              ),
              'Cash taken': -d.report.amounts['withdrawal_paisa']!,
            }),
            if (d.report.amounts.values.every((v) => v == 0))
              const Padding(
                padding: EdgeInsetsDirectional.only(
                  bottom: AppTokens.sectionGap,
                ),
                child: Text('No activity in this date range.'),
              ),
            SectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Current shop value',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: AppTokens.innerGap),
                  AmountText(
                    d.worth,
                    textAlign: TextAlign.start,
                    wholeRupees: true,
                  ),
                  const SizedBox(height: AppTokens.innerGap),
                  const Divider(height: AppTokens.gap),
                  MoneyRow(label: 'Cash', amount: d.cashBalance),
                  MoneyRow(
                    label: 'Stock at cost',
                    amount: d.stockBalance,
                    wholeRupees: true,
                  ),
                  if (d.receivables != 0)
                    MoneyRow(
                      label: 'Receivables',
                      amount: d.receivables,
                      signed: true,
                    ),
                  if (d.payables != 0)
                    MoneyRow(
                      label: 'Payables',
                      amount: -d.payables,
                      signed: true,
                    ),
                ],
              ),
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
