import 'package:drift/drift.dart' show QueryRow;
import 'package:flutter/material.dart';

import '../l10n/redesign_strings.dart';
import 'design.dart';

class ProductCard extends StatelessWidget {
  const ProductCard({super.key, required this.product, this.onTap});
  final QueryRow product;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final q = product.read<int>('quantity');
    final threshold = product.readNullable<int>('low_stock_threshold');
    final low = q > 0 && threshold != null && q <= threshold;
    final archived = product.read<int>('active') == 0;
    final status = StatusChip(
      label: archived
          ? 'Archived'
          : q == 0
          ? AppStrings.out
          : low
          ? AppStrings.low
          : AppStrings.ok,
      icon: archived
          ? Icons.archive_outlined
          : q == 0
          ? Icons.remove_circle_outline
          : low
          ? Icons.warning_amber_rounded
          : Icons.check_circle_outline,
      tone: archived || q == 0
          ? StatusTone.neutral
          : low
          ? StatusTone.caution
          : StatusTone.positive,
    );
    final name = Text(
      product.read<String>('name'),
      style: Theme.of(context).textTheme.titleMedium,
    );
    final quantity = Text(R.pieces(q));
    final price = Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          AppStrings.sellingPrice,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        AmountText(
          product.read<int>('default_sale_price_paisa'),
          textAlign: TextAlign.end,
        ),
      ],
    );
    final largeText =
        MediaQuery.textScalerOf(context).scale(1) >
        AppTokens.largeTextThreshold;
    final content = Padding(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: AppTokens.compactGap,
        vertical: AppTokens.innerGap,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (largeText) ...[
            name,
            const SizedBox(height: AppTokens.fieldInset),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: AppTokens.innerGap,
              runSpacing: AppTokens.fieldInset,
              children: [quantity, status],
            ),
            const SizedBox(height: AppTokens.fieldInset),
            price,
          ] else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: name),
                const SizedBox(width: AppTokens.innerGap),
                Expanded(
                  flex: 2,
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: status,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.fieldInset),
            Row(
              children: [
                Expanded(child: quantity),
                const SizedBox(width: AppTokens.innerGap),
                Expanded(flex: 2, child: price),
              ],
            ),
          ],
        ],
      ),
    );
    return SectionCard(
      padding: EdgeInsetsDirectional.zero,
      child: onTap == null ? content : InkWell(onTap: onTap, child: content),
    );
  }
}
