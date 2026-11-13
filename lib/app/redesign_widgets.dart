import '../l10n/redesign_strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/finance.dart';
import 'design.dart';

/// Formats editable PKR amounts while preserving the cursor and partial decimals.
class MoneyInputFormatter extends TextInputFormatter {
  const MoneyInputFormatter();
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final raw = newValue.text.replaceAll(',', '');
    if (!RegExp(r'^\d*(\.\d{0,2})?$').hasMatch(raw)) return oldValue;
    final before = newValue.text
        .substring(
          0,
          newValue.selection.extentOffset.clamp(0, newValue.text.length),
        )
        .replaceAll(',', '')
        .length;
    final parts = raw.split('.');
    final whole = parts.first.replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+$)'),
      (m) => '${m[1]},',
    );
    final text = '$whole${parts.length > 1 ? '.${parts[1]}' : ''}';
    var offset = 0, digits = 0;
    while (offset < text.length && digits < before) {
      if (text[offset] != ',') digits++;
      offset++;
    }
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: offset),
    );
  }
}

class AppSearchField extends StatelessWidget {
  const AppSearchField({
    super.key,
    required this.controller,
    required this.onChanged,
    this.enabled = true,
  });
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final bool enabled;
  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    enabled: enabled,
    onChanged: onChanged,
    decoration: const InputDecoration(
      labelText: R.searchProducts,
      prefixIcon: Icon(Icons.search),
    ),
  );
}

class ProductResultTile extends StatelessWidget {
  const ProductResultTile({
    super.key,
    required this.name,
    required this.price,
    required this.stock,
    required this.onTap,
    this.disabled = false,
    this.low = false,
  });
  final String name;
  final int price, stock;
  final bool disabled, low;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final large =
        MediaQuery.textScalerOf(context).scale(1) >
        AppTokens.largeTextThreshold;
    final stockText = Text(
      '${disabled ? R.outOfStock : R.inStock(stock)}${low ? R.stockSuffix : ''}',
    );
    final amount = AmountText(
      price,
      size: AppTokens.body,
      textAlign: large ? TextAlign.start : TextAlign.end,
    );
    return ListTile(
      enabled: !disabled,
      onTap: disabled ? null : onTap,
      title: Text(name),
      subtitle: large
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [stockText, amount],
            )
          : stockText,
      trailing: large
          ? null
          : ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppTokens.productPriceWidth,
              ),
              child: amount,
            ),
    );
  }
}

class QuantityStepper extends StatelessWidget {
  const QuantityStepper({
    super.key,
    required this.controller,
    required this.onChanged,
    required this.onStep,
    this.enabled = true,
    this.atLimit = false,
    this.error,
  });
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final ValueChanged<int> onStep;
  final bool enabled, atLimit;
  final String? error;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      IconButton(
        tooltip: R.decreaseQuantity,
        onPressed: enabled ? () => onStep(-1) : null,
        icon: const Icon(Icons.remove),
      ),
      Expanded(
        child: TextField(
          controller: controller,
          enabled: enabled,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onChanged: onChanged,
          decoration: InputDecoration(
            labelText: R.quantityShort,
            contentPadding: const EdgeInsetsDirectional.symmetric(
              horizontal: AppTokens.fieldInset,
              vertical: AppTokens.gap,
            ),
            errorText: error,
            errorMaxLines: 3,
          ),
        ),
      ),
      IconButton(
        tooltip: R.increaseQuantity,
        onPressed: enabled && !atLimit ? () => onStep(1) : null,
        icon: const Icon(Icons.add),
      ),
    ],
  );
}

class LineItemCard extends StatelessWidget {
  const LineItemCard({
    super.key,
    required this.name,
    required this.stock,
    required this.sale,
    required this.quantity,
    required this.price,
    required this.total,
    required this.onRemove,
    this.lastCost,
  });
  final String name;
  final int stock;
  final int? total;
  final bool sale;
  final Widget quantity, price;
  final VoidCallback? onRemove;
  final String? lastCost;
  @override
  Widget build(BuildContext context) => SectionCard(
    child: LayoutBuilder(
      builder: (context, bounds) {
        final large =
            MediaQuery.textScalerOf(context).scale(1) >
                AppTokens.largeTextThreshold ||
            bounds.maxWidth < AppTokens.compactLineWidth;
        final amount = total == null
            ? null
            : AmountText(total!, size: AppTokens.body);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: large ? null : AppTokens.productNameLines,
                        overflow: large ? null : TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      Text(
                        R.inStock(stock),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: R.remove(name),
                  onPressed: onRemove,
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
            if (large) ...[
              quantity,
              price,
              if (amount != null)
                Align(alignment: AlignmentDirectional.centerEnd, child: amount),
            ] else
              Row(
                children: [
                  Expanded(child: quantity),
                  const SizedBox(width: AppTokens.innerGap),
                  SizedBox(width: AppTokens.compactFieldWidth, child: price),
                  if (amount != null) ...[
                    const SizedBox(width: AppTokens.innerGap),
                    SizedBox(width: AppTokens.lineAmountWidth, child: amount),
                  ],
                ],
              ),
            if (!sale && lastCost != null)
              Text(
                R.lastCost(lastCost!),
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        );
      },
    ),
  );
}

class StickyTotalBar extends StickySummaryBar {
  const StickyTotalBar({
    super.key,
    required super.total,
    required super.onReview,
    required super.reviewLabel,
    super.helper,
  });
}

class ConfirmSheet extends StatelessWidget {
  const ConfirmSheet({
    super.key,
    required this.title,
    required this.children,
    required this.actions,
  });
  final String title;
  final List<Widget> children, actions;
  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * AppTokens.sheetFraction,
      ),
      child: SingleChildScrollView(
        padding: EdgeInsetsDirectional.only(
          top: 20,
          start: AppTokens.gap,
          end: AppTokens.gap,
          bottom: AppTokens.gap + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: AppTokens.compactGap),
            ...children,
            const SizedBox(height: AppTokens.gap),
            ...actions,
          ],
        ),
      ),
    ),
  );
}

class DateGroupHeader extends StatelessWidget {
  const DateGroupHeader(this.label, {super.key});
  final String label;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsetsDirectional.zero,
    child: Text(label, style: Theme.of(context).textTheme.bodySmall),
  );
}

class InfoStrip extends StatelessWidget {
  const InfoStrip(this.message, {super.key, required this.onTap});
  final String message;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppTokens.touch),
      child: Padding(
        padding: const EdgeInsetsDirectional.all(AppTokens.innerGap),
        child: Text(message, style: Theme.of(context).textTheme.bodySmall),
      ),
    ),
  );
}

class ActivityTile extends StatelessWidget {
  const ActivityTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.amount,
    required this.icon,
    required this.onTap,
    this.cancelled = false,
    this.type,
    this.last = false,
  });
  final String title, subtitle;
  final int? amount;
  final IconData icon;
  final VoidCallback onTap;
  final bool cancelled;
  final String? type;
  final bool last;
  @override
  Widget build(BuildContext context) {
    if (type case final recordType?) {
      return ActivityRow(
        type: recordType,
        title: title,
        subtitle: subtitle,
        icon: icon,
        amount: amount,
        onTap: onTap,
        cancelled: cancelled,
        last: last,
      );
    }
    final large =
        MediaQuery.textScalerOf(context).scale(1) >
        AppTokens.largeTextThreshold;
    final leading = Container(
      width: AppTokens.iconCircle,
      height: AppTokens.iconCircle,
      decoration: BoxDecoration(
        color: context.khata.info,
        shape: BoxShape.circle,
      ),
      child: Icon(icon),
    );
    final description = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: AppTokens.innerGap,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleSmall),
            if (cancelled)
              Text(R.cancelled, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
        Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
    final value = amount == null
        ? null
        : AmountText(
            amount!,
            signed: true,
            color: amount! > 0 ? context.khata.green : context.khata.ink,
          );
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppTokens.rowHeight),
            child: Padding(
              padding: const EdgeInsetsDirectional.symmetric(
                vertical: AppTokens.innerGap,
              ),
              child: large
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            leading,
                            const SizedBox(width: AppTokens.innerGap),
                            Expanded(child: description),
                          ],
                        ),
                        if (value != null)
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: value,
                          ),
                      ],
                    )
                  : Row(
                      children: [
                        leading,
                        const SizedBox(width: AppTokens.innerGap),
                        Expanded(child: description),
                        if (value != null) ...[
                          const SizedBox(width: AppTokens.innerGap),
                          ConstrainedBox(
                            constraints: const BoxConstraints(
                              maxWidth: AppTokens.activityAmountWidth,
                            ),
                            child: value,
                          ),
                        ],
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class LoadingSkeleton extends StatelessWidget {
  const LoadingSkeleton({super.key});
  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsetsDirectional.all(AppTokens.gap),
    children: [
      for (var i = 0; i < 5; i++)
        Padding(
          padding: const EdgeInsetsDirectional.only(
            bottom: AppTokens.compactGap,
          ),
          child: Container(
            height: i == 0 ? AppTokens.primaryHeight * 3 : AppTokens.rowHeight,
            decoration: BoxDecoration(
              color: context.khata.border,
              borderRadius: BorderRadius.circular(AppTokens.radius),
            ),
          ),
        ),
    ],
  );
}

/// English ICU plural results. Source messages live in lib/l10n/app_en.arb.
abstract final class RedesignStrings {
  static String pieces(int count) => R.pieces(count);
  static String items(int count) => R.items(count);
  static String stockError(int count) => R.stockError(R.pieces(count));
}

int editableMoney(String text) => parseMoney(text.replaceAll(',', ''));
