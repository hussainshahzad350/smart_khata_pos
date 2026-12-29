import 'package:flutter/material.dart';

import '../tokens.dart';
import 'cards.dart';
import 'money.dart';

enum StatusTone { neutral, positive, caution, error }

class StatusChip extends StatelessWidget {
  const StatusChip({
    super.key,
    required this.label,
    this.icon = Icons.info_outline,
    this.tone = StatusTone.neutral,
  });
  final String label;
  final IconData icon;
  final StatusTone tone;
  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    final color = switch (tone) {
      StatusTone.neutral => p.grey,
      StatusTone.positive => p.green,
      StatusTone.caution => p.amber,
      StatusTone.error => p.error,
    };
    final background = switch (tone) {
      StatusTone.neutral => p.avatar,
      StatusTone.positive => p.greenTint,
      StatusTone.caution => p.amberTint,
      StatusTone.error => p.errorTint,
    };
    return Container(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: AppTokens.innerGap,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppTokens.radius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              style: TextStyle(fontSize: AppTokens.caption, color: color),
            ),
          ),
        ],
      ),
    );
  }
}

class EntryTile extends StatelessWidget {
  const EntryTile({
    super.key,
    required this.title,
    required this.amount,
    required this.onTap,
    this.subtitle,
    this.icon = Icons.receipt_long_outlined,
    this.cancelled = false,
    this.amountCaption,
    this.grouped = false,
  });
  final String title;
  final String? subtitle, amountCaption;
  final int amount;
  final IconData icon;
  final bool cancelled;
  final bool grouped;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final tile = InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsetsDirectional.symmetric(
          horizontal: AppTokens.gap,
          vertical: grouped ? 12 : AppTokens.gap,
        ),
        child: LayoutBuilder(
          builder: (context, b) {
            final identity = Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon),
                const SizedBox(width: AppTokens.innerGap),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontWeight: AppTokens.weightMedium,
                          decoration: cancelled
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          subtitle!,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                      if (cancelled) ...[
                        const SizedBox(height: AppTokens.innerGap),
                        const StatusChip(
                          label: 'Cancelled',
                          icon: Icons.undo_rounded,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            );
            final amountWidget = Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (amount == 0 && !cancelled)
                  Text(
                    amountCaption ?? 'No payment',
                    textAlign: TextAlign.end,
                    style: Theme.of(context).textTheme.bodySmall,
                  )
                else
                  AmountText(
                    amount,
                    signed: true,
                    decoration: cancelled ? TextDecoration.lineThrough : null,
                    textAlign: TextAlign.end,
                    color: cancelled
                        ? context.khata.grey
                        : amount > 0
                        ? context.khata.green
                        : context.khata.ink,
                  ),
                if (amountCaption != null && (amount != 0 || cancelled))
                  Text(
                    amountCaption!,
                    textAlign: TextAlign.end,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            );
            return MediaQuery.textScalerOf(context).scale(1) > 1.3 ||
                    b.maxWidth < 280
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      identity,
                      const SizedBox(height: AppTokens.innerGap),
                      amountWidget,
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 3, child: identity),
                      const SizedBox(width: AppTokens.innerGap),
                      Expanded(flex: 2, child: amountWidget),
                    ],
                  );
          },
        ),
      ),
    );
    return grouped ? tile : SectionCard(padding: EdgeInsets.zero, child: tile);
  }
}

class ActionRow extends StatelessWidget {
  const ActionRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon),
    title: Text(
      title,
      style: const TextStyle(fontWeight: AppTokens.weightMedium),
    ),
    subtitle: subtitle == null ? null : Text(subtitle!),
    trailing: Icon(
      Directionality.of(context) == TextDirection.rtl
          ? Icons.chevron_left
          : Icons.chevron_right,
    ),
    onTap: onTap,
  );
}
