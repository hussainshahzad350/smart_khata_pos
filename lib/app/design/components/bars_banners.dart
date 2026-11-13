import 'package:flutter/material.dart';
import '../tokens.dart';
import 'buttons.dart';
import 'money.dart';

/// The shared review footer, ready for the Phase B purchase/sale screen migration.
class StickySummaryBar extends StatelessWidget {
  const StickySummaryBar({
    super.key,
    required this.total,
    required this.onReview,
    this.label = 'Total',
    this.reviewLabel = 'Review',
    this.helper,
  });
  final int total;
  final VoidCallback? onReview;
  final String label, reviewLabel;
  final String? helper;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.khata.surface,
      border: Border(top: BorderSide(color: context.khata.border)),
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.gap),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LayoutBuilder(
              builder: (context, b) {
                final summary = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: Theme.of(context).textTheme.bodySmall),
                    AmountText(total, size: AppTokens.heroAmount),
                  ],
                );
                final button = PrimaryButton(
                  onPressed: onReview,
                  child: Text(reviewLabel),
                );
                return MediaQuery.textScalerOf(context).scale(1) > 1.3
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          summary,
                          const SizedBox(height: AppTokens.innerGap),
                          button,
                        ],
                      )
                    : Row(
                        children: [
                          Expanded(child: summary),
                          const SizedBox(width: AppTokens.gap),
                          button,
                        ],
                      );
              },
            ),
            if (helper != null) ...[
              const SizedBox(height: AppTokens.innerGap),
              Text(helper!, style: Theme.of(context).textTheme.bodySmall),
            ],
          ],
        ),
      ),
    ),
  );
}

class InfoBanner extends StatelessWidget {
  const InfoBanner(
    this.message, {
    super.key,
    this.warning = false,
    this.error = false,
    this.content,
  });
  final String message;
  final Widget? content;
  final bool warning, error;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: error
          ? context.khata.errorTint
          : warning
          ? context.khata.amberTint
          : context.khata.info,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          error || warning ? Icons.warning_amber_rounded : Icons.info_outline,
          color: error
              ? context.khata.error
              : warning
              ? context.khata.amber
              : context.khata.violet,
        ),
        const SizedBox(width: 12),
        Expanded(child: content ?? Text(message)),
      ],
    ),
  );
}
