import '../core/finance.dart';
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
    this.itemProfits = const {},
    this.showProfit = true,
    this.accountName,
    this.paidPaisa,
  });
  final bool sale;
  final int total, freight;
  final List<ReceiptLine> items;
  final Future<String> Function(bool acknowledged) onConfirm;
  final Map<int, ImeiLineProfitSummary> itemProfits;
  final bool showProfit;
  final String? accountName;
  final int? paidPaisa;
  @override
  State<TradeReviewSheet> createState() => _TradeReviewSheetState();
}

class _TradeReviewSheetState extends State<TradeReviewSheet> {
  bool busy = false, warning = false, acknowledged = false;
  String? error;
  Future<void> confirm({bool continueAnyway = false}) async {
    if (busy) return;
    final sendAck = acknowledged || continueAnyway;
    setState(() {
      busy = true;
      warning = false;
      error = null;
      acknowledged = sendAck;
    });
    try {
      final id = await widget.onConfirm(sendAck);
      if (mounted) Navigator.pop(context, id);
    } on SalePriceWarning {
      if (mounted) {
        setState(() {
          warning = true;
          acknowledged = false;
        });
      }
    } on ImeiLuhnWarning {
      if (mounted) {
        setState(() {
          warning = false;
          error = R.imeiInvalidUsedWarning;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          warning = false;
          error =
              extractCleanLedgerError(e) ??
              (widget.sale ? R.saleError : R.purchaseError);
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
        if (warning && !busy)
          FilledButton(
            onPressed: () => confirm(continueAnyway: true),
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
        for (var i = 0; i < widget.items.length; i++)
          TradeReviewItem(
            item: widget.items[i],
            profitSummary: widget.sale ? widget.itemProfits[i] : null,
            showProfit: widget.showProfit,
          ),
        if (!widget.sale && widget.freight > 0)
          MoneyRow(
            label: R.freightLabel,
            amount: widget.freight,
            numberStyle: VisualTokens.numRow,
            rowCurrency: true,
          ),
        const Divider(height: AppTokens.compactGap),
        if (widget.accountName == null ||
            (widget.paidPaisa ?? widget.total) != widget.total)
          MoneyRow(
            label: widget.sale ? R.collect : R.pay,
            amount: widget.total,
            numberStyle: VisualTokens.numRow.copyWith(
              fontWeight: AppTokens.weightBold,
            ),
            rowCurrency: true,
          ),
        if (widget.accountName != null) ...[
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Expanded(flex: 3, child: Text('Account')),
                const SizedBox(width: AppTokens.innerGap),
                Expanded(
                  flex: 2,
                  child: Text(
                    widget.accountName!,
                    textAlign: TextAlign.end,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: AppTokens.weightMedium),
                  ),
                ),
              ],
            ),
          ),
          MoneyRow(
            label: 'Paid now',
            amount: widget.paidPaisa ?? widget.total,
            numberStyle: VisualTokens.numRow,
            rowCurrency: true,
          ),
          MoneyRow(
            label: 'On account',
            amount: widget.total - (widget.paidPaisa ?? widget.total),
            numberStyle: VisualTokens.numRow,
            rowCurrency: true,
          ),
        ],
        if (warning) const InfoBanner(R.belowCost, warning: true),
        if (error != null) InfoBanner(error!, error: true),
      ],
    ),
  );
}

/// Keeps the quantity beside the name and the amount on the same item row.
class TradeReviewItem extends StatelessWidget {
  const TradeReviewItem({
    super.key,
    required this.item,
    this.profitSummary,
    this.showProfit = true,
  });
  final ReceiptLine item;
  final ImeiLineProfitSummary? profitSummary;
  final bool showProfit;

  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    final row = Row(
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
    );
    if (item.imeiUnits.isEmpty && profitSummary == null) {
      return Padding(
        padding: const EdgeInsetsDirectional.symmetric(vertical: 4),
        child: row,
      );
    }
    final imeiTextStyle = TextStyle(
      fontSize: AppTokens.caption,
      color: p.grey,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final imeiWidgets = [
      for (final u in item.imeiUnits)
        Padding(
          padding: const EdgeInsetsDirectional.only(top: 2),
          child: Text(
            'IMEI: ${u.imei1}'
            '${u.imei2 != null ? ' · IMEI 2: ${u.imei2}' : ''}'
            '${u.usedPtaLabel != null ? ' · ${u.usedPtaLabel}' : ''}',
            style: imeiTextStyle,
          ),
        ),
    ];
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          row,
          if (imeiWidgets.isNotEmpty)
            item.imeiUnits.length > 5
                ? ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 120),
                    child: ListView(
                      shrinkWrap: true,
                      padding: EdgeInsetsDirectional.zero,
                      children: imeiWidgets,
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: imeiWidgets,
                  ),
          if (profitSummary case final summary?) ...[
            const SizedBox(height: 2),
            Text(
              showProfit
                  ? '${R.saleCostLabel} ${money(summary.totalCostPaisa)} · ${R.saleProfitLabel} ${summary.profitPaisa >= 0 ? '+' : ''}${money(summary.profitPaisa)}'
                  : '${R.saleCostLabel} ${R.hiddenProfit} · ${R.saleProfitLabel} ${R.hiddenProfit}',
              style: TextStyle(
                fontSize: AppTokens.caption,
                color: !showProfit
                    ? p.grey
                    : summary.profitPaisa > 0
                    ? p.green
                    : summary.profitPaisa < 0
                    ? p.error
                    : p.grey,
                fontWeight: AppTokens.weightMedium,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
