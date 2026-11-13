import '../core/display_dates.dart';
import '../l10n/redesign_strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/shop_database.dart';
import 'design.dart';
import 'redesign_models.dart';
import 'redesign_providers.dart';
import 'redesign_widgets.dart';
import 'ledger_events.dart';
import 'ledger_view.dart';
import 'entry_card.dart';

class HistoryRedesign extends ConsumerStatefulWidget {
  const HistoryRedesign({super.key, required this.db, required this.onEntry});
  final ShopDatabase db;
  final ValueChanged<String> onEntry;
  @override
  ConsumerState<HistoryRedesign> createState() => HistoryRedesignState();
}

class HistoryRedesignState extends ConsumerState<HistoryRedesign> {
  final scroll = ScrollController();
  final items = <ActivityItem>[];
  bool loading = true, more = true, fetching = false;
  String? filter, error;
  DateTimeRange? range;
  int revision = 0;
  @override
  void initState() {
    super.initState();
    scroll.addListener(paginate);
    ledgerRevision.addListener(changed);
    fetch(reset: true);
  }

  void changed() {
    if (mounted) fetch(reset: true);
  }

  void paginate() {
    if (scroll.hasClients &&
        scroll.position.extentAfter < AppTokens.rowHeight &&
        more &&
        !fetching) {
      fetch();
    }
  }

  @override
  void dispose() {
    ledgerRevision.removeListener(changed);
    scroll.dispose();
    super.dispose();
  }

  Future<void> chooseDates() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      initialDateRange: range,
    );
    if (picked != null && mounted) {
      setState(() => range = picked);
      await fetch(reset: true);
    }
  }

  void clear() {
    setState(() {
      filter = null;
      range = null;
    });
    fetch(reset: true);
  }

  Future<void> fetch({bool reset = false}) async {
    if (fetching && !reset) return;
    if (reset) {
      revision++;
      items.clear();
      more = true;
    }
    final version = revision;
    setState(() {
      fetching = true;
      loading = items.isEmpty;
      error = null;
    });
    try {
      final page = await ref
          .read(redesignQueriesProvider(widget.db))
          .activity(
            filter: filter,
            from: range?.start.toIso8601String().substring(0, 10),
            to: range?.end.toIso8601String().substring(0, 10),
            limit: 50,
            beforeSequence: items.lastOrNull?.sequence,
          );
      if (!mounted || version != revision) return;
      setState(() {
        items.addAll(page);
        more = page.length == 50;
        fetching = false;
        loading = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) paginate();
      });
    } catch (_) {
      if (mounted && version == revision) {
        setState(() {
          loading = false;
          fetching = false;
          error = R.recordsError;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cells = <Object>[];
    String? day;
    for (final item in items) {
      if (item.day != day) {
        day = item.day;
        cells.add(day);
      }
      cells.add(item);
    }
    final filtered = filter != null || range != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsetsDirectional.symmetric(
            horizontal: AppTokens.gap,
          ),
          child: Row(
            children: [
              for (final pair in <(String, String?)>[
                (R.all, null),
                (R.sales, 'SALE'),
                (R.purchases, 'PURCHASE'),
                (R.cash, 'CASH'),
                (R.stock, 'STOCK'),
              ])
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    end: AppTokens.innerGap,
                  ),
                  child: ChoiceChip(
                    label: Text(pair.$1),
                    selected: filter == pair.$2,
                    onSelected: (_) {
                      setState(() => filter = pair.$2);
                      fetch(reset: true);
                    },
                  ),
                ),
            ],
          ),
        ),
        if (range != null)
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: AppTokens.gap,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${readableDate(range!.start.toIso8601String())} – ${readableDate(range!.end.toIso8601String())}',
                  ),
                ),
                TextButton(onPressed: clear, child: const Text(R.clearFilters)),
              ],
            ),
          ),
        Expanded(
          child: loading
              ? const LoadingSkeleton()
              : items.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.all(AppTokens.gap),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          error ?? (filtered ? R.filteredEmpty : R.noRecords),
                        ),
                        if (error != null)
                          TextButton(
                            onPressed: () => fetch(reset: true),
                            child: const Text(R.retry),
                          ),
                        if (filtered)
                          TextButton(
                            onPressed: clear,
                            child: const Text(R.clearFilters),
                          ),
                      ],
                    ),
                  ),
                )
              : CustomScrollView(
                  controller: scroll,
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsetsDirectional.all(AppTokens.gap),
                      sliver: SliverList.builder(
                        itemCount: cells.length,
                        itemBuilder: (context, index) {
                          final cell = cells[index];
                          if (cell is String) {
                            return DateBand(
                              activityDayLabel(postingDayLabel(cell)),
                            );
                          }
                          final item = cell as ActivityItem;
                          return ActivityTile(
                            key: ValueKey(item.id),
                            title: item.displayTitle,
                            subtitle: item.displaySubtitle,
                            type: item.type,
                            last:
                                index == cells.length - 1 ||
                                cells[index + 1] is String,
                            amount: item.amount,
                            icon: entryIcon(item.type),
                            cancelled: item.cancelled,
                            onTap: () => widget.onEntry(item.id),
                          );
                        },
                      ),
                    ),
                    if (fetching)
                      const SliverToBoxAdapter(
                        child: LinearProgressIndicator(),
                      ),
                    if (error != null)
                      SliverToBoxAdapter(
                        child: Column(
                          children: [
                            Text(error!),
                            TextButton(
                              onPressed: fetch,
                              child: const Text(R.retry),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}
