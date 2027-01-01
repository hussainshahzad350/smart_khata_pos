import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../tokens.dart';
import 'money.dart';

class StockTag extends StatelessWidget {
  const StockTag(this.label, {super.key});
  final String label;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsetsDirectional.symmetric(vertical: 4, horizontal: 8),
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
    Widget totalBox(double maxWidth) => ConstrainedBox(
      constraints: BoxConstraints(minWidth: 64, maxWidth: maxWidth),
      child: amount == null
          ? null
          : AmountText(
              amount!,
              currency: '',
              numberStyle: VisualTokens.numRow,
              rowCurrency: true,
            ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 2, 0),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 36),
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
                remove,
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LayoutBuilder(
                builder: (context, bounds) {
                  final scaler = MediaQuery.textScalerOf(context);
                  final available = bounds.maxWidth - 112 - 64 - 12 - 12;
                  final reflow =
                      available < 88 ||
                      (scaler.scale(1) > AppTokens.largeTextThreshold &&
                          available <
                              scaler.scale(15) * VisualTokens.priceDigits);
                  final inlineTotalMax = (bounds.maxWidth - 112 - 24 - 88)
                      .clamp(64.0, AppTokens.activityAmountWidth);
                  return reflow
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                quantity,
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Align(
                                    alignment: AlignmentDirectional.centerEnd,
                                    child: totalBox(
                                      AppTokens.activityAmountWidth,
                                    ),
                                  ),
                                ),
                              ],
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
                            totalBox(inlineTotalMax),
                          ],
                        );
                },
              ),
              if (helper != null || error != null) ...[
                const SizedBox(height: 6),
                if (helper != null)
                  Text(
                    helper!,
                    style: TextStyle(
                      fontSize: AppTokens.caption,
                      color: p.grey,
                    ),
                  ),
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(
                      fontSize: AppTokens.caption,
                      color: p.error,
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class TradePriceField extends StatefulWidget {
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
  State<TradePriceField> createState() => _TradePriceFieldState();
}

class _TradePriceFieldState extends State<TradePriceField> {
  final _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChange);
  }

  void _onFocusChange() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _focusNode
      ..removeListener(_onFocusChange)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    final focused = widget.enabled && _focusNode.hasFocus;
    return Container(
      constraints: const BoxConstraints(minHeight: AppTokens.touch),
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: widget.enabled ? p.canvas : p.bandFill,
        border: Border.all(
          color: focused
              ? p.violet
              : widget.enabled
              ? p.border
              : p.divider,
          width: focused ? 2 : 1,
        ),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Text(
            'PKR',
            style: VisualTokens.micro.copyWith(
              fontSize: VisualTokens.pricePrefixSize,
              color: widget.enabled ? p.grey : p.disabledControl,
            ),
          ),
          const SizedBox(width: VisualTokens.currencyGap),
          Expanded(
            child: Semantics(
              label: widget.label,
              child: TextField(
                focusNode: _focusNode,
                controller: widget.controller,
                enabled: widget.enabled,
                onChanged: widget.onChanged,
                inputFormatters: [widget.formatter],
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textAlign: TextAlign.end,
                textAlignVertical: TextAlignVertical.center,
                style: VisualTokens.numStat.copyWith(
                  color: widget.enabled ? p.ink : p.disabledControl,
                ),
                decoration: null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
