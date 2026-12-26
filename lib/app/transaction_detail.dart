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
            data: (d) => ListView(
              padding: const EdgeInsetsDirectional.all(AppTokens.gap),
              children: [
                Text(
                  '${d.title} ${d.number}',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                Text('${readableDate(d.day)} · ${d.time}'),
                if (d.type == 'INVESTMENT' && d.stockOnly)
                  Text(R.items(d.items.length)),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: StatusChip(
                    label: d.cancelled ? R.cancelled : R.posted,
                    icon: d.cancelled
                        ? Icons.cancel_outlined
                        : Icons.check_circle_outline,
                    tone: d.cancelled ? StatusTone.error : StatusTone.positive,
                  ),
                ),
                const SizedBox(height: AppTokens.compactGap),
                for (final item in d.items) ...[
                  if (d.type == 'SALE' || d.type == 'PURCHASE') ...[
                    MoneyRow(label: item.name, amount: item.amount),
                    UnitPriceText(
                      quantity: item.quantity,
                      price: item.unitPrice,
                    ),
                  ] else
                    Text(R.namedQuantity(item.name, item.quantity)),
                  const SizedBox(height: AppTokens.innerGap),
                ],
                if (!d.stockOnly &&
                    d.type != 'STOCK_LOSS' &&
                    d.type != 'OPENING') ...[
                  MoneyRow(label: R.total, amount: d.total),
                  const Text(R.paymentCash),
                ],
                if (d.reference?.isNotEmpty == true)
                  Text(R.invoice(d.reference!)),
                if (d.note?.isNotEmpty == true) Text(R.note(d.note!)),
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
                if (d.canCancel)
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: context.khata.error,
                    ),
                    onPressed: () => cancel(d),
                    child: const Text(R.cancelEntry),
                  ),
                if (d.reversalId != null)
                  TextButton(
                    onPressed: () => open(d.reversalId!),
                    child: const Text(R.viewCancellation),
                  ),
                if (d.originalId != null)
                  TextButton(
                    onPressed: () => open(d.originalId!),
                    child: const Text(R.viewOriginal),
                  ),
                if (!d.canCancel &&
                    !d.cancelled &&
                    d.originalId == null &&
                    d.type != 'OPENING' &&
                    d.latestId != null) ...[
                  Text(R.onlyLatest(d.latestNumber!)),
                  TextButton(
                    onPressed: () => open(d.latestId!),
                    child: Text(R.goTo(d.latestNumber!)),
                  ),
                ],
              ],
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
        TextButton(
          style: TextButton.styleFrom(foregroundColor: context.khata.error),
          onPressed: busy || reason.text.trim().isEmpty ? null : save,
          child: Text(busy ? R.saving : R.cancelEntry),
        ),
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
        if (error != null) InfoBanner(error!, error: true),
      ],
    ),
  );
}
