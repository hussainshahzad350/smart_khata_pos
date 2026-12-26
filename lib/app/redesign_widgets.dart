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
    this.compact = false,
  });
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final bool enabled, compact;
  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, value, _) {
          final clear = value.text.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.close, size: 20),
                  tooltip: 'Clear search',
                  constraints: const BoxConstraints.tightFor(
                    width: AppTokens.touch,
                    height: AppTokens.touch,
                  ),
                  onPressed: enabled
                      ? () {
                          controller.clear();
                          onChanged('');
                        }
                      : null,
                )
              : null;
          return TextField(
            controller: controller,
            enabled: enabled,
            onChanged: onChanged,
            decoration: compact
                ? InputDecoration(
                    hintText: R.searchProducts,
                    filled: true,
                    fillColor: context.khata.surface,
                    hintStyle: VisualTokens.title15.copyWith(
                      color: context.khata.grey,
                      fontWeight: AppTokens.weightRegular,
                    ),
                    constraints: const BoxConstraints(
                      minHeight: AppTokens.touch,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    prefixIcon: const Icon(Icons.search, size: 20),
                    prefixIconConstraints: const BoxConstraints(
                      minWidth: VisualTokens.searchLeading,
                    ),
                    suffixIcon: clear,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  )
                : InputDecoration(
                    labelText: R.searchProducts,
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: clear,
                  ),
          );
        },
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
    this.compact = false,
    this.added = false,
  });
  final String name;
  final int price, stock;
  final bool disabled, low, compact, added;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final blocked = disabled || added;
    if (compact) {
      final p = context.khata;
      return InkWell(
        onTap: blocked ? null : onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 16,
              vertical: added ? 8 : 0,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: VisualTokens.title15.copyWith(
                          color: disabled ? p.grey : p.ink,
                        ),
                      ),
                      if (added)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: StockTag(
                                  disabled ? R.outOfStock : R.inStock(stock),
                                ),
                              ),
                              const StatusChip(
                                label: 'In cart',
                                icon: Icons.check_circle_outline,
                                tone: StatusTone.positive,
                              ),
                            ],
                          ),
                        )
                      else
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: StockTag(
                            disabled ? R.outOfStock : R.inStock(stock),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: 64,
                    maxWidth: AppTokens.activityAmountWidth,
                  ),
                  child: AmountText(
                    price,
                    numberStyle: VisualTokens.numRow,
                    rowCurrency: true,
                    color: disabled ? p.grey : p.ink,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final large =
        MediaQuery.textScalerOf(context).scale(1) >
        AppTokens.largeTextThreshold;
    final stockText = Text(
      '${disabled ? R.outOfStock : R.inStock(stock)}${low ? R.stockSuffix : ''}',
    );
    final statusBadge = added
        ? const Padding(
            padding: EdgeInsets.only(top: 4),
            child: StatusChip(
              label: 'In cart',
              icon: Icons.check_circle_outline,
              tone: StatusTone.positive,
            ),
          )
        : null;
    final amount = AmountText(
      price,
      size: AppTokens.body,
      textAlign: large ? TextAlign.start : TextAlign.end,
    );
    return ListTile(
      enabled: !blocked,
      onTap: blocked ? null : onTap,
      title: Text(name),
      subtitle: large || statusBadge != null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [stockText, ?statusBadge, if (large) amount],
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
    this.compact = false,
  });
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final ValueChanged<int> onStep;
  final bool enabled, atLimit, compact;
  final String? error;
  @override
  Widget build(BuildContext context) {
    if (compact) {
      final p = context.khata;
      Widget step(int delta, String tooltip, IconData icon, bool active) =>
          IconButton(
            constraints: const BoxConstraints.tightFor(
              width: AppTokens.touch,
              height: AppTokens.touch,
            ),
            padding: EdgeInsets.zero,
            iconSize: 18,
            tooltip: tooltip,
            color: p.violet,
            disabledColor: p.disabledControl,
            onPressed: active ? () => onStep(delta) : null,
            icon: Icon(icon),
          );
      return SizedBox(
        width: 112,
        height: 40,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: 112,
              height: 40,
              decoration: BoxDecoration(
                border: Border.all(color: p.border),
                borderRadius: BorderRadius.circular(10),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 36),
              alignment: Alignment.center,
              child: Semantics(
                label: R.quantityShort,
                child: TextField(
                  controller: controller,
                  enabled: enabled,
                  onChanged: onChanged,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  textAlign: TextAlign.center,
                  textAlignVertical: TextAlignVertical.center,
                  style: VisualTokens.numRow.copyWith(
                    fontSize: compactQuantityFontSize(context, controller.text),
                    height: 1,
                  ),
                  decoration: null,
                ),
              ),
            ),
            PositionedDirectional(
              start: (36 - AppTokens.touch) / 2,
              top: (40 - AppTokens.touch) / 2,
              width: AppTokens.touch,
              height: AppTokens.touch,
              child: step(-1, R.decreaseQuantity, Icons.remove, enabled),
            ),
            PositionedDirectional(
              end: (36 - AppTokens.touch) / 2,
              top: (40 - AppTokens.touch) / 2,
              width: AppTokens.touch,
              height: AppTokens.touch,
              child: step(
                1,
                R.increaseQuantity,
                Icons.add,
                enabled && !atLimit,
              ),
            ),
          ],
        ),
      );
    }
    return Row(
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
}

double compactQuantityFontSize(BuildContext context, String text) {
  const size = 15.0;
  final scaler = MediaQuery.textScalerOf(context);
  final painter = TextPainter(
    text: TextSpan(text: text, style: VisualTokens.numRow),
    textScaler: scaler,
    textDirection: Directionality.of(context),
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  const available = VisualTokens.stepperValueWidth;
  return width <= available ? size : size * available / width;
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
    this.compact = false,
  });
  final String name;
  final int stock;
  final int? total;
  final bool sale;
  final Widget quantity, price;
  final VoidCallback? onRemove;
  final String? lastCost;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    if (compact) {
      return TradeLineLayout(
        name: name,
        stock: R.inStock(stock),
        quantity: quantity,
        price: price,
        amount: total,
        helper: !sale && lastCost != null ? R.lastCost(lastCost!) : null,
        error: quantity is QuantityStepper
            ? (quantity as QuantityStepper).error
            : null,
        remove: IconButton(
          constraints: const BoxConstraints.tightFor(
            width: AppTokens.touch,
            height: AppTokens.touch,
          ),
          padding: EdgeInsets.zero,
          iconSize: 20,
          color: context.khata.grey,
          tooltip: R.remove(name),
          onPressed: onRemove,
          icon: const Icon(Icons.delete_outline),
        ),
      );
    }
    return SectionCard(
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
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: amount,
                  ),
              ] else
                Row(
                  children: [
                    Expanded(child: quantity),
                    const SizedBox(width: AppTokens.innerGap),
                    SizedBox(width: AppTokens.compactFieldWidth, child: price),
                    if (amount != null) ...[
                      const SizedBox(width: AppTokens.innerGap),
                      ConstrainedBox(
                        constraints: const BoxConstraints(
                          minWidth: AppTokens.lineAmountWidth,
                          maxWidth: AppTokens.activityAmountWidth,
                        ),
                        child: amount,
                      ),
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
}

class StickyTotalBar extends StickySummaryBar {
  const StickyTotalBar({
    super.key,
    required super.total,
    required super.onReview,
    required super.reviewLabel,
    super.helper,
    super.compact,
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
