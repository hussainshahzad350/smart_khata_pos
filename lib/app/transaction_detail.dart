import '../core/display_dates.dart';
import '../l10n/redesign_strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../data/shop_database.dart';
import 'design.dart';
import 'redesign_models.dart';
import 'redesign_providers.dart';
import 'redesign_widgets.dart';
import 'customer_receipt.dart';
import 'ledger_events.dart';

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
              final large =
                  MediaQuery.textScalerOf(context).scale(1) >
                  AppTokens.largeTextThreshold;
              final showTotal =
                  !d.stockOnly && d.type != 'STOCK_LOSS' && d.type != 'OPENING';
              final showFreight = d.type == 'PURCHASE' && d.freight > 0;
              final hasBody = d.items.isNotEmpty || showTotal;
              final hasRef = d.reference?.isNotEmpty == true;
              final hasNote = d.note?.isNotEmpty == true;
              final showOnlyLatest =
                  !d.canCancel &&
                  !d.cancelled &&
                  d.originalId == null &&
                  d.type != 'OPENING' &&
                  d.latestId != null;
              final hasExtra =
                  hasRef ||
                  hasNote ||
                  d.reversalId != null ||
                  d.originalId != null ||
                  showOnlyLatest;
              final statusChip = StatusChip(
                label: d.cancelled ? R.cancelled : R.posted,
                icon: d.cancelled
                    ? Icons.cancel_outlined
                    : Icons.check_circle_outline,
                tone: d.cancelled ? StatusTone.error : StatusTone.positive,
              );
              final headerTitle = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${d.title} ${d.number}',
                    style: VisualTokens.tradeTitle.copyWith(
                      color: context.khata.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${readableDate(d.day)} · ${d.time}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              );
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
                            if (d.type == 'SALE' || d.type == 'PURCHASE') ...[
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
                            ] else
                              Text(
                                R.namedQuantity(
                                  d.items[i].name,
                                  d.items[i].quantity,
                                ),
                                style: VisualTokens.title15.copyWith(
                                  color: context.khata.ink,
                                ),
                              ),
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
                            const SizedBox(height: 4),
                            Text(
                              R.paymentCash,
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
                          if ((hasRef || hasNote) &&
                              (d.reversalId != null ||
                                  d.originalId != null ||
                                  showOnlyLatest))
                            const Divider(height: AppTokens.gap),
                          if (d.reversalId != null)
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: TextButton(
                                onPressed: () => open(d.reversalId!),
                                child: const Text(R.viewCancellation),
                              ),
                            ),
                          if (d.originalId != null)
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: TextButton(
                                onPressed: () => open(d.originalId!),
                                child: const Text(R.viewOriginal),
                              ),
                            ),
                          if (showOnlyLatest) ...[
                            Text(
                              R.onlyLatest(d.latestNumber!),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            const SizedBox(height: 4),
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: TextButton(
                                onPressed: () => open(d.latestId!),
                                child: Text(R.goTo(d.latestNumber!)),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  if (d.type == 'SALE' || d.canCancel)
                    const SizedBox(height: AppTokens.compactGap),
                  if (d.type == 'SALE')
                    FilledButton(
                      onPressed: () => Navigator.push<void>(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              ReceiptScreen(db: db, transactionId: id),
                        ),
                      ),
                      child: const Text(R.viewReceipt),
                    ),
                  if (d.type == 'SALE' && d.canCancel)
                    const SizedBox(height: AppTokens.innerGap),
                  if (d.canCancel)
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: context.khata.error,
                      ),
                      onPressed: () => cancel(d),
                      child: const Text(R.cancelEntry),
                    ),
                ],
              );
            },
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
          onPressed: busy ? null : () => Navigator.pop(context, false),
          child: const Text(R.keep),
        ),
      ],
      children: [
        TextField(
          controller: reason,
          enabled: !busy,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: R.reason,
            helperText: R.required,
          ),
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
