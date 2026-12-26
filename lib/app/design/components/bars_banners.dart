import 'dart:math' as math;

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
    final large =
        MediaQuery.textScalerOf(context).scale(1) >
        AppTokens.largeTextThreshold;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(top: BorderSide(color: p.divider)),
      ),
      child: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxWidth = constraints.maxWidth;
            final innerWidth = (maxWidth - 32).clamp(0.0, double.infinity);
            final stacked = maxWidth < 280 || (maxWidth < 340 && large);
            final summary = Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label.toUpperCase(),
                  style: VisualTokens.micro.copyWith(color: p.grey, height: 1),
                ),
                AmountText(
                  total,
                  numberStyle: VisualTokens.numLarge,
                  textAlign: TextAlign.start,
                ),
              ],
            );
            final action = FilledButton(
              onPressed: onReview,
              style: FilledButton.styleFrom(textStyle: VisualTokens.actionText),
              child: FittedBox(fit: BoxFit.scaleDown, child: Text(reviewLabel)),
            );
            if (stacked) {
              return Padding(
                padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (helper case final reason?) ...[
                      const SizedBox(height: AppTokens.innerGap),
                      Text(
                        reason,
                        style: TextStyle(
                          fontSize: AppTokens.caption,
                          color: p.grey,
                        ),
                      ),
                    ],
                    const SizedBox(height: AppTokens.innerGap),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: summary,
                    ),
                    const SizedBox(height: AppTokens.innerGap),
                    SizedBox(
                      width: double.infinity,
                      height: AppTokens.touch,
                      child: action,
                    ),
                    const SizedBox(height: AppTokens.compactGap),
                  ],
                ),
              );
            }
            final narrow = maxWidth < 340;
            final buttonWidth = narrow || large
                ? math.min(168.0, innerWidth * 0.52)
                : 168.0;
            return ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 80),
              child: Padding(
                padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (helper case final reason?) ...[
                      const SizedBox(height: AppTokens.innerGap),
                      Text(
                        reason,
                        style: TextStyle(
                          fontSize: AppTokens.caption,
                          color: p.grey,
                        ),
                      ),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 80,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: AlignmentDirectional.centerStart,
                              child: summary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        SizedBox(
                          width: buttonWidth,
                          height: AppTokens.touch,
                          child: action,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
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
      borderRadius: BorderRadius.circular(AppTokens.radius),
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
