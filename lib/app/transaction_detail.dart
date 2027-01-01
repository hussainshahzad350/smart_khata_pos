import '../core/display_dates.dart';
import '../core/finance.dart';
import '../l10n/redesign_strings.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../data/shop_database.dart';
import '../data/trade.dart';
import 'customer_receipt.dart';
import 'design.dart';
import 'home_redesign.dart' show profitVisibilityProvider;
import 'ledger_events.dart';
import 'redesign_models.dart';
import 'redesign_providers.dart';
import 'redesign_widgets.dart';

/// Standard return reason dropdown options for [ReturnOrReverseSheet].
const kReturnReasonOptions = [
  'Defective / faulty',
  'Wrong item',
  'Changed mind',
  'Mistake / typo',
  'Other',
];

class TransactionDetailScreen extends StatelessWidget {
  const TransactionDetailScreen({
    super.key,
    required this.db,
    required this.id,
  });
  final ShopDatabase db;
  final String id;
  @override
  Widget build(BuildContext context) => ProviderScope(
    child: _TransactionDetail(db: db, id: id),
  );
}

class _TransactionDetail extends ConsumerWidget {
  const _TransactionDetail({required this.db, required this.id});
  final ShopDatabase db;
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = (db: db, id: id);
    final profitVisible = ref.watch(profitVisibilityProvider);
    void open(String other) => Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => TransactionDetailScreen(db: db, id: other),
      ),
    );
    Future<void> cancel(TransactionDetail detail) async {
      final saved = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        isDismissible: false,
        enableDrag: false,
        builder: (_) => ProviderScope(
          child: CancelEntrySheet(db: db, detail: detail),
        ),
      );
      if (saved == true && context.mounted) {
        ref.invalidate(transactionDetailProvider(key));
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text(R.entryCancelled)));
      }
    }

    Future<void> openReturnOrReverse(TransactionDetail detail) async {
      final saved = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        isDismissible: false,
        enableDrag: false,
        builder: (_) => ProviderScope(
          child: ReturnOrReverseSheet(db: db, detail: detail),
        ),
      );
      if (saved == true && context.mounted) {
        ref.invalidate(transactionDetailProvider(key));
        final isReturn = detail.type == 'SALE' || detail.type == 'PURCHASE';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(isReturn ? R.returnSaved : R.entryReversed)),
        );
      }
    }

    return KhataScaffold(
      title: R.detailTitle,
      body: ref
          .watch(transactionDetailProvider(key))
          .when(
            loading: () => const LoadingSkeleton(),
            error: (_, _) => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(R.entryError),
                  TextButton(
                    onPressed: () =>
                        ref.invalidate(transactionDetailProvider(key)),
                    child: const Text(R.retry),
                  ),
                ],
              ),
            ),
            data: (d) {
              final p = context.khata;
              final large =
                  MediaQuery.textScalerOf(context).scale(1) >
                  AppTokens.largeTextThreshold;
              final isReturnType =
                  d.type == 'SALE_RETURN' || d.type == 'PURCHASE_RETURN';
              final isPricedLineType =
                  d.type == 'SALE' || d.type == 'PURCHASE' || isReturnType;
              final showTotal =
                  !d.stockOnly && d.type != 'STOCK_LOSS' && d.type != 'OPENING';
              final showFreight = d.type == 'PURCHASE' && d.freight > 0;
              final hasBody = d.items.isNotEmpty || showTotal;
              final hasRef = d.reference?.isNotEmpty == true;
              final hasReason = d.reason?.trim().isNotEmpty == true;
              final hasNote =
                  d.note?.trim().isNotEmpty == true &&
                  (!hasReason || d.note!.trim() != d.reason!.trim());
              final hasLinkedOriginal = d.linkedOriginalId != null;
              final hasLinkedReturns = d.linkedReturns.isNotEmpty;
              final showReturnOrReverse = d.canReturn || d.canReverse;
              final showBlockedBanner =
                  d.canReverse && d.reverseBlockedReason != null;
              final showOnlyLatest =
                  !d.canCancel &&
                  !d.canReverse &&
                  !d.canReturn &&
                  !d.cancelled &&
                  !d.hasActiveLinkedReturns &&
                  d.originalId == null &&
                  d.type != 'OPENING' &&
                  d.latestId != null;
              final hasMeta = hasRef || hasNote || hasReason;
              final hasLinks =
                  d.reversalId != null ||
                  d.originalId != null ||
                  hasLinkedOriginal ||
                  hasLinkedReturns ||
                  showOnlyLatest;
              final hasExtra = hasMeta || hasLinks;
              final statusChip = d.cancelled
                  ? const StatusChip(
                      label: R.cancelled,
                      icon: Icons.cancel_outlined,
                      tone: StatusTone.error,
                    )
                  : d.returnStatus == ReceiptReturnStatus.full
                  ? const StatusChip(
                      label: R.returned,
                      icon: Icons.assignment_return_outlined,
                      tone: StatusTone.error,
                    )
                  : d.returnStatus == ReceiptReturnStatus.partial
                  ? const StatusChip(
                      label: R.partiallyReturned,
                      icon: Icons.assignment_return_outlined,
                      tone: StatusTone.caution,
                    )
                  : const StatusChip(
                      label: R.posted,
                      icon: Icons.check_circle_outline,
                      tone: StatusTone.positive,
                    );
              final headerTitle = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${d.title} ${d.number}',
                    style: VisualTokens.tradeTitle.copyWith(color: p.ink),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${readableDate(d.day)} · ${d.time}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              );
              final hasActions =
                  d.type == 'SALE' ||
                  showBlockedBanner ||
                  showReturnOrReverse ||
                  d.canCancel;
              final actionWidgets = <Widget>[
                if (d.type == 'SALE')
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, AppTokens.touch),
                    ),
                    onPressed: () => Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                        builder: (_) =>
                            ReceiptScreen(db: db, transactionId: id),
                      ),
                    ),
                    child: const Text(R.viewReceipt),
                  ),
                if (showBlockedBanner)
                  InfoBanner(d.reverseBlockedReason!, error: true),
                if (showReturnOrReverse)
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, AppTokens.touch),
                    ),
                    onPressed: () => openReturnOrReverse(d),
                    child: Text(d.canReturn ? R.returnItems : 'Reverse entry'),
                  ),
                if (d.canCancel)
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: p.error,
                      minimumSize: const Size(0, AppTokens.touch),
                    ),
                    onPressed: () => cancel(d),
                    child: const Text(R.cancelEntry),
                  ),
              ];
              final saleProfit = d.saleProfitPaisa;
              return ListView(
                padding: const EdgeInsetsDirectional.all(AppTokens.gap),
                children: [
                  SectionCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (large) ...[
                          headerTitle,
                          const SizedBox(height: AppTokens.innerGap),
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: statusChip,
                          ),
                        ] else
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: headerTitle),
                              const SizedBox(width: AppTokens.innerGap),
                              statusChip,
                            ],
                          ),
                        if (d.type == 'INVESTMENT' && d.stockOnly) ...[
                          const SizedBox(height: AppTokens.innerGap),
                          Text(
                            R.items(d.items.length),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (hasBody) ...[
                    const SizedBox(height: AppTokens.compactGap),
                    SectionCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = 0; i < d.items.length; i++) ...[
                            if (i > 0) const Divider(height: AppTokens.gap),
                            if (isPricedLineType) ...[
                              MoneyRow(
                                label: d.items[i].name,
                                amount: d.items[i].amount,
                                numberStyle: VisualTokens.numRow,
                                rowCurrency: true,
                              ),
                              UnitPriceText(
                                quantity: d.items[i].quantity,
                                price: d.items[i].unitPrice,
                              ),
                              if (d.type == 'SALE_RETURN' &&
                                  i < d.itemDispositions.length &&
                                  (d.itemDispositions[i] == 'RESTOCK' ||
                                      d.itemDispositions[i] ==
                                          'DAMAGED_LOSS')) ...[
                                const SizedBox(height: 6),
                                Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: StatusChip(
                                    label:
                                        d.itemDispositions[i] == 'DAMAGED_LOSS'
                                        ? R.damagedLoss
                                        : R.returnedToStock,
                                    icon:
                                        d.itemDispositions[i] == 'DAMAGED_LOSS'
                                        ? Icons.report_problem_outlined
                                        : Icons.inventory_2_outlined,
                                    tone:
                                        d.itemDispositions[i] == 'DAMAGED_LOSS'
                                        ? StatusTone.error
                                        : StatusTone.positive,
                                  ),
                                ),
                              ],
                            ] else
                              Text(
                                R.namedQuantity(
                                  d.items[i].name,
                                  d.items[i].quantity,
                                ),
                                style: VisualTokens.title15.copyWith(
                                  color: p.ink,
                                ),
                              ),
                            if (i < d.itemImeiUnits.length &&
                                d.itemImeiUnits[i].isNotEmpty) ...[
                              const SizedBox(height: AppTokens.fieldInset),
                              for (final u in d.itemImeiUnits[i])
                                Padding(
                                  padding: const EdgeInsetsDirectional.only(
                                    top: 2,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment:
                                            AlignmentDirectional.centerStart,
                                        child: Text(
                                          'IMEI: ${u.imei1} · ${u.conditionBadge}',
                                          softWrap: false,
                                          style: VisualTokens.numRow.copyWith(
                                            fontSize: AppTokens.caption,
                                            color: p.ink,
                                          ),
                                        ),
                                      ),
                                      if (u.imei2 != null)
                                        FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment:
                                              AlignmentDirectional.centerStart,
                                          child: Text(
                                            'IMEI 2: ${u.imei2}',
                                            softWrap: false,
                                            style: VisualTokens.numRow.copyWith(
                                              fontSize: AppTokens.caption,
                                              color: p.grey,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                            ],
                          ],
                          if (showFreight) ...[
                            if (d.items.isNotEmpty)
                              const Divider(height: AppTokens.gap),
                            MoneyRow(
                              label: R.freightLabel,
                              amount: d.freight,
                              numberStyle: VisualTokens.numRow,
                              rowCurrency: true,
                            ),
                          ],
                          if (showTotal) ...[
                            if (d.items.isNotEmpty || showFreight)
                              const Divider(height: AppTokens.gap),
                            MoneyRow(
                              label: R.total,
                              amount: d.total,
                              numberStyle: VisualTokens.numRow.copyWith(
                                fontWeight: AppTokens.weightBold,
                              ),
                              rowCurrency: true,
                            ),
                            if (d.type == 'SALE' &&
                                !d.cancelled &&
                                saleProfit != null) ...[
                              const SizedBox(height: 2),
                              if (profitVisible)
                                MoneyRow(
                                  label: R.saleProfitLabel,
                                  amount: saleProfit,
                                  signed: true,
                                  color: saleProfit > 0
                                      ? p.green
                                      : saleProfit < 0
                                      ? p.error
                                      : p.grey,
                                  numberStyle: VisualTokens.numRow,
                                  rowCurrency: true,
                                  wholeRupees: true,
                                )
                              else
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        R.saleProfitLabel,
                                        style: Theme.of(
                                          context,
                                        ).textTheme.bodySmall,
                                      ),
                                    ),
                                    Text(
                                      R.hiddenProfit,
                                      style: VisualTokens.numRow.copyWith(
                                        color: p.grey,
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                            const SizedBox(height: 4),
                            if (d.accountId != null &&
                                (d.type == 'SALE' || d.type == 'PURCHASE')) ...[
                              Text(
                                'Account: ${d.accountName ?? 'Account'}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              MoneyRow(
                                label: 'Paid now',
                                amount: d.paidPaisa,
                                numberStyle: VisualTokens.numRow,
                                rowCurrency: true,
                              ),
                              MoneyRow(
                                label: 'On account',
                                amount: d.total - d.paidPaisa,
                                numberStyle: VisualTokens.numRow,
                                rowCurrency: true,
                              ),
                            ] else if (d.accountId != null && isReturnType) ...[
                              Text(
                                'Account: ${d.accountName ?? 'Account'}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              Text(
                                d.paidPaisa > 0
                                    ? R.cashRefund
                                    : 'Adjusted account balance',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ] else
                              Text(
                                isReturnType ? R.cashRefund : R.paymentCash,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  if (hasExtra) ...[
                    const SizedBox(height: AppTokens.compactGap),
                    SectionCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (hasRef) Text(R.invoice(d.reference!)),
                          if (hasRef && hasNote)
                            const SizedBox(height: AppTokens.innerGap),
                          if (hasNote) Text(R.note(d.note!)),
                          if ((hasRef || hasNote) && hasReason)
                            const SizedBox(height: AppTokens.innerGap),
                          if (hasReason) Text(R.reasonDetail(d.reason!.trim())),
                          if (hasMeta && hasLinks)
                            const Divider(height: AppTokens.gap),
                          if (d.reversalId != null)
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: TextButton(
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(0, AppTokens.touch),
                                ),
                                onPressed: () => open(d.reversalId!),
                                child: const Text(R.viewCancellation),
                              ),
                            ),
                          if (d.originalId != null)
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: TextButton(
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(0, AppTokens.touch),
                                ),
                                onPressed: () => open(d.originalId!),
                                child: const Text(R.viewOriginal),
                              ),
                            ),
                          if (hasLinkedOriginal)
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: TextButton(
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(0, AppTokens.touch),
                                ),
                                onPressed: () => open(d.linkedOriginalId!),
                                child: Text(
                                  d.linkedOriginalNumber != null
                                      ? R.viewOriginalNumber(
                                          d.linkedOriginalNumber!,
                                        )
                                      : R.viewOriginal,
                                ),
                              ),
                            ),
                          if (hasLinkedReturns) ...[
                            if (d.reversalId != null ||
                                d.originalId != null ||
                                hasLinkedOriginal)
                              const SizedBox(height: AppTokens.innerGap),
                            Text(
                              R.linkedReturnsCount(d.linkedReturns.length),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            const SizedBox(height: 4),
                            for (
                              var i = 0;
                              i < d.linkedReturns.length;
                              i++
                            ) ...[
                              if (i > 0)
                                const Divider(height: AppTokens.innerGap),
                              _LinkedReturnRow(
                                summary: d.linkedReturns[i],
                                large: large,
                                onTap: () => open(d.linkedReturns[i].id),
                              ),
                            ],
                          ],
                          if (showOnlyLatest) ...[
                            Text(
                              R.onlyLatest(d.latestNumber!),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            const SizedBox(height: 4),
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: TextButton(
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(0, AppTokens.touch),
                                ),
                                onPressed: () => open(d.latestId!),
                                child: Text(R.goTo(d.latestNumber!)),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  if (hasActions) ...[
                    const SizedBox(height: AppTokens.compactGap),
                    for (var i = 0; i < actionWidgets.length; i++) ...[
                      if (i > 0) const SizedBox(height: AppTokens.innerGap),
                      actionWidgets[i],
                    ],
                  ],
                ],
              );
            },
          ),
    );
  }
}

class _LinkedReturnRow extends StatelessWidget {
  const _LinkedReturnRow({
    required this.summary,
    required this.large,
    required this.onTap,
  });
  final LinkedReturnSummary summary;
  final bool large;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    final label =
        '${summary.number} · ${readableDate(summary.day)}, ${summary.time}';
    final amount = AmountText(
      summary.total,
      rowCurrency: true,
      numberStyle: VisualTokens.numRow,
      color: summary.cancelled ? p.grey : p.ink,
      decoration: summary.cancelled ? TextDecoration.lineThrough : null,
      textAlign: large ? TextAlign.start : TextAlign.end,
    );
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTokens.radius),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppTokens.touch),
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(vertical: 8),
          child: large
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            label,
                            style: VisualTokens.title15.copyWith(
                              color: p.brandText,
                            ),
                          ),
                        ),
                        Icon(
                          Directionality.of(context) == TextDirection.rtl
                              ? Icons.chevron_left
                              : Icons.chevron_right,
                          color: p.grey,
                          size: 18,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Flexible(child: amount),
                        if (summary.cancelled) ...[
                          const SizedBox(width: AppTokens.innerGap),
                          const StatusChip(
                            label: R.cancelled,
                            icon: Icons.cancel_outlined,
                            tone: StatusTone.error,
                          ),
                        ],
                      ],
                    ),
                  ],
                )
              : Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            label,
                            style: VisualTokens.title15.copyWith(
                              color: p.brandText,
                            ),
                          ),
                          if (summary.cancelled)
                            Text(
                              R.cancelled,
                              style: TextStyle(
                                fontSize: AppTokens.caption,
                                color: p.error,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppTokens.innerGap),
                    ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: AppTokens.activityAmountWidth,
                      ),
                      child: amount,
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Directionality.of(context) == TextDirection.rtl
                          ? Icons.chevron_left
                          : Icons.chevron_right,
                      color: p.grey,
                      size: 18,
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class CancelEntrySheet extends ConsumerStatefulWidget {
  const CancelEntrySheet({super.key, required this.db, required this.detail});
  final ShopDatabase db;
  final TransactionDetail detail;
  @override
  ConsumerState<CancelEntrySheet> createState() => _CancelEntrySheetState();
}

class _CancelEntrySheetState extends ConsumerState<CancelEntrySheet> {
  final reason = TextEditingController();
  final operation = const Uuid().v4();
  bool busy = false;
  String? error;
  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (busy || reason.text.trim().isEmpty) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref
          .read(cancellationApplicationProvider(widget.db))
          .cancel(
            id: widget.detail.id,
            operation: operation,
            reason: reason.text,
          );
      notifyLedgerChanged();
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) setState(() => error = R.cancelError);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: ConfirmSheet(
      title: R.cancelTitle(
        widget.detail.type == 'INVESTMENT'
            ? R.investmentNoun
            : recordLabel(widget.detail.type).toLowerCase(),
      ),
      actions: [
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: context.khata.error,
            foregroundColor: context.khata.dark
                ? AppTokens.ink
                : VisualTokens.onHero,
            minimumSize: const Size(0, AppTokens.touch),
          ),
          onPressed: busy || reason.text.trim().isEmpty ? null : save,
          child: Text(busy ? R.saving : R.cancelEntry),
        ),
        const SizedBox(height: AppTokens.innerGap),
        TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size(0, AppTokens.touch),
          ),
          onPressed: busy ? null : () => Navigator.pop(context, false),
          child: const Text(R.keep),
        ),
      ],
      children: [
        TextField(
          controller: reason,
          enabled: !busy,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(labelText: R.reason),
        ),
        const SizedBox(height: AppTokens.compactGap),
        Text(
          widget.detail.type == 'SALE'
              ? R.saleConsequence
              : R.cancelConsequence,
        ),
        if (error != null) ...[
          const SizedBox(height: AppTokens.compactGap),
          InfoBanner(error!, error: true),
        ],
      ],
    ),
  );
}

class ReturnOrReverseSheet extends ConsumerStatefulWidget {
  const ReturnOrReverseSheet({
    super.key,
    required this.db,
    required this.detail,
  });
  final ShopDatabase db;
  final TransactionDetail detail;
  @override
  ConsumerState<ReturnOrReverseSheet> createState() =>
      _ReturnOrReverseSheetState();
}

class _ReturnOrReverseSheetState extends ConsumerState<ReturnOrReverseSheet> {
  final _reason = TextEditingController();
  final _operation = const Uuid().v4();
  late final Map<String, int> _quantities;
  late final Map<String, Set<String>> _selectedImeiIds;
  late final Map<String, bool> _damaged;
  String? _selectedReturnReason;
  bool _busy = false;
  String? _error;

  bool get _isSale => widget.detail.type == 'SALE';
  bool get _isPurchase => widget.detail.type == 'PURCHASE';
  bool get _isTradeReturn => _isSale || _isPurchase;

  late ReturnSettlement _settlement;

  bool get _hasAccount => widget.detail.accountId != null;

  @override
  void initState() {
    super.initState();
    _quantities = {
      for (final line in widget.detail.returnableLines) line.lineId: 0,
    };
    _selectedImeiIds = {
      for (final line in widget.detail.returnableLines) line.lineId: <String>{},
    };
    _damaged = {
      for (final line in widget.detail.returnableLines) line.lineId: false,
    };
    final hasOpenBalance = _isSale
        ? widget.detail.accountBalancePaisa > 0
        : widget.detail.accountBalancePaisa < 0;
    _settlement = (_hasAccount && hasOpenBalance)
        ? ReturnSettlement.adjustAccount
        : ReturnSettlement.refundCash;
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  int _maxFor(ReturnableLine line) => line.isImeiTracked
      ? line.returnableImeiUnits.length
      : (_isPurchase ? line.maxPurchaseReturnQty : line.remainingReturnableQty);

  int _qtyFor(ReturnableLine line) => line.isImeiTracked
      ? (_selectedImeiIds[line.lineId]?.length ?? 0)
      : (_quantities[line.lineId] ?? 0);

  int get _selectedQty =>
      widget.detail.returnableLines.fold(0, (sum, line) => sum + _qtyFor(line));

  int get _totalAvailableToSelect =>
      widget.detail.returnableLines.fold(0, (sum, line) => sum + _maxFor(line));

  int get _refundTotal {
    var sum = BigInt.zero;
    for (final line in widget.detail.returnableLines) {
      final qty = _qtyFor(line);
      if (qty > 0) {
        sum += BigInt.from(qty) * BigInt.from(line.unitPricePaisa);
      }
    }
    return checked(sum);
  }

  bool get _isRefundCash =>
      !_hasAccount || _settlement == ReturnSettlement.refundCash;

  bool get _saleCashInsufficient =>
      _isSale && _isRefundCash && _refundTotal > widget.detail.availableCash;

  String get _effectiveReason {
    if (_isTradeReturn) {
      if (_selectedReturnReason == 'Other') return _reason.text.trim();
      return _selectedReturnReason ?? '';
    }
    return _reason.text.trim();
  }

  bool get _canSubmit {
    if (_busy || _effectiveReason.isEmpty) return false;
    if (_isTradeReturn) {
      return _selectedQty > 0 && !_saleCashInsufficient;
    }
    return widget.detail.reverseBlockedReason == null;
  }

  void _setQty(String lineId, int value) {
    setState(() {
      _quantities[lineId] = value;
      _error = null;
    });
  }

  void _toggleImei(String lineId, String unitId) {
    setState(() {
      final set = _selectedImeiIds.putIfAbsent(lineId, () => <String>{});
      if (!set.add(unitId)) {
        set.remove(unitId);
      }
      _error = null;
    });
  }

  void _setDamaged(String lineId, bool damaged) {
    setState(() {
      _damaged[lineId] = damaged;
    });
  }

  void _selectAll() {
    setState(() {
      for (final line in widget.detail.returnableLines) {
        if (line.isImeiTracked) {
          _selectedImeiIds[line.lineId] = {
            for (final u in line.returnableImeiUnits) u.id,
          };
        } else {
          _quantities[line.lineId] = _maxFor(line);
        }
      }
      _error = null;
    });
  }

  void _clearAll() {
    setState(() {
      for (final line in widget.detail.returnableLines) {
        _quantities[line.lineId] = 0;
        _selectedImeiIds[line.lineId]?.clear();
      }
      _error = null;
    });
  }

  Future<void> _save() async {
    if (!_canSubmit) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final app = ref.read(returnApplicationProvider(widget.db));
      final reasonText = _effectiveReason;
      if (_isSale) {
        final lines = [
          for (final line in widget.detail.returnableLines)
            if (_qtyFor(line) > 0)
              SaleReturnLineInput(
                originalLineId: line.lineId,
                quantity: _qtyFor(line),
                damagedLoss: _damaged[line.lineId] ?? false,
                imeiUnitIds: line.isImeiTracked
                    ? _selectedImeiIds[line.lineId]!.toList()
                    : null,
              ),
        ];
        await app.postSaleReturn(
          operationId: _operation,
          originalSaleId: widget.detail.id,
          lines: lines,
          reason: reasonText,
          settlement: _hasAccount ? _settlement : null,
        );
      } else if (_isPurchase) {
        final lines = [
          for (final line in widget.detail.returnableLines)
            if (_qtyFor(line) > 0)
              PurchaseReturnLineInput(
                originalLineId: line.lineId,
                quantity: _qtyFor(line),
                imeiUnitIds: line.isImeiTracked
                    ? _selectedImeiIds[line.lineId]!.toList()
                    : null,
              ),
        ];
        await app.postPurchaseReturn(
          operationId: _operation,
          originalPurchaseId: widget.detail.id,
          lines: lines,
          reason: reasonText,
          settlement: _hasAccount ? _settlement : null,
        );
      } else {
        await app.reverseEntry(
          operationId: _operation,
          originalId: widget.detail.id,
          reason: reasonText,
        );
      }
      notifyLedgerChanged();
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(
          () => _error =
              extractCleanLedgerError(e) ??
              (_isTradeReturn ? R.returnError : R.reverseError),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    final d = widget.detail;
    final large =
        MediaQuery.textScalerOf(context).scale(1) >
        AppTokens.largeTextThreshold;
    final title = _isSale
        ? R.returnSaleTitle(d.number)
        : _isPurchase
        ? R.returnPurchaseTitle(d.number)
        : R.reverseTitle(
            d.type == 'INVESTMENT' && !d.stockOnly
                ? R.investmentNoun
                : d.title.toLowerCase(),
          );
    final refund = _refundTotal;
    return PopScope(
      canPop: !_busy,
      child: ConfirmSheet(
        title: title,
        actions: [
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: _isTradeReturn ? p.primaryButton : p.error,
              foregroundColor: _isTradeReturn
                  ? VisualTokens.onHero
                  : (p.dark ? AppTokens.ink : VisualTokens.onHero),
              minimumSize: const Size(0, AppTokens.touch),
            ),
            onPressed: _canSubmit ? _save : null,
            child: Text(
              _busy
                  ? R.saving
                  : (_isTradeReturn ? R.confirmReturn : R.confirmReverse),
            ),
          ),
          const SizedBox(height: AppTokens.innerGap),
          TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size(0, AppTokens.touch),
            ),
            onPressed: _busy ? null : () => Navigator.pop(context, false),
            child: const Text(R.keep),
          ),
        ],
        children: [
          if (_isTradeReturn) ...[
            if (_isSale) ...[
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: const InfoButton(
                  tooltip: 'Return policy',
                  title: 'Return policy',
                  body: R.saleReturnPolicyHint,
                ),
              ),
            ],
            if (_isPurchase && _totalAvailableToSelect == 0) ...[
              const InfoBanner(R.purchaseReturnNoStockBanner, error: true),
              const SizedBox(height: AppTokens.compactGap),
            ],
            if (_totalAvailableToSelect > 0) ...[
              Wrap(
                spacing: AppTokens.innerGap,
                runSpacing: AppTokens.innerGap,
                alignment: WrapAlignment.end,
                children: [
                  if (_selectedQty > 0)
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(
                          AppTokens.touch,
                          AppTokens.touch,
                        ),
                      ),
                      onPressed: _busy ? null : _clearAll,
                      child: const Text(R.clearSelection),
                    ),
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(AppTokens.touch, AppTokens.touch),
                    ),
                    onPressed: _busy ? null : _selectAll,
                    child: const Text(R.returnAll),
                  ),
                ],
              ),
              const SizedBox(height: 4),
            ],
            for (var i = 0; i < d.returnableLines.length; i++) ...[
              if (i > 0) const SizedBox(height: AppTokens.innerGap),
              _ReturnLineCard(
                line: d.returnableLines[i],
                isSale: _isSale,
                quantity: _qtyFor(d.returnableLines[i]),
                maxQuantity: _maxFor(d.returnableLines[i]),
                selectedImeiIds:
                    _selectedImeiIds[d.returnableLines[i].lineId] ?? const {},
                damaged: _damaged[d.returnableLines[i].lineId] ?? false,
                busy: _busy,
                large: large,
                onQuantityChanged: (q) =>
                    _setQty(d.returnableLines[i].lineId, q),
                onToggleImei: (unitId) =>
                    _toggleImei(d.returnableLines[i].lineId, unitId),
                onDamagedChanged: (v) =>
                    _setDamaged(d.returnableLines[i].lineId, v),
              ),
            ],
            const SizedBox(height: AppTokens.compactGap),
            if (_hasAccount) ...[
              Text(
                'Settlement (${d.accountName ?? 'Account'})',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: AppTokens.innerGap),
              Wrap(
                spacing: AppTokens.innerGap,
                runSpacing: AppTokens.innerGap,
                children: [
                  ChoiceChip(
                    label: const Text('Adjust account balance'),
                    selected: _settlement == ReturnSettlement.adjustAccount,
                    onSelected: _busy
                        ? null
                        : (_) => setState(
                            () => _settlement = ReturnSettlement.adjustAccount,
                          ),
                  ),
                  ChoiceChip(
                    label: const Text('Refund cash'),
                    selected: _settlement == ReturnSettlement.refundCash,
                    onSelected: _busy
                        ? null
                        : (_) => setState(
                            () => _settlement = ReturnSettlement.refundCash,
                          ),
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.compactGap),
            ],
            _SummaryBox(
              children: [
                if (_hasAccount) ...[
                  Text(
                    _isRefundCash
                        ? 'Cash refund: ${money(refund)} · Account unchanged'
                        : 'Account reduced by ${money(refund)} · Cash refund: PKR 0',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontWeight: AppTokens.weightMedium,
                      color: p.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                ],
                MoneyRow(
                  label: _isSale ? R.cashRefund : 'Supplier refund',
                  amount: _isRefundCash ? refund : 0,
                  numberStyle: VisualTokens.numRow.copyWith(
                    fontWeight: AppTokens.weightBold,
                  ),
                  rowCurrency: true,
                ),
                if (_isSale && _isRefundCash)
                  MoneyRow(
                    label: R.cashAvailable,
                    amount: d.availableCash,
                    numberStyle: VisualTokens.numRow,
                    rowCurrency: true,
                    color: _saleCashInsufficient ? p.error : p.grey,
                  )
                else if (!_isSale && _isRefundCash)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(top: 4),
                    child: Text(
                      R.supplierRefundHint,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
            if (_selectedQty == 0 && _totalAvailableToSelect > 0) ...[
              const SizedBox(height: AppTokens.innerGap),
              Text(
                R.selectReturnQtyHint,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            if (_saleCashInsufficient) ...[
              const SizedBox(height: AppTokens.compactGap),
              InfoBanner(R.cashGuard(money(d.availableCash)), error: true),
            ],
          ] else ...[
            if (d.stockOnly)
              _SummaryBox(
                children: [
                  Text(
                    R.stockToRemove,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 6),
                  for (var i = 0; i < d.items.length; i++) ...[
                    if (i > 0) const SizedBox(height: 4),
                    Text(
                      '${d.items[i].name} × ${d.items[i].quantity}',
                      style: VisualTokens.title15.copyWith(color: p.ink),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Text(
                    R.pieces(
                      d.items.fold<int>(0, (sum, item) => sum + item.quantity),
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              )
            else
              _CashReversalSummary(detail: d),
            if (d.reverseBlockedReason != null) ...[
              const SizedBox(height: AppTokens.compactGap),
              InfoBanner(d.reverseBlockedReason!, error: true),
            ],
          ],
          const SizedBox(height: AppTokens.compactGap),
          if (_isTradeReturn) ...[
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _selectedReturnReason,
              decoration: const InputDecoration(labelText: R.returnReason),
              items: [
                for (final option in kReturnReasonOptions)
                  DropdownMenuItem(
                    value: option,
                    child: Text(option, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: _busy
                  ? null
                  : (value) => setState(() {
                      _selectedReturnReason = value;
                      if (value != 'Other') {
                        _reason.clear();
                      }
                      _error = null;
                    }),
            ),
            if (_selectedReturnReason == 'Other') ...[
              const SizedBox(height: AppTokens.compactGap),
              TextField(
                controller: _reason,
                enabled: !_busy,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: R.returnReasonOther,
                ),
              ),
            ],
          ] else
            TextField(
              controller: _reason,
              enabled: !_busy && d.reverseBlockedReason == null,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: R.reversalReason),
            ),
          if (_error != null) ...[
            const SizedBox(height: AppTokens.compactGap),
            InfoBanner(_error!, error: true),
          ],
        ],
      ),
    );
  }
}

class _SummaryBox extends StatelessWidget {
  const _SummaryBox({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    return Container(
      padding: const EdgeInsetsDirectional.all(AppTokens.compactGap),
      decoration: BoxDecoration(
        color: p.canvas,
        borderRadius: BorderRadius.circular(AppTokens.radius),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

class _CashReversalSummary extends StatelessWidget {
  const _CashReversalSummary({required this.detail});
  final TransactionDetail detail;

  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    final cashAfter = checkedSigned(
      BigInt.from(detail.availableCash) +
          BigInt.from(detail.reversalCashImpact),
    );
    return _SummaryBox(
      children: [
        MoneyRow(
          label: R.cashBefore,
          amount: detail.availableCash,
          numberStyle: VisualTokens.numRow,
          rowCurrency: true,
        ),
        MoneyRow(
          label: R.cashImpact,
          amount: detail.reversalCashImpact,
          signed: true,
          color: detail.reversalCashImpact < 0 ? p.error : p.green,
          numberStyle: VisualTokens.numRow,
          rowCurrency: true,
        ),
        const Divider(height: AppTokens.compactGap),
        MoneyRow(
          label: R.cashAfter,
          amount: cashAfter,
          color: cashAfter < 0 ? p.error : p.ink,
          numberStyle: VisualTokens.numRow.copyWith(
            fontWeight: AppTokens.weightBold,
          ),
          rowCurrency: true,
        ),
      ],
    );
  }
}

class _ReturnLineCard extends StatelessWidget {
  const _ReturnLineCard({
    required this.line,
    required this.isSale,
    required this.quantity,
    required this.maxQuantity,
    required this.selectedImeiIds,
    required this.damaged,
    required this.busy,
    required this.large,
    required this.onQuantityChanged,
    required this.onToggleImei,
    required this.onDamagedChanged,
  });
  final ReturnableLine line;
  final bool isSale;
  final int quantity;
  final int maxQuantity;
  final Set<String> selectedImeiIds;
  final bool damaged;
  final bool busy;
  final bool large;
  final ValueChanged<int> onQuantityChanged;
  final ValueChanged<String> onToggleImei;
  final ValueChanged<bool> onDamagedChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    final lineRefund = checked(
      BigInt.from(quantity) * BigInt.from(line.unitPricePaisa),
    );
    final summaryText = isSale
        ? (line.alreadyReturnedQty > 0
              ? R.soldReturnedSummary(
                  line.originalQty,
                  line.alreadyReturnedQty.toString(),
                  line.remainingReturnableQty.toString(),
                )
              : R.soldReturnSummary(
                  line.originalQty,
                  line.remainingReturnableQty.toString(),
                ))
        : (line.alreadyReturnedQty > 0
              ? R.boughtReturnedSummary(
                  line.originalQty,
                  line.alreadyReturnedQty.toString(),
                  line.remainingReturnableQty.toString(),
                )
              : R.boughtReturnSummary(
                  line.originalQty,
                  line.remainingReturnableQty.toString(),
                ));
    final availableForPurchase = line.isImeiTracked
        ? line.returnableImeiUnits.length
        : line.currentStockQty;
    final showStockCap =
        !isSale &&
        line.remainingReturnableQty > 0 &&
        availableForPurchase < line.remainingReturnableQty;
    final stockCapText = availableForPurchase <= 0
        ? R.purchaseReturnNoneInStock
        : R.purchaseReturnCappedStock(
            availableForPurchase,
            (line.remainingReturnableQty - availableForPurchase).toString(),
          );
    final stepper = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          constraints: const BoxConstraints.tightFor(
            width: AppTokens.touch,
            height: AppTokens.touch,
          ),
          tooltip: '${R.decreaseQuantity} ${line.name}',
          color: p.brandText,
          disabledColor: p.disabledControl,
          onPressed: !busy && quantity > 0
              ? () => onQuantityChanged(quantity - 1)
              : null,
          icon: const Icon(Icons.remove_circle_outline),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 32),
          child: Text(
            '$quantity',
            textAlign: TextAlign.center,
            style: VisualTokens.numRow.copyWith(
              color: quantity > 0 ? p.ink : p.grey,
              fontWeight: AppTokens.weightBold,
            ),
          ),
        ),
        IconButton(
          constraints: const BoxConstraints.tightFor(
            width: AppTokens.touch,
            height: AppTokens.touch,
          ),
          tooltip: '${R.increaseQuantity} ${line.name}',
          color: p.brandText,
          disabledColor: p.disabledControl,
          onPressed: !busy && quantity < maxQuantity
              ? () => onQuantityChanged(quantity + 1)
              : null,
          icon: const Icon(Icons.add_circle_outline),
        ),
      ],
    );
    final refundAmount = AmountText(
      lineRefund,
      rowCurrency: true,
      numberStyle: VisualTokens.numRow,
      color: quantity > 0 ? p.ink : p.grey,
      textAlign: large || line.isImeiTracked ? TextAlign.start : TextAlign.end,
    );
    return Container(
      padding: const EdgeInsetsDirectional.all(AppTokens.compactGap),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(AppTokens.radius),
        border: Border.all(
          color: quantity > 0 ? p.brandText : p.border,
          width: quantity > 0 ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (large) ...[
            Text(line.name, style: VisualTokens.title15.copyWith(color: p.ink)),
            const SizedBox(height: 2),
            AmountText(
              line.unitPricePaisa,
              size: AppTokens.caption,
              color: p.grey,
              textAlign: TextAlign.start,
            ),
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    line.name,
                    style: VisualTokens.title15.copyWith(color: p.ink),
                  ),
                ),
                const SizedBox(width: AppTokens.innerGap),
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: AppTokens.activityAmountWidth,
                  ),
                  child: AmountText(
                    line.unitPricePaisa,
                    size: AppTokens.caption,
                    color: p.grey,
                  ),
                ),
              ],
            ),
          const SizedBox(height: 2),
          Text(summaryText, style: Theme.of(context).textTheme.bodySmall),
          if (showStockCap) ...[
            const SizedBox(height: 6),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: StatusChip(
                label: stockCapText,
                icon: availableForPurchase <= 0
                    ? Icons.block_outlined
                    : Icons.warning_amber_rounded,
                tone: availableForPurchase <= 0
                    ? StatusTone.error
                    : StatusTone.caution,
              ),
            ),
          ],
          const SizedBox(height: AppTokens.innerGap),
          if (line.remainingReturnableQty == 0)
            const Align(
              alignment: AlignmentDirectional.centerStart,
              child: StatusChip(
                label: R.alreadyReturned,
                icon: Icons.check_circle_outline,
                tone: StatusTone.neutral,
              ),
            )
          else if (line.isImeiTracked) ...[
            if (line.returnableImeiUnits.isNotEmpty) ...[
              Wrap(
                spacing: AppTokens.innerGap,
                runSpacing: AppTokens.fieldInset,
                children: [
                  for (final u in line.returnableImeiUnits)
                    FilterChip(
                      selected: selectedImeiIds.contains(u.id),
                      materialTapTargetSize: MaterialTapTargetSize.padded,
                      selectedColor: p.info,
                      checkmarkColor: p.brandText,
                      label: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          u.condition == ImeiCondition.used
                              ? '${u.imei1} · ${u.conditionBadge}'
                              : u.imei1,
                          softWrap: false,
                          style: VisualTokens.numRow.copyWith(
                            fontSize: AppTokens.caption,
                            color: selectedImeiIds.contains(u.id)
                                ? p.brandText
                                : p.ink,
                          ),
                        ),
                      ),
                      onSelected: busy ? null : (_) => onToggleImei(u.id),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              refundAmount,
            ],
          ] else if (large) ...[
            stepper,
            const SizedBox(height: 4),
            refundAmount,
          ] else
            Row(
              children: [
                stepper,
                const SizedBox(width: AppTokens.innerGap),
                Expanded(child: refundAmount),
              ],
            ),
          if (isSale && line.remainingReturnableQty > 0) ...[
            const SizedBox(height: AppTokens.innerGap),
            Wrap(
              spacing: AppTokens.innerGap,
              runSpacing: AppTokens.innerGap,
              children: [
                ChoiceChip(
                  label: Text(R.returnToStock),
                  selected: !damaged,
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  selectedColor: p.info,
                  checkmarkColor: p.brandText,
                  labelStyle: TextStyle(
                    fontSize: AppTokens.caption,
                    fontWeight: AppTokens.weightMedium,
                    color: !damaged ? p.brandText : p.ink,
                  ),
                  onSelected: busy ? null : (_) => onDamagedChanged(false),
                ),
                ChoiceChip(
                  label: Text(R.damagedLoss),
                  selected: damaged,
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  selectedColor: p.errorTint,
                  checkmarkColor: p.error,
                  labelStyle: TextStyle(
                    fontSize: AppTokens.caption,
                    fontWeight: AppTokens.weightMedium,
                    color: damaged ? p.error : p.ink,
                  ),
                  onSelected: busy ? null : (_) => onDamagedChanged(true),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
