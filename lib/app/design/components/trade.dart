import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../tokens.dart';
import 'money.dart';

class StockTag extends StatelessWidget {
  const StockTag(this.label, {super.key});
  final String label;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
    decoration: BoxDecoration(
      color: context.khata.canvas,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      label.toUpperCase(),
      maxLines: 1,
      style: VisualTokens.micro.copyWith(color: context.khata.grey, height: 1),
    ),
  );
}

class TradeLineLayout extends StatelessWidget {
  const TradeLineLayout({
    super.key,
    required this.name,
    required this.stock,
    required this.quantity,
    required this.price,
    required this.amount,
    required this.remove,
    this.helper,
    this.error,
  });
  final String name, stock;
  final Widget quantity, price, remove;
  final int? amount;
  final String? helper, error;

  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    final total = SizedBox(
      width: 64,
      child: amount == null
          ? null
          : AmountText(
              amount!,
              numberStyle: VisualTokens.numRow,
              rowCurrency: true,
            ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 36,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VisualTokens.title15.copyWith(color: p.ink),
                  ),
                ),
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width / 3,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerEnd,
                    child: StockTag(stock),
                  ),
                ),
                Transform.translate(offset: const Offset(14, 0), child: remove),
              ],
            ),
          ),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, bounds) {
              final scaler = MediaQuery.textScalerOf(context);
              final available = bounds.maxWidth - 112 - 64 - 12 - 12;
              final reflow =
                  available < 88 ||
                  (scaler.scale(1) > AppTokens.largeTextThreshold &&
                      available < scaler.scale(15) * VisualTokens.priceDigits);
              return reflow
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [quantity, total],
                        ),
                        const SizedBox(height: 8),
                        price,
                      ],
                    )
                  : Row(
                      children: [
                        quantity,
                        const SizedBox(width: 12),
                        Expanded(child: price),
                        const SizedBox(width: 12),
                        total,
                      ],
                    );
            },
          ),
          if (helper != null || error != null) ...[
            const SizedBox(height: 6),
            if (helper != null)
              Text(helper!, style: TextStyle(fontSize: 12, color: p.grey)),
            if (error != null)
              Text(error!, style: TextStyle(fontSize: 12, color: p.error)),
          ],
        ],
      ),
    );
  }
}

class TradePriceField extends StatelessWidget {
  const TradePriceField({
    super.key,
    required this.controller,
    required this.enabled,
    required this.onChanged,
    required this.label,
    required this.formatter,
  });
  final TextEditingController controller;
  final bool enabled;
  final ValueChanged<String> onChanged;
  final String label;
  final TextInputFormatter formatter;

  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: p.canvas,
        border: Border.all(color: p.border),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Text(
            'PKR',
            style: VisualTokens.micro.copyWith(fontSize: 10, color: p.grey),
          ),
          const SizedBox(width: VisualTokens.currencyGap),
          Expanded(
            child: Semantics(
              label: label,
              child: TextField(
                controller: controller,
                enabled: enabled,
                onChanged: onChanged,
                inputFormatters: [formatter],
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textAlign: TextAlign.end,
                textAlignVertical: TextAlignVertical.center,
                style: VisualTokens.numStat,
                decoration: null,
                scrollPadding: EdgeInsets.zero,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
