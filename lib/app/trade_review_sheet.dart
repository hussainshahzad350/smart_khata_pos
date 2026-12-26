import '../l10n/redesign_strings.dart';
import 'package:flutter/material.dart';
import '../data/trade.dart';
import 'design.dart';
import 'redesign_models.dart';
import 'redesign_widgets.dart';

class TradeReviewSheet extends StatefulWidget {
  const TradeReviewSheet({
    super.key,
    required this.sale,
    required this.total,
    required this.items,
    required this.onConfirm,
    this.freight = 0,
  });
  final bool sale;
  final int total, freight;
  final List<ReceiptLine> items;
  final Future<String> Function(bool acknowledged) onConfirm;
  @override
  State<TradeReviewSheet> createState() => _TradeReviewSheetState();
}

class _TradeReviewSheetState extends State<TradeReviewSheet> {
  bool busy = false, warning = false, acknowledged = false;
  String? error, guard;
  Future<void> confirm({bool continueAnyway = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
      guard = null;
      acknowledged = acknowledged || continueAnyway;
    });
    try {
      final id = await widget.onConfirm(acknowledged);
      if (mounted) Navigator.pop(context, id);
    } on SalePriceWarning {
      if (mounted) setState(() => warning = true);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = widget.sale ? R.saleError : R.purchaseError;
          guard =
              e is StateError && e.message.toString().startsWith('Not enough')
              ? e.message.toString()
              : null;
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: ConfirmSheet(
      title: widget.sale ? R.confirmSale : R.confirmPurchase,
      actions: [
        if (warning)
          FilledButton(
            onPressed: busy ? null : () => confirm(continueAnyway: true),
            child: const Text(R.continueAnyway),
          )
        else
          FilledButton(
            onPressed: busy ? null : confirm,
            child: Text(
              busy
                  ? R.saving
                  : error != null
                  ? R.retry
                  : widget.sale
                  ? R.confirmSale
                  : R.confirmPurchase,
            ),
          ),
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text(R.backToEdit),
        ),
      ],
      children: [
        for (final item in widget.items) TradeReviewItem(item: item),
        if (!widget.sale && widget.freight > 0)
          MoneyRow(
            label: R.freightLabel,
            amount: widget.freight,
            numberStyle: VisualTokens.numRow,
            rowCurrency: true,
          ),
        const Divider(height: AppTokens.compactGap),
        MoneyRow(
          label: widget.sale ? R.collect : R.pay,
          amount: widget.total,
          numberStyle: VisualTokens.numRow.copyWith(
            fontWeight: AppTokens.weightBold,
          ),
          rowCurrency: true,
        ),
        if (warning) InfoBanner(R.belowCost, warning: true),
        if (error != null) InfoBanner(error!, error: true),
        if (guard != null) InfoBanner(guard!, error: true),
      ],
    ),
  );
}

/// Keeps the quantity beside the name and the amount on the same item row.
class TradeReviewItem extends StatelessWidget {
  const TradeReviewItem({super.key, required this.item});
  final ReceiptLine item;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 3,
          child: Text(
            '${item.name}\u00a0×\u00a0${item.quantity}',
            semanticsLabel: '${item.name} × ${item.quantity}',
            style: const TextStyle(fontWeight: AppTokens.weightMedium),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: AppTokens.innerGap),
        Expanded(
          flex: 2,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.topEnd,
            child: AmountText(
              item.amount,
              numberStyle: VisualTokens.numRow,
              rowCurrency: true,
            ),
          ),
        ),
      ],
    ),
  );
}
