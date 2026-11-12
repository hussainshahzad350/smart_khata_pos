import '../l10n/redesign_strings.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'design.dart';
import 'redesign_models.dart';
import 'redesign_widgets.dart';
import 'ledger_view.dart';
import 'entry_card.dart';

class ProfitVisibilityStore {
  Future<File> get file async => File(
    '${(await getApplicationSupportDirectory()).path}/profit-visible.txt',
  );
  Future<bool> read() async {
    try {
      return (await (await file).readAsString()).trim() != 'hidden';
    } catch (_) {
      return true;
    }
  }

  Future<void> write(bool visible) async {
    final f = await file;
    await f.parent.create(recursive: true);
    await f.writeAsString(visible ? 'shown' : 'hidden', flush: true);
  }
}

final profitVisibilityStoreProvider = Provider(
  (ref) => ProfitVisibilityStore(),
);
final profitVisibilityProvider =
    NotifierProvider<ProfitVisibilityController, bool>(
      ProfitVisibilityController.new,
    );

class ProfitVisibilityController extends Notifier<bool> {
  int revision = 0;
  bool writing = false;
  @override
  bool build() {
    final version = revision;
    ref.read(profitVisibilityStoreProvider).read().then((v) {
      if (ref.mounted && version == revision) state = v;
    });
    return true;
  }

  Future<void> toggle() async {
    if (writing) return;
    writing = true;
    final next = !state;
    revision++;
    try {
      await ref.read(profitVisibilityStoreProvider).write(next);
      if (ref.mounted) state = next;
    } finally {
      writing = false;
    }
  }
}

class HomeRedesign extends ConsumerWidget {
  const HomeRedesign({
    super.key,
    required this.snapshot,
    required this.onReports,
    required this.onSell,
    required this.onBuy,
    required this.onHistory,
    required this.onEntry,
    this.info,
    this.onInfo,
  });
  final HomeSnapshot snapshot;
  final VoidCallback onReports, onSell, onBuy, onHistory;
  final ValueChanged<String> onEntry;
  final String? info;
  final VoidCallback? onInfo;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visible = ref.watch(profitVisibilityProvider);
    final caption = Theme.of(context).textTheme.bodySmall;
    final large =
        MediaQuery.textScalerOf(context).scale(1) >
        AppTokens.largeTextThreshold;
    Widget metric(String label, int amount, {bool profit = false}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: caption),
        if (profit && !visible)
          Text(R.hiddenProfit, style: Theme.of(context).textTheme.titleMedium)
        else
          AmountText(wholeRupees(amount), textAlign: TextAlign.start),
      ],
    );
    final summary = SectionCard(
      child: InkWell(
        onTap: onReports,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(R.cashAvailable, style: caption),
            AmountText(
              wholeRupees(snapshot.cash),
              size: AppTokens.heroAmount,
              textAlign: TextAlign.start,
            ),
            const Divider(height: AppTokens.innerGap),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: metric(R.salesToday, snapshot.sales)),
                Expanded(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: AppTokens.touch,
                    ),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Padding(
                          padding: const EdgeInsetsDirectional.only(
                            end: AppTokens.touch,
                          ),
                          child: metric(
                            R.profitToday,
                            snapshot.profit,
                            profit: true,
                          ),
                        ),
                        PositionedDirectional(
                          top: 0,
                          end: 0,
                          child: IconButton(
                            tooltip: visible ? R.hideProfit : R.showProfit,
                            onPressed: () async {
                              try {
                                await ref
                                    .read(profitVisibilityProvider.notifier)
                                    .toggle();
                              } catch (_) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(R.preferenceError),
                                    ),
                                  );
                                }
                              }
                            },
                            icon: Icon(
                              visible
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            if (large)
              metric(R.stockAtCost, snapshot.stock)
            else
              Row(
                children: [
                  Expanded(child: Text(R.stockAtCost, style: caption)),
                  AmountText(wholeRupees(snapshot.stock)),
                ],
              ),
          ],
        ),
      ),
    );
    final rows = <Widget>[];
    String? day;
    for (final item in snapshot.activity) {
      if (item.day != day) {
        rows.add(DateGroupHeader(postingDayLabel(item.day)));
        day = item.day;
      }
      rows.add(
        ActivityTile(
          key: ValueKey(item.id),
          title: item.title,
          subtitle: item.subtitle,
          amount: item.amount,
          icon: entryIcon(item.type),
          cancelled: item.cancelled,
          onTap: () => onEntry(item.id),
        ),
      );
    }
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsetsDirectional.all(AppTokens.gap),
          sliver: SliverList.list(
            children: [
              if (info != null && onInfo != null)
                InfoStrip(info!, onTap: onInfo!),
              summary,
              const SizedBox(height: AppTokens.compactGap),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: large ? null : AppTokens.primaryHeight,
                      child: FilledButton.icon(
                        onPressed: onSell,
                        icon: const Icon(Icons.sell_outlined),
                        label: const Text(R.sell),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppTokens.compactGap),
                  Expanded(
                    child: SizedBox(
                      height: large ? null : AppTokens.primaryHeight,
                      child: OutlinedButton.icon(
                        onPressed: onBuy,
                        icon: const Icon(Icons.shopping_cart_outlined),
                        label: const Text(R.buy),
                      ),
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      R.recentActivity,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  TextButton(onPressed: onHistory, child: const Text(R.seeAll)),
                ],
              ),
              if (rows.isEmpty) const Text(R.noActivity) else ...rows,
            ],
          ),
        ),
      ],
    );
  }
}
