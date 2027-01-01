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
  const HistoryRedesign({
    super.key,
    required this.db,
    required this.onEntry,
    this.initialRange,
  });
  final ShopDatabase db;
  final ValueChanged<String> onEntry;
  final DateTimeRange? initialRange;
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
    range = widget.initialRange;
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

  String _rangeLabel(DateTimeRange r) {
    final startDay = r.start.toIso8601String().substring(0, 10);
    final endDay = r.end.toIso8601String().substring(0, 10);
    final startText = readableDate(startDay);
    if (startDay == endDay) return startText;
    return '$startText – ${readableDate(endDay)}';
  }

  @override
  Widget build(BuildContext context) {
    final groups = <({String day, List<ActivityItem> items})>[];
    for (final item in items) {
      if (groups.isEmpty || groups.last.day != item.day) {
        groups.add((day: item.day, items: [item]));
      } else {
        groups.last.items.add(item);
      }
    }
    final filtered = filter != null || range != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HorizontalEdgeFade(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsetsDirectional.fromSTEB(
              AppTokens.gap,
              AppTokens.innerGap,
              AppTokens.gap + 16,
              AppTokens.innerGap,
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
                    padding: const EdgeInsetsDirectional.only(end: 6),
                    child: Builder(
                      builder: (chipContext) => ChoiceChip(
                        label: Text(pair.$1),
                        labelPadding: const EdgeInsetsDirectional.symmetric(
                          horizontal: 6,
                        ),
                        visualDensity: VisualDensity.compact,
                        selected: filter == pair.$2,
                        onSelected: (_) {
                          setState(() => filter = pair.$2);
                          fetch(reset: true);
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
        if (range != null)
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: AppTokens.gap,
            ),
            child: Row(
              children: [
                Expanded(child: Text(_rangeLabel(range!))),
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
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        AppTokens.gap,
                        AppTokens.innerGap,
                        AppTokens.gap,
                        AppTokens.gap,
                      ),
                      sliver: SliverList.builder(
                        itemCount: groups.length,
                        itemBuilder: (context, index) {
                          final group = groups[index];
                          return Padding(
                            padding: EdgeInsetsDirectional.only(
                              bottom: index == groups.length - 1
                                  ? 0
                                  : AppTokens.compactGap,
                            ),
                            child: ActivityCard(
                              children: [
                                DateBand(postingDayLabel(group.day)),
                                for (var i = 0; i < group.items.length; i++)
                                  ActivityTile(
                                    key: ValueKey(group.items[i].id),
                                    title: group.items[i].displayTitle,
                                    subtitle: group.items[i].displaySubtitle,
                                    type: group.items[i].type,
                                    last: i == group.items.length - 1,
                                    amount: group.items[i].amount,
                                    icon: entryIcon(group.items[i].type),
                                    cancelled: group.items[i].cancelled,
                                    onTap: () =>
                                        widget.onEntry(group.items[i].id),
                                  ),
                              ],
                            ),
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
