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
    this.compact = false,
  });
  final int total;
  final VoidCallback? onReview;
  final String label, reviewLabel;
  final String? helper;
  final bool compact;
  @override
  Widget build(BuildContext context) => compact
      ? _compactBar(context)
      : DecoratedBox(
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
                          Text(
                            label,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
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
  Widget _compactBar(BuildContext context) {
    final p = context.khata;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(top: BorderSide(color: p.divider)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: helper == null ? 80 : 100,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (helper case final reason?)
                  SizedBox(
                    height: 20,
                    width: double.infinity,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerEnd,
                      child: Text(
                        reason,
                        style: TextStyle(fontSize: 12, color: p.grey),
                      ),
                    ),
                  ),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 80,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerStart,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                label.toUpperCase(),
                                style: VisualTokens.micro.copyWith(
                                  color: p.grey,
                                  height: 1,
                                ),
                              ),
                              AmountText(
                                total,
                                numberStyle: VisualTokens.numLarge,
                                textAlign: TextAlign.start,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 168,
                      height: 48,
                      child: FilledButton(
                        onPressed: onReview,
                        style: FilledButton.styleFrom(
                          textStyle: VisualTokens.actionText,
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(reviewLabel),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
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
