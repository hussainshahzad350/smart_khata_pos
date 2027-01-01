import 'package:flutter/material.dart';
import '../../../core/finance.dart';
import '../tokens.dart';

/// Integer-paisa formatting that stays on one line and scales down to fit.
class AmountText extends StatelessWidget {
  const AmountText(
    this.amount, {
    super.key,
    this.size = AppTokens.listAmount,
    this.color,
    this.signed = false,
    this.textAlign = TextAlign.end,
    this.currency = 'PKR',
    this.decoration,
    this.numberStyle,
    this.rowCurrency = false,
    this.wholeRupees = false,
  });
  final int amount;
  final double size;
  final Color? color;
  final bool signed;
  final TextAlign textAlign;
  final String currency;
  final TextDecoration? decoration;
  final TextStyle? numberStyle;
  final bool rowCurrency, wholeRupees;
  @override
  Widget build(BuildContext context) {
    final value = wholeRupees ? roundedRupees(amount) : amount;
    final sign = value < 0
        ? '\u2212'
        : signed && value > 0
        ? '+'
        : '';
    final number = money(value).replaceFirst('PKR ', '').replaceFirst('-', '');
    final style =
        (numberStyle ??
                TextStyle(
                  fontSize: size,
                  fontWeight: size >= AppTokens.heroAmount
                      ? AppTokens.weightBold
                      : AppTokens.weightMedium,
                ))
            .copyWith(
              decoration: decoration,
              color: color ?? context.khata.ink,
              fontFeatures: const [FontFeature.tabularFigures()],
            );
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: textAlign == TextAlign.center
          ? Alignment.center
          : textAlign == TextAlign.start || textAlign == TextAlign.left
          ? AlignmentDirectional.centerStart
          : AlignmentDirectional.centerEnd,
      child: Text.rich(
        TextSpan(
          children: [
            if (currency.isNotEmpty) ...[
              TextSpan(
                text: numberStyle == null || rowCurrency
                    ? '$currency '
                    : currency,
                style: TextStyle(
                  fontSize: numberStyle == null
                      ? AppTokens.caption
                      : rowCurrency
                      ? VisualTokens.micro.fontSize
                      : style.fontSize! * VisualTokens.currencyFraction,
                ),
              ),
              if (numberStyle != null && !rowCurrency)
                const WidgetSpan(
                  child: SizedBox(width: VisualTokens.currencyGap),
                ),
            ],
            if (sign.isNotEmpty) TextSpan(text: sign),
            TextSpan(text: number),
          ],
        ),
        style: style,
        textAlign: textAlign,
        softWrap: false,
        maxLines: 1,
        semanticsLabel:
            '${value < 0
                ? 'minus '
                : signed && value > 0
                ? 'plus '
                : ''}${currency.isNotEmpty ? '$currency ' : ''}$number',
      ),
    );
  }
}

/// Rounds a presentation value to the nearest whole rupee.
int roundedRupees(int paisa) {
  final n = BigInt.from(paisa).abs();
  return checkedSigned(
    ((n + BigInt.from(50)) ~/ BigInt.from(100)) *
        BigInt.from(100) *
        BigInt.from(paisa < 0 ? -1 : 1),
  );
}

/// Display-only quantity and unit price without repeating the PKR prefix.
class UnitPriceText extends StatelessWidget {
  const UnitPriceText({super.key, required this.quantity, required this.price});
  final int quantity, price;

  @override
  Widget build(BuildContext context) {
    final number = money(price).replaceFirst('PKR ', '');
    return Text(
      '$quantity × $number',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
        color: context.khata.grey,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

/// A label and amount, aligned to the right edge and stacked for enlarged text.
class MoneyRow extends StatelessWidget {
  const MoneyRow({
    super.key,
    required this.label,
    required this.amount,
    this.size = AppTokens.listAmount,
    this.signed = false,
    this.color,
    this.numberStyle,
    this.rowCurrency = false,
    this.wholeRupees = false,
  });
  final String label;
  final int amount;
  final double size;
  final bool signed;
  final Color? color;
  final TextStyle? numberStyle;
  final bool rowCurrency;
  final bool wholeRupees;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final value = AmountText(
        amount,
        size: size,
        signed: signed,
        color: color,
        numberStyle: numberStyle,
        rowCurrency: rowCurrency,
        wholeRupees: wholeRupees,
        textAlign: TextAlign.end,
      );
      return Padding(
        padding: const EdgeInsetsDirectional.symmetric(vertical: 4),
        child:
            MediaQuery.textScalerOf(context).scale(1) > 1.3 ||
                bounds.maxWidth < 280
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [Text(label), value],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: Text(label)),
                  const SizedBox(width: AppTokens.innerGap),
                  Expanded(flex: 2, child: value),
                ],
              ),
      );
    },
  );
}

/// Receipt amounts share the app's PKR currency and typography.
class MoneyText extends AmountText {
  const MoneyText(
    super.amount, {
    super.key,
    super.size = AppTokens.heroAmount,
    super.color,
    super.signed,
  }) : super(currency: 'PKR');
}
