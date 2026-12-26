import '../l10n/redesign_strings.dart';
import 'package:drift/drift.dart' show QueryRow;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../core/finance.dart';
import '../data/shop_database.dart';
import 'design.dart';
import 'redesign_models.dart';
import 'customer_receipt.dart';
import 'redesign_providers.dart';
import 'redesign_widgets.dart';
import 'ledger_events.dart';
import 'trade_review_sheet.dart';
export 'trade_legacy.dart' show LedgerDetailPage;

final tradeApplicationProvider =
    Provider.family<TradeApplication, ShopDatabase>(
      (ref, db) => TradeApplication(db),
    );

class TradePage extends StatelessWidget {
  const TradePage({
    super.key,
    required this.db,
    required this.sale,
    required this.products,
    this.initialProduct,
  });
  final ShopDatabase db;
  final bool sale;
  final List<QueryRow> products;
  final QueryRow? initialProduct;
  @override
  Widget build(BuildContext context) => ProviderScope(
    child: TradeFlow(
      db: db,
      sale: sale,
      products: products,
      initialProduct: initialProduct,
    ),
  );
}

class _DraftEntry {
  _DraftEntry(this.product, bool sale)
    : price = TextEditingController(
        text: sale
            ? money(
                product.read<int>('default_sale_price_paisa'),
              ).replaceFirst('PKR ', '')
            : '',
      );
  final QueryRow product;
  final quantity = TextEditingController(text: '1');
  final TextEditingController price;
  DraftInput get input => DraftInput(
    product.read<String>('id'),
    product.read<String>('name'),
    quantity.text,
    price.text,
    product.read<int>('quantity'),
  );
  void dispose() {
    quantity.dispose();
    price.dispose();
  }
}

class TradeFlow extends ConsumerStatefulWidget {
  const TradeFlow({
    super.key,
    required this.db,
    required this.sale,
    required this.products,
    this.initialProduct,
  });
  final ShopDatabase db;
  final bool sale;
  final List<QueryRow> products;
  final QueryRow? initialProduct;
  @override
  ConsumerState<TradeFlow> createState() => _TradeFlowState();
}

class _TradeFlowState extends ConsumerState<TradeFlow> {
  final entries = <_DraftEntry>[];
  final removed = <_DraftEntry>[];
  final search = TextEditingController(),
      freight = TextEditingController(),
      reference = TextEditingController(),
      note = TextEditingController();
  final operation = const Uuid().v4();
  late List<QueryRow> products = List.of(widget.products);
  bool loading = true, saving = false;
  String? error;
  int? cash;
  List<String> recent = [];
  Map<String, String> lastCosts = {};
  @override
  void initState() {
    super.initState();
    if (widget.initialProduct != null) {
      entries.add(_DraftEntry(widget.initialProduct!, widget.sale));
    }
    load();
  }

  Future<void> load() async {
    try {
      final initial = await ref
          .read(redesignQueriesProvider(widget.db))
          .draftStart(sale: widget.sale);
      if (mounted) {
        setState(() {
          lastCosts = initial.lastCosts;
          cash = initial.cash;
          recent = initial.recent;
          loading = false;
          error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          loading = false;
          error = R.productsError;
        });
      }
    }
  }

  @override
  void dispose() {
    for (final e in [...entries, ...removed]) {
      e.dispose();
    }
    for (final c in [search, freight, reference, note]) {
      c.dispose();
    }
    super.dispose();
  }

  List<DraftInput> get inputs => entries.map((e) => e.input).toList();
  void select(QueryRow product) {
    if (saving ||
        entries.any((e) => e.input.id == product.read<String>('id')) ||
        (widget.sale && product.read<int>('quantity') <= 0)) {
      return;
    }
    ScaffoldMessenger.of(context).clearSnackBars();
    setState(() {
      entries.add(_DraftEntry(product, widget.sale));
      search.clear();
    });
    FocusScope.of(context).unfocus();
  }

  void remove(_DraftEntry entry) {
    ScaffoldMessenger.of(context).clearSnackBars();
    final index = entries.indexOf(entry);
    setState(() {
      entries.remove(entry);
      removed.add(entry);
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(R.removed(entry.product.read<String>('name'))),
        action: SnackBarAction(
          label: R.undo,
          onPressed: () {
            if (mounted && !saving) {
              setState(() {
                removed.remove(entry);
                entries.insert(index.clamp(0, entries.length), entry);
              });
            }
          },
        ),
      ),
    );
  }

  Future<void> review() async {
    if (saving) return;
    final draft = mapDraft(
      inputs: inputs,
      sale: widget.sale,
      freight: freight.text,
      cash: cash,
    );
    if (draft.issue != null) return;
    FocusScope.of(context).unfocus();
    setState(() => saving = true);
    final frozen = inputs;
    try {
      final id = await showModalBottomSheet<String>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        isDismissible: false,
        enableDrag: false,
        builder: (_) => TradeReviewSheet(
          sale: widget.sale,
          total: draft.total,
          items: draft.lines,
          freight: widget.sale
              ? 0
              : editableMoney(freight.text.isEmpty ? '0' : freight.text),
          onConfirm: (acknowledged) => ref
              .read(tradeApplicationProvider(widget.db))
              .post(
                operation: operation,
                sale: widget.sale,
                inputs: frozen,
                freight: freight.text,
                note: note.text,
                reference: reference.text,
                acknowledge: acknowledged,
              ),
        ),
      );
      if (id != null && mounted) {
        notifyLedgerChanged();
        Navigator.pushReplacement<void, void>(
          context,
          MaterialPageRoute(
            builder: (_) =>
                TradeSavedPage(db: widget.db, sale: widget.sale, id: id),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => error = widget.sale ? R.saleError : R.purchaseError);
      }
    } finally {
      if (mounted) {
        setState(() => saving = false);
        await load();
      }
    }
  }

  Future<void> createProduct() async {
    final product = await showModalBottomSheet<QueryRow>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => ProviderScope(
        child: NewTradeProductSheet(db: widget.db, name: search.text.trim()),
      ),
    );
    if (product != null && mounted) {
      final current = await ref
          .read(redesignQueriesProvider(widget.db))
          .products();
      if (!mounted) return;
      setState(() => products = current);
      select(product);
      notifyLedgerChanged();
    }
  }

  int? lineAmount(_DraftEntry entry) {
    final line = mapDraft(
      inputs: [entry.input],
      sale: widget.sale,
      freight: '0',
      cash: cash,
    ).lines.firstOrNull;
    return line?.amount;
  }

  @override
  Widget build(BuildContext context) {
    final draft = mapDraft(
      inputs: inputs,
      sale: widget.sale,
      freight: freight.text,
      cash: cash,
    );
    final query = search.text.trim().toLowerCase();
    final addedIds = {for (final e in entries) e.input.id};
    final active = products.where((p) => p.read<int>('active') == 1).toList();
    final available = active
        .where((p) => !addedIds.contains(p.read<String>('id')))
        .toList();
    final results = active
        .where(
          (p) =>
              '${p.read<String>('name')} ${p.readNullable<String>('code') ?? ''} ${p.readNullable<String>('category') ?? ''}'
                  .toLowerCase()
                  .contains(query),
        )
        .toList();
    final recents = recent
        .map(
          (id) =>
              available.where((p) => p.read<String>('id') == id).firstOrNull,
        )
        .whereType<QueryRow>()
        .toList();
    var filledExtras = 0;
    if (!widget.sale && freight.text.trim().isNotEmpty) {
      try {
        if (editableMoney(freight.text.trim()) > 0) filledExtras++;
      } catch (_) {
        filledExtras++;
      }
    }
    if (reference.text.trim().isNotEmpty) filledExtras++;
    if (note.text.trim().isNotEmpty) filledExtras++;
    final extrasTitle = widget.sale ? R.moreDetails : R.extras;
    return PopScope(
      canPop: !saving,
      child: KhataScaffold(
        title: widget.sale ? R.sell : R.buy,
        titleWidget: Text(
          widget.sale ? R.sell : R.buy,
          style: VisualTokens.tradeTitle,
        ),
        compactBack: true,
        footer: loading
            ? null
            : StickyTotalBar(
                compact: true,
                total: draft.total,
                onReview: saving || draft.issue != null ? null : review,
                reviewLabel: widget.sale ? R.reviewSale : R.reviewPurchase,
                helper: draft.issue,
              ),
        body: loading
            ? const LoadingSkeleton()
            : ListView(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 16),
                children: [
                  if (error != null) ...[
                    InfoBanner(error!, error: true),
                    TextButton(
                      onPressed: saving ? null : load,
                      child: const Text(R.retry),
                    ),
                  ],
                  AppSearchField(
                    compact: true,
                    controller: search,
                    onChanged: (_) => setState(() {}),
                    enabled: !saving,
                  ),
                  if (query.isNotEmpty) ...[
                    if (results.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      ActivityCard(
                        children: [
                          for (final p in results)
                            ProductResultTile(
                              compact: true,
                              name: p.read<String>('name'),
                              price: p.read<int>('default_sale_price_paisa'),
                              stock: p.read<int>('quantity'),
                              added: addedIds.contains(p.read<String>('id')),
                              disabled:
                                  widget.sale && p.read<int>('quantity') <= 0,
                              low:
                                  p.readNullable<int>('low_stock_threshold') !=
                                      null &&
                                  p.read<int>('quantity') <=
                                      p.read<int>('low_stock_threshold'),
                              onTap: () => select(p),
                            ),
                        ],
                      ),
                    ],
                    if (results.isEmpty)
                      widget.sale
                          ? const Text(R.noMatches)
                          : TextButton(
                              onPressed: saving ? null : createProduct,
                              child: Text(R.newProduct(search.text.trim())),
                            ),
                  ],
                  if (entries.isEmpty && query.isEmpty) ...[
                    if (recents.isNotEmpty) ...[
                      const Text(R.recentlyUsed),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final p in recents)
                              Padding(
                                padding: const EdgeInsetsDirectional.only(
                                  end: AppTokens.innerGap,
                                ),
                                child: ActionChip(
                                  backgroundColor: context.khata.surface,
                                  side: BorderSide(color: context.khata.border),
                                  shape: const StadiumBorder(),
                                  labelStyle: const TextStyle(
                                    fontSize: AppTokens.body,
                                  ),
                                  padding:
                                      const EdgeInsetsDirectional.symmetric(
                                        vertical: 8,
                                      ),
                                  label: Text(p.read<String>('name')),
                                  onPressed:
                                      saving ||
                                          (widget.sale &&
                                              p.read<int>('quantity') <= 0)
                                      ? null
                                      : () => select(p),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    Padding(
                      padding: const EdgeInsetsDirectional.symmetric(
                        vertical: AppTokens.gap,
                      ),
                      child: Text(
                        R.searchHint,
                        style: TextStyle(
                          fontSize: AppTokens.body,
                          color: context.khata.grey,
                        ),
                      ),
                    ),
                  ],
                  if (entries.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text(
                      'ITEMS · ${entries.length}',
                      style: VisualTokens.micro.copyWith(
                        color: context.khata.grey,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ActivityCard(
                      children: [
                        for (final e in entries) ...[
                          if (e != entries.first)
                            const Divider(height: VisualTokens.hairline),
                          LineItemCard(
                            compact: true,
                            key: ValueKey(e.input.id),
                            name: e.input.name,
                            stock: e.input.stock,
                            sale: widget.sale,
                            lastCost: widget.sale
                                ? null
                                : lastCosts[e.input.id],
                            onRemove: saving ? null : () => remove(e),
                            total: lineAmount(e),
                            quantity: QuantityStepper(
                              compact: true,
                              controller: e.quantity,
                              enabled: !saving,
                              onChanged: (_) => setState(() {}),
                              atLimit:
                                  widget.sale &&
                                  (int.tryParse(e.quantity.text) ?? 0) >=
                                      e.input.stock,
                              error:
                                  widget.sale &&
                                      (int.tryParse(e.quantity.text) ?? 0) >
                                          e.input.stock
                                  ? RedesignStrings.stockError(e.input.stock)
                                  : null,
                              onStep: (delta) {
                                final next =
                                    (int.tryParse(e.quantity.text) ?? 1) +
                                    delta;
                                if (next > 0 &&
                                    (!widget.sale || next <= e.input.stock)) {
                                  setState(() => e.quantity.text = '$next');
                                }
                              },
                            ),
                            price: TradePriceField(
                              controller: e.price,
                              enabled: !saving,
                              onChanged: (_) => setState(() {}),
                              label: widget.sale ? R.price : R.costPerPiece,
                              formatter: const MoneyInputFormatter(),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                  const SizedBox(height: 8),
                  ExpansionTile(
                    minTileHeight: 48,
                    tilePadding: const EdgeInsetsDirectional.symmetric(
                      horizontal: 4,
                    ),
                    iconColor: context.khata.grey,
                    collapsedIconColor: context.khata.grey,
                    title: Wrap(
                      spacing: AppTokens.innerGap,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          extrasTitle,
                          style: TextStyle(
                            fontSize: AppTokens.body,
                            color: context.khata.grey,
                          ),
                        ),
                        if (filledExtras > 0)
                          Container(
                            padding: const EdgeInsetsDirectional.symmetric(
                              horizontal: AppTokens.innerGap,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: context.khata.info,
                              borderRadius: BorderRadius.circular(
                                AppTokens.radius,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: context.khata.violet,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '$filledExtras filled',
                                  style: TextStyle(
                                    fontSize: AppTokens.caption,
                                    fontWeight: AppTokens.weightMedium,
                                    color: context.khata.violet,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                    childrenPadding: const EdgeInsetsDirectional.only(
                      top: AppTokens.innerGap,
                      bottom: AppTokens.gap,
                    ),
                    children: [
                      if (!widget.sale) ...[
                        TextField(
                          controller: freight,
                          enabled: !saving,
                          onChanged: (_) => setState(() {}),
                          inputFormatters: const [MoneyInputFormatter()],
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: R.freight,
                          ),
                        ),
                        const SizedBox(height: AppTokens.compactGap),
                      ],
                      TextField(
                        controller: reference,
                        enabled: !saving,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: R.invoiceOptional,
                        ),
                      ),
                      const SizedBox(height: AppTokens.compactGap),
                      TextField(
                        controller: note,
                        enabled: !saving,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: R.noteOptional,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppTokens.gap),
                ],
              ),
      ),
    );
  }
}

class TradeSavedPage extends StatelessWidget {
  const TradeSavedPage({
    super.key,
    required this.db,
    required this.sale,
    required this.id,
  });
  final ShopDatabase db;
  final bool sale;
  final String id;
  @override
  Widget build(BuildContext context) => ProviderScope(
    child: Consumer(
      builder: (context, ref, _) => KhataScaffold(
        title: sale ? R.saleSaved : R.purchaseSaved,
        body: sale
            ? ref
                  .watch(receiptDataProvider((db: db, id: id)))
                  .when(
                    loading: () => const LoadingSkeleton(),
                    error: (_, _) => Center(
                      child: Padding(
                        padding: const EdgeInsetsDirectional.all(AppTokens.gap),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text(
                              R.receiptLoadError,
                              textAlign: TextAlign.center,
                            ),
                            TextButton(
                              onPressed: () => ref.invalidate(
                                receiptDataProvider((db: db, id: id)),
                              ),
                              child: const Text(R.retry),
                            ),
                          ],
                        ),
                      ),
                    ),
                    data: (receipt) => SingleChildScrollView(
                      padding: const EdgeInsetsDirectional.all(AppTokens.gap),
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.topCenter,
                          child: ReceiptCard(data: receipt),
                        ),
                      ),
                    ),
                  )
            : ref
                  .watch(transactionDetailProvider((db: db, id: id)))
                  .when(
                    loading: () => const LoadingSkeleton(),
                    error: (_, _) => Center(
                      child: Padding(
                        padding: const EdgeInsetsDirectional.all(AppTokens.gap),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text(
                              R.entryError,
                              textAlign: TextAlign.center,
                            ),
                            TextButton(
                              onPressed: () => ref.invalidate(
                                transactionDetailProvider((db: db, id: id)),
                              ),
                              child: const Text(R.retry),
                            ),
                          ],
                        ),
                      ),
                    ),
                    data: (detail) => ListView(
                      padding: const EdgeInsetsDirectional.all(AppTokens.gap),
                      children: [
                        SectionCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final item in detail.items)
                                TradeReviewItem(item: item),
                              if (detail.freight > 0)
                                MoneyRow(
                                  label: R.freightLabel,
                                  amount: detail.freight,
                                  numberStyle: VisualTokens.numRow,
                                  rowCurrency: true,
                                ),
                              const Divider(height: AppTokens.compactGap),
                              MoneyRow(
                                label: R.total,
                                amount: detail.total,
                                numberStyle: VisualTokens.numRow.copyWith(
                                  fontWeight: AppTokens.weightBold,
                                ),
                                rowCurrency: true,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                R.paidInCash,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
        footer: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (sale) ...[
              FilledButton(
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ReceiptScreen(db: db, transactionId: id),
                  ),
                ),
                child: const Text(R.shareReceipt),
              ),
              const SizedBox(height: AppTokens.innerGap),
            ],
            OutlinedButton(
              onPressed: () async {
                final products = await ref
                    .read(redesignQueriesProvider(db))
                    .products();
                if (context.mounted) {
                  Navigator.pushReplacement<void, void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          TradePage(db: db, sale: sale, products: products),
                    ),
                  );
                }
              },
              child: Text(sale ? R.newSale : R.newPurchase),
            ),
            const SizedBox(height: AppTokens.innerGap),
            TextButton(
              onPressed: () {
                ref.read(homeNavigationProvider.notifier).request();
                Navigator.popUntil(context, (r) => r.isFirst);
              },
              child: const Text(R.done),
            ),
          ],
        ),
      ),
    ),
  );
}

class NewTradeProductSheet extends ConsumerStatefulWidget {
  const NewTradeProductSheet({super.key, required this.db, required this.name});
  final ShopDatabase db;
  final String name;
  @override
  ConsumerState<NewTradeProductSheet> createState() =>
      _NewTradeProductSheetState();
}

class _NewTradeProductSheetState extends ConsumerState<NewTradeProductSheet> {
  late final name = TextEditingController(text: widget.name);
  final code = TextEditingController(),
      category = TextEditingController(),
      price = TextEditingController();
  bool saving = false;
  String? error;
  @override
  void dispose() {
    for (final c in [name, code, category, price]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    if (saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final product = await ref
          .read(tradeApplicationProvider(widget.db))
          .createProduct(
            name: name.text,
            code: code.text,
            category: category.text,
            price: price.text,
          );
      if (mounted) Navigator.pop(context, product);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is FormatException ? e.message : R.productError,
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: ConfirmSheet(
      title: R.addProduct,
      actions: [
        FilledButton(
          onPressed: saving ? null : save,
          child: Text(saving ? R.saving : R.addProduct),
        ),
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: const Text(R.backToEdit),
        ),
      ],
      children: [
        TextField(
          controller: name,
          enabled: !saving,
          decoration: const InputDecoration(labelText: R.productName),
        ),
        const SizedBox(height: AppTokens.compactGap),
        TextField(
          controller: code,
          enabled: !saving,
          decoration: const InputDecoration(labelText: R.codeOptional),
        ),
        const SizedBox(height: AppTokens.compactGap),
        TextField(
          controller: category,
          enabled: !saving,
          decoration: const InputDecoration(labelText: R.categoryOptional),
        ),
        const SizedBox(height: AppTokens.compactGap),
        TextField(
          controller: price,
          enabled: !saving,
          inputFormatters: const [MoneyInputFormatter()],
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: R.defaultSalePrice),
        ),
        if (error != null) InfoBanner(error!, error: true),
        const SizedBox(height: AppTokens.compactGap),
      ],
    ),
  );
}
