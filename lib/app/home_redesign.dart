import '../l10n/redesign_strings.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import '../core/display_dates.dart' show readableDate;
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
final homeClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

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
    ref
        .read(profitVisibilityStoreProvider)
        .read()
        .then((v) {
          if (ref.mounted && version == revision) state = v;
        })
        .catchError((_) {});
    return false;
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
    this.onReceive,
    this.onPay,
    this.receivables = 0,
    this.payables = 0,
    this.business = 'Smart Khata',
    this.now,
    this.info,
    this.onInfo,
  });
  final HomeSnapshot snapshot;
  final VoidCallback onReports, onSell, onBuy, onHistory;
  final VoidCallback? onReceive, onPay;
  final int receivables;
  final int payables;
  final ValueChanged<String> onEntry;
  final String business;
  final DateTime? now;
  final String? info;
  final VoidCallback? onInfo;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visible = ref.watch(profitVisibilityProvider);
    final instant = now ?? ref.watch(homeClockProvider)();
    final p = context.khata;
    final large =
        MediaQuery.textScalerOf(context).scale(1) >
        AppTokens.largeTextThreshold;
    final micro = VisualTokens.micro.copyWith(
      color: VisualTokens.onHeroMuted,
      height: 1.0,
    );
    final statMicro = micro.copyWith(color: VisualTokens.onHeroStatLabel);
    final date = readableDate(karachiDay(instant), includeWeekday: true);
    Future<void> onToggleProfit() async {
      try {
        await ref.read(profitVisibilityProvider.notifier).toggle();
      } catch (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text(R.preferenceError)));
        }
      }
    }

    Widget buildEyeButton({EdgeInsetsGeometry padding = EdgeInsets.zero}) =>
        IconButton(
          tooltip: visible ? R.hideProfit : R.showProfit,
          padding: padding,
          constraints: const BoxConstraints.tightFor(
            width: AppTokens.touch,
            height: AppTokens.touch,
          ),
          onPressed: onToggleProfit,
          icon: Icon(
            visible ? Icons.visibility_outlined : Icons.visibility_off_outlined,
            size: VisualTokens.eyeIconSize,
            color: VisualTokens.onHero,
          ),
        );

    double profitLabelWidth() {
      final painter = TextPainter(
        text: TextSpan(text: R.profitToday.toUpperCase(), style: statMicro),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    Widget stat(String label, int amount, {bool profit = false}) {
      final caption = Text(label.toUpperCase(), style: statMicro);
      final value = profit && !visible
          ? Text(
              R.hiddenProfit,
              style: VisualTokens.numStat.copyWith(color: VisualTokens.onHero),
            )
          : AmountText(
              wholeRupees(amount),
              numberStyle: VisualTokens.numStat,
              color: VisualTokens.onHero,
              textAlign: TextAlign.start,
            );
      if (large && !profit) {
        return Row(
          children: [
            Expanded(child: caption),
            Flexible(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: value,
              ),
            ),
          ],
        );
      }
      if (large && profit) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Flexible(
                  child: Text(
                    label.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: statMicro,
                  ),
                ),
                buildEyeButton(),
              ],
            ),
            Align(alignment: AlignmentDirectional.centerStart, child: value),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 14,
            child: Padding(
              padding: EdgeInsetsDirectional.only(
                end: profit ? VisualTokens.profitEyeReserve : 0,
              ),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    label.toUpperCase(),
                    maxLines: 1,
                    style: statMicro,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 2),
          value,
        ],
      );
    }

    final stats = [
      stat(R.salesToday, snapshot.sales),
      stat(R.profitToday, snapshot.profit, profit: true),
      stat(R.stockAtCost, snapshot.stock),
    ];
    final rows = <Widget>[];
    final activity = snapshot.activity
        .take(VisualTokens.homeActivityCount)
        .toList();
    for (var index = 0; index < activity.length; index++) {
      final item = activity[index];
      if (index == 0 || activity[index - 1].day != item.day) {
        rows.add(DateBand(postingDayLabel(item.day, now: instant)));
      }
      rows.add(
        ActivityTile(
          key: ValueKey(item.id),
          type: item.type,
          title: item.displayTitle,
          subtitle: item.displaySubtitle,
          amount: item.amount,
          icon: entryIcon(item.type),
          cancelled: item.cancelled,
          last: index == activity.length - 1,
          onTap: () => onEntry(item.id),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 8),
      children: [
        if (info != null && onInfo != null)
          Material(
            color: p.amberTint,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTokens.radius),
              side: BorderSide(color: p.amber.withValues(alpha: 0.3)),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(AppTokens.radius),
              onTap: onInfo,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: AppTokens.touch),
                child: Padding(
                  padding: const EdgeInsetsDirectional.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        size: 18,
                        color: p.amber,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          info!,
                          style: TextStyle(
                            fontSize: AppTokens.caption,
                            color: p.ink,
                          ),
                        ),
                      ),
                      Icon(
                        Directionality.of(context) == TextDirection.rtl
                            ? Icons.chevron_left
                            : Icons.chevron_right,
                        size: 18,
                        color: p.amber,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(height: 12),
        Material(
          type: MaterialType.transparency,
          child: Semantics(
            hint: 'Open reports',
            child: Ink(
              decoration: BoxDecoration(
                gradient: p.heroGradient,
                borderRadius: BorderRadius.circular(AppTokens.radius),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(AppTokens.radius),
                onTap: onReports,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (large)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              business,
                              style: VisualTokens.title15.copyWith(
                                color: VisualTokens.onHero,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Flexible(
                                  child: Text(
                                    date,
                                    textAlign: TextAlign.end,
                                    style: const TextStyle(
                                      fontSize: AppTokens.caption,
                                      color: VisualTokens.onHeroMuted,
                                    ),
                                  ),
                                ),
                                Icon(
                                  Directionality.of(context) ==
                                          TextDirection.rtl
                                      ? Icons.chevron_left
                                      : Icons.chevron_right,
                                  size: 18,
                                  color: VisualTokens.onHeroMuted,
                                ),
                              ],
                            ),
                          ],
                        )
                      else
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Text(
                                business,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: VisualTokens.title15.copyWith(
                                  color: VisualTokens.onHero,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Text(
                                  date,
                                  textAlign: TextAlign.end,
                                  maxLines: 1,
                                  softWrap: false,
                                  style: const TextStyle(
                                    fontSize: AppTokens.caption,
                                    color: VisualTokens.onHeroMuted,
                                  ),
                                ),
                                Icon(
                                  Directionality.of(context) ==
                                          TextDirection.rtl
                                      ? Icons.chevron_left
                                      : Icons.chevron_right,
                                  size: 18,
                                  color: VisualTokens.onHeroMuted,
                                ),
                              ],
                            ),
                          ],
                        ),
                      const SizedBox(height: 12),
                      Text(R.cashAvailable.toUpperCase(), style: micro),
                      AmountText(
                        wholeRupees(snapshot.cash),
                        numberStyle: VisualTokens.numHero,
                        color: VisualTokens.onHero,
                        textAlign: TextAlign.start,
                      ),
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsetsDirectional.symmetric(
                          horizontal: 12,
                        ),
                        decoration: BoxDecoration(
                          color: VisualTokens.heroPanel,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: large
                            ? Padding(
                                padding: const EdgeInsetsDirectional.symmetric(
                                  vertical: 10,
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    stats[0],
                                    const SizedBox(height: 6),
                                    stats[1],
                                    const SizedBox(height: 6),
                                    stats[2],
                                  ],
                                ),
                              )
                            : LayoutBuilder(
                                builder: (context, bounds) {
                                  final totalGap =
                                      VisualTokens.statGap *
                                      (VisualTokens.statColumns - 1);
                                  final columnWidth =
                                      (bounds.maxWidth - totalGap) /
                                      VisualTokens.statColumns;
                                  final maxProfitLabel =
                                      (columnWidth -
                                              VisualTokens.profitEyeReserve)
                                          .clamp(0.0, double.infinity);
                                  final profitStart =
                                      columnWidth + VisualTokens.statGap;
                                  final desiredIconStart =
                                      profitStart +
                                      profitLabelWidth().clamp(
                                        0.0,
                                        maxProfitLabel,
                                      ) +
                                      VisualTokens.eyeGap;
                                  final maxButtonOffset =
                                      (columnWidth - AppTokens.touch).clamp(
                                        0.0,
                                        double.infinity,
                                      );
                                  final buttonStart =
                                      (desiredIconStart +
                                              (VisualTokens.eyeIconSize -
                                                      AppTokens.touch) /
                                                  2)
                                          .clamp(
                                            profitStart,
                                            profitStart + maxButtonOffset,
                                          );
                                  final maxIconPad =
                                      AppTokens.touch -
                                      VisualTokens.eyeIconSize;
                                  final iconPadStart =
                                      (desiredIconStart - buttonStart).clamp(
                                        0.0,
                                        maxIconPad,
                                      );
                                  final iconPadEnd = maxIconPad - iconPadStart;
                                  const iconPadTop = 8.5;
                                  final iconPadBottom = maxIconPad - iconPadTop;
                                  return Stack(
                                    children: [
                                      ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          minHeight: AppTokens.touch,
                                        ),
                                        child: Padding(
                                          padding:
                                              const EdgeInsetsDirectional.symmetric(
                                                vertical: 10,
                                              ),
                                          child: Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              for (
                                                var i = 0;
                                                i < stats.length;
                                                i++
                                              ) ...[
                                                if (i > 0)
                                                  const SizedBox(
                                                    width: VisualTokens.statGap,
                                                  ),
                                                Expanded(child: stats[i]),
                                              ],
                                            ],
                                          ),
                                        ),
                                      ),
                                      PositionedDirectional(
                                        start: buttonStart,
                                        top: 0,
                                        child: buildEyeButton(
                                          padding:
                                              EdgeInsetsDirectional.fromSTEB(
                                                iconPadStart,
                                                iconPadTop,
                                                iconPadEnd,
                                                iconPadBottom,
                                              ),
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 48,
                child: FilledButton(
                  onPressed: onSell,
                  style: FilledButton.styleFrom(
                    backgroundColor: p.primaryButton,
                    foregroundColor: VisualTokens.onHero,
                    textStyle: VisualTokens.actionText,
                  ),
                  child: const _HomeAction(R.sell, Icons.shopping_bag_outlined),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: SizedBox(
                height: 48,
                child: OutlinedButton(
                  onPressed: onBuy,
                  style: OutlinedButton.styleFrom(
                    backgroundColor: p.surface,
                    foregroundColor: p.violet,
                    side: BorderSide(color: p.violet, width: 1.5),
                    textStyle: VisualTokens.actionText,
                  ),
                  child: const _HomeAction(R.buy, Icons.download_outlined),
                ),
              ),
            ),
          ],
        ),
        if (onReceive != null || onPay != null) ...[
          const SizedBox(height: 8),
          if (large)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (onReceive != null)
                  _BalanceCard(
                    label: 'To receive',
                    amount: receivables,
                    icon: Icons.south_west_rounded,
                    tint: p.greenTint,
                    color: p.green,
                    onTap: onReceive!,
                  ),
                if (onReceive != null && onPay != null)
                  const SizedBox(height: 8),
                if (onPay != null)
                  _BalanceCard(
                    label: 'To pay',
                    amount: payables,
                    icon: Icons.north_east_rounded,
                    tint: p.errorTint,
                    color: p.error,
                    onTap: onPay!,
                  ),
              ],
            )
          else
            Row(
              children: [
                if (onReceive != null)
                  Expanded(
                    child: _BalanceCard(
                      label: 'To receive',
                      amount: receivables,
                      icon: Icons.south_west_rounded,
                      tint: p.greenTint,
                      color: p.green,
                      onTap: onReceive!,
                    ),
                  ),
                if (onReceive != null && onPay != null)
                  const SizedBox(width: 12),
                if (onPay != null)
                  Expanded(
                    child: _BalanceCard(
                      label: 'To pay',
                      amount: payables,
                      icon: Icons.north_east_rounded,
                      tint: p.errorTint,
                      color: p.error,
                      onTap: onPay!,
                    ),
                  ),
              ],
            ),
        ],
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                R.recentActivity,
                style: VisualTokens.sectionTitle.copyWith(color: p.ink),
              ),
            ),
            TextButton(
              onPressed: onHistory,
              style: TextButton.styleFrom(
                minimumSize: const Size(AppTokens.touch, AppTokens.touch),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsetsDirectional.only(start: 12),
                foregroundColor: p.violet,
                textStyle: const TextStyle(
                  fontSize: AppTokens.body,
                  fontWeight: AppTokens.weightMedium,
                ),
              ),
              child: const Text(R.seeAll),
            ),
          ],
        ),
        if (rows.isEmpty)
          const Text(R.noActivity)
        else
          ActivityCard(children: rows),
      ],
    );
  }
}

class _BalanceCard extends StatelessWidget {
  const _BalanceCard({
    required this.label,
    required this.amount,
    required this.icon,
    required this.tint,
    required this.color,
    required this.onTap,
  });

  final String label;
  final int amount;
  final IconData icon;
  final Color tint;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    return Material(
      color: tint,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radius),
        side: BorderSide(color: color.withValues(alpha: 0.25)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTokens.radius),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppTokens.touch),
          child: Padding(
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: 12,
              vertical: 8,
            ),
            child: Row(
              children: [
                Icon(icon, size: 18, color: color),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: AppTokens.caption,
                          fontWeight: AppTokens.weightMedium,
                          color: color,
                          height: 1.1,
                        ),
                      ),
                      const SizedBox(height: 2),
                      AmountText(
                        wholeRupees(amount),
                        numberStyle: TextStyle(
                          fontSize: AppTokens.body,
                          fontWeight: AppTokens.weightBold,
                          color: p.ink,
                          height: 1.1,
                        ),
                        color: p.ink,
                        textAlign: TextAlign.start,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HomeAction extends StatelessWidget {
  const _HomeAction(this.label, this.icon);
  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 20),
      const SizedBox(width: 6),
      Flexible(
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    ],
  );
}
