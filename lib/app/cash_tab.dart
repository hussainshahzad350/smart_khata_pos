import 'package:flutter/material.dart';

import '../data/shop_database.dart' show CashKind;
import 'cash_page.dart';
import 'design.dart';

class CashTab extends StatelessWidget {
  const CashTab({
    super.key,
    required this.cash,
    required this.onOpenCash,
    this.clockWarning,
  });

  final int cash;
  final ValueChanged<CashKind> onOpenCash;
  final String? clockWarning;

  Widget _heading(BuildContext context, String title) => Padding(
    padding: const EdgeInsetsDirectional.symmetric(
      vertical: AppTokens.compactGap,
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
      ],
    ),
  );

  List<Widget> _group(
    BuildContext context,
    String title,
    List<CashKind> kinds,
  ) => [
    _heading(context, title),
    SectionCard(
      padding: EdgeInsetsDirectional.zero,
      child: Column(
        children: [
          for (final kind in kinds)
            ActionRow(
              icon: switch (kind) {
                CashKind.investment => Icons.south_west_rounded,
                CashKind.income => Icons.add_circle_outline,
                CashKind.withdrawal => Icons.north_east_rounded,
                _ => Icons.receipt_long_outlined,
              },
              title: cashLabel(kind),
              onTap: () => onOpenCash(kind),
            ),
        ],
      ),
    ),
  ];

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsetsDirectional.fromSTEB(
      AppTokens.gap,
      AppTokens.gap,
      AppTokens.gap,
      88,
    ),
    children: [
      if (clockWarning != null) ...[
        InfoBanner(clockWarning!, warning: true),
        const SizedBox(height: AppTokens.gap),
      ],
      SectionCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Cash available', style: TextStyle(color: context.khata.grey)),
            const SizedBox(height: AppTokens.innerGap),
            AmountText(
              cash,
              size: AppTokens.heroAmount,
              textAlign: TextAlign.start,
            ),
          ],
        ),
      ),
      ..._group(context, 'Money in', [CashKind.investment, CashKind.income]),
      ..._group(context, 'Money out', [CashKind.expense, CashKind.withdrawal]),
      const SizedBox(height: AppTokens.sectionGap),
      SectionCard(
        padding: EdgeInsetsDirectional.zero,
        child: ActionRow(
          icon: Icons.calculate_outlined,
          title: 'Count cash',
          onTap: () => onOpenCash(CashKind.adjustment),
        ),
      ),
    ],
  );
}
