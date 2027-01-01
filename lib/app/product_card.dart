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
    final tracksImei = product.data.containsKey('tracks_imei')
        ? product.read<int>('tracks_imei') == 1
        : false;
    final showException = archived || q == 0 || low;
    final statusBadge = showException
        ? StatusChip(
            label: archived
                ? 'Archived'
                : q == 0
                ? AppStrings.out
                : AppStrings.low,
            icon: archived
                ? Icons.archive_outlined
                : q == 0
                ? Icons.remove_circle_outline
                : Icons.warning_amber_rounded,
            tone: archived
                ? StatusTone.neutral
                : q == 0
                ? StatusTone.error
                : StatusTone.caution,
          )
        : null;
    final imeiBadge = tracksImei
        ? Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: context.khata.divider,
              borderRadius: BorderRadius.circular(AppTokens.innerGap),
            ),
            child: Text(
              'IMEI',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: context.khata.grey,
                fontWeight: AppTokens.weightMedium,
              ),
            ),
          )
        : null;
    final name = Text(
      product.read<String>('name'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.titleSmall,
    );
    final qtyText = Text(
      tracksImei ? '$q ${q == 1 ? 'unit' : 'units'}' : R.pieces(q),
      style: Theme.of(
        context,
      ).textTheme.bodySmall?.copyWith(color: context.khata.grey),
    );
    final price = AmountText(
      product.read<int>('default_sale_price_paisa'),
      size: AppTokens.body,
      currency: '',
      textAlign: TextAlign.end,
    );
    final largeText =
        MediaQuery.textScalerOf(context).scale(1) >
        AppTokens.largeTextThreshold;
    final content = Padding(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: AppTokens.gap,
        vertical: AppTokens.compactGap,
      ),
      child: largeText
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                name,
                const SizedBox(height: 4),
                Wrap(
                  spacing: AppTokens.innerGap,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [qtyText, ?imeiBadge, ?statusBadge],
                ),
                const SizedBox(height: 4),
                Align(alignment: AlignmentDirectional.centerEnd, child: price),
              ],
            )
          : Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(child: name),
                          if (imeiBadge != null) ...[
                            const SizedBox(width: 6),
                            imeiBadge,
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [qtyText, ?statusBadge],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppTokens.innerGap),
                price,
              ],
            ),
    );
    return onTap == null ? content : InkWell(onTap: onTap, child: content);
  }
}
