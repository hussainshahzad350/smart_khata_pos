import 'package:flutter/material.dart';

import '../../../l10n/redesign_strings.dart';
import '../tokens.dart';
import 'money.dart';

class DateBand extends StatelessWidget {
  const DateBand(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    height: VisualTokens.bandHeight,
    padding: const EdgeInsetsDirectional.symmetric(horizontal: AppTokens.gap),
    alignment: AlignmentDirectional.centerStart,
    decoration: BoxDecoration(
      color: context.khata.bandFill,
      border: Border(bottom: BorderSide(color: context.khata.divider)),
    ),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        label.toUpperCase(),
        style: VisualTokens.micro.copyWith(color: context.khata.grey),
      ),
    ),
  );
}

class ActivityCard extends StatelessWidget {
  const ActivityCard({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
    color: context.khata.surface,
    shape: RoundedRectangleBorder(
      side: BorderSide(color: context.khata.border),
      borderRadius: BorderRadius.circular(AppTokens.radius),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

class ActivityRow extends StatelessWidget {
  const ActivityRow({
    super.key,
    required this.type,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.amount,
    required this.onTap,
    this.last = false,
    this.cancelled = false,
  });
  final String type, title, subtitle;
  final IconData icon;
  final int? amount;
  final VoidCallback onTap;
  final bool last, cancelled;

  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    final dotColor = cancelled
        ? p.grey
        : switch (type) {
            'SALE' => p.green,
            'PURCHASE' => p.amber,
            'SALE_RETURN' => p.error,
            'PURCHASE_RETURN' => p.violet,
            _ =>
              amount != null && amount! > 0
                  ? p.green
                  : amount != null && amount! < 0
                  ? p.amber
                  : p.grey,
          };
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(
              minHeight: VisualTokens.activityHeight,
            ),
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: AppTokens.gap,
            ),
            decoration: BoxDecoration(
              border: last
                  ? null
                  : Border(bottom: BorderSide(color: p.divider)),
            ),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: AppTokens.compactGap),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: VisualTokens.title15.copyWith(
                          color: cancelled ? p.grey : p.ink,
                          decoration: cancelled
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                      Text(
                        cancelled ? '${R.cancelled} · $subtitle' : subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: AppTokens.caption,
                          fontWeight: AppTokens.weightRegular,
                          color: p.grey,
                        ),
                      ),
                    ],
                  ),
                ),
                if (amount case final value?) ...[
                  const SizedBox(width: AppTokens.compactGap),
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: AppTokens.activityAmountWidth,
                    ),
                    child: AmountText(
                      value,
                      signed: true,
                      currency: '',
                      rowCurrency: true,
                      numberStyle: VisualTokens.numRow,
                      decoration: cancelled ? TextDecoration.lineThrough : null,
                      color: cancelled
                          ? p.grey
                          : value < 0
                          ? (type == 'SALE_RETURN' ? p.error : p.amber)
                          : p.green,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
