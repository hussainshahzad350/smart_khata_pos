import '../l10n/redesign_strings.dart';
import 'package:drift/drift.dart' show QueryRow;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../core/finance.dart';
import '../data/shop_database.dart';
import 'add_account_sheet.dart';
import 'customer_receipt.dart';
import 'design.dart';
import 'home_redesign.dart' show profitVisibilityProvider;
import 'imei_scanner_sheet.dart';
import 'ledger_events.dart';
import 'redesign_models.dart';
import 'redesign_providers.dart';
import 'redesign_widgets.dart';
import 'trade_review_sheet.dart';
export 'trade_legacy.dart' show LedgerDetailPage;

TrackingMode _productTrackingMode(QueryRow product) =>
    product.data.containsKey('tracking_mode')
    ? TrackingMode.tryFromSql(product.readNullable<String>('tracking_mode'))
    : TrackingMode.quantity;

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
  _DraftEntry(this.product, this.sale)
    : trackingMode = _productTrackingMode(product),
      price = TextEditingController(
        text: sale
            ? money(
                product.read<int>('default_sale_price_paisa'),
              ).replaceFirst('PKR ', '')
            : '',
      );
  QueryRow product;
  final bool sale;
  final TrackingMode trackingMode;
  final quantity = TextEditingController(text: '1');
  final TextEditingController price;

  // Buy-mode IMEI state
  ImeiCondition condition = ImeiCondition.boxPack;
  PtaStatus? ptaStatus;
  final List<ImeiUnitInput> imeiUnits = [];

  // Sell-mode IMEI state
  final List<String> selectedUnitIds = [];

  bool get isImei => trackingMode == TrackingMode.imei;

  bool get hasInvalidBoxPackLuhn =>
      isImei &&
      !sale &&
      condition == ImeiCondition.boxPack &&
      imeiUnits.any(
        (u) =>
            !isValidLuhn(u.imei1) ||
            (u.imei2 != null && !isValidLuhn(u.imei2!)),
      );

  List<ImeiUnitInput> get effectiveImeiUnits => [
    for (final u in imeiUnits)
      u.copyWith(
        condition: condition,
        ptaStatus: condition == ImeiCondition.used ? ptaStatus : null,
        clearPtaStatus: condition == ImeiCondition.boxPack,
      ),
  ];

  DraftInput get input => DraftInput(
    product.read<String>('id'),
    product.read<String>('name'),
    isImei
        ? (sale ? '${selectedUnitIds.length}' : '${imeiUnits.length}')
        : quantity.text,
    price.text,
    product.read<int>('quantity'),
    trackingMode: trackingMode,
    imeiUnits: isImei && !sale ? effectiveImeiUnits : null,
    imeiUnitIds: isImei && sale ? List.unmodifiable(selectedUnitIds) : null,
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
      note = TextEditingController(),
      _paidNow = TextEditingController();
  final operation = const Uuid().v4();
  late List<QueryRow> products = List.of(widget.products);
  bool loading = true, saving = false;
  String? error;
  int? cash;
  AccountSummary? _selectedAccount;
  bool _paidNowEdited = false;
  List<String> recent = [];
  Map<String, String> lastCosts = {};
  Map<String, List<ImeiUnitView>> inStockByProduct = {};

  int? _lastCostPaisa(String productId) {
    final raw = lastCosts[productId];
    if (raw == null) return null;
    final cleaned = raw.replaceFirst('PKR ', '').replaceAll(',', '').trim();
    if (cleaned.isEmpty) return null;
    try {
      return parseMoney(cleaned);
    } on FormatException {
      return null;
    }
  }

  int? _effectivePaidPaisa(int total) {
    if (_selectedAccount == null || !_paidNowEdited) return total;
    final raw = _paidNow.text.trim().replaceAll(',', '');
    if (raw.isEmpty) return 0;
    try {
      final parsed = parseMoney(raw);
      return (parsed >= 0 && parsed <= total) ? parsed : null;
    } on FormatException {
      return null;
    }
  }

  Future<void> _pickAccount() async {
    if (saving) return;
    final activeAccounts = await widget.db.listAccounts();
    if (!mounted) return;
    final picked = await showModalBottomSheet<Object?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.khata.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => _TradeAccountPickerSheet(
        db: widget.db,
        sale: widget.sale,
        accounts: activeAccounts,
        selectedId: _selectedAccount?.id,
      ),
    );
    if (!mounted) return;
    if (picked == 'walk_in') {
      setState(() {
        _selectedAccount = null;
        _paidNowEdited = false;
        _paidNow.clear();
      });
    } else if (picked is AccountSummary) {
      setState(() {
        _selectedAccount = picked;
        _paidNowEdited = false;
        _paidNow.clear();
      });
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialProduct != null) {
      entries.add(_DraftEntry(widget.initialProduct!, widget.sale));
    }
    load();
  }

  Future<void> load() async {
    final wasInitialLoad = loading;
    try {
      final queries = ref.read(redesignQueriesProvider(widget.db));
      final latestProducts = await queries.products();
      final initial = await queries.draftStart(sale: widget.sale);
      final allImeis = await queries.allInStockImeiUnits();
      final grouped = <String, List<ImeiUnitView>>{};
      for (final unit in allImeis) {
        grouped.putIfAbsent(unit.productId, () => []).add(unit);
      }
      final productById = {
        for (final prod in latestProducts) prod.read<String>('id'): prod,
      };
      if (mounted) {
        setState(() {
          if (latestProducts.isNotEmpty || products.isEmpty) {
            products = latestProducts;
          }
          for (final e in [...entries, ...removed]) {
            final updatedProduct = productById[e.input.id];
            if (updatedProduct != null) {
              e.product = updatedProduct;
            }
          }
          lastCosts = initial.lastCosts;
          cash = initial.cash;
          recent = initial.recent;
          inStockByProduct = grouped;
          if (widget.sale) {
            for (final e in entries) {
              if (e.isImei) {
                final available = grouped[e.input.id] ?? const <ImeiUnitView>[];
                final availableIds = {for (final u in available) u.id};
                e.selectedUnitIds.retainWhere(availableIds.contains);
                if (wasInitialLoad &&
                    e.selectedUnitIds.isEmpty &&
                    available.length == 1) {
                  e.selectedUnitIds.add(available.single.id);
                }
              }
            }
          }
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

  Set<String> _allSessionBuyImeis({_DraftEntry? excludingEntry}) {
    final result = <String>{};
    for (final e in entries) {
      if (e == excludingEntry) continue;
      for (final u in e.imeiUnits) {
        result.add(u.imei1);
        if (u.imei2 != null) result.add(u.imei2!);
      }
    }
    return result;
  }

  void select(QueryRow product, {String? preselectImeiUnitId}) {
    final id = product.read<String>('id');
    if (saving || (widget.sale && product.read<int>('quantity') <= 0)) {
      return;
    }
    final existing = entries.where((e) => e.input.id == id).firstOrNull;
    if (existing != null) {
      if (widget.sale &&
          existing.isImei &&
          preselectImeiUnitId != null &&
          !existing.selectedUnitIds.contains(preselectImeiUnitId)) {
        setState(() {
          existing.selectedUnitIds.add(preselectImeiUnitId);
          search.clear();
        });
        FocusScope.of(context).unfocus();
      }
      return;
    }
    ScaffoldMessenger.of(context).clearSnackBars();
    final entry = _DraftEntry(product, widget.sale);
    if (widget.sale && entry.isImei) {
      final units = inStockByProduct[id] ?? const <ImeiUnitView>[];
      if (preselectImeiUnitId != null &&
          units.any((u) => u.id == preselectImeiUnitId)) {
        entry.selectedUnitIds.add(preselectImeiUnitId);
      } else if (units.length == 1) {
        entry.selectedUnitIds.add(units.single.id);
      }
    }
    setState(() {
      entries.add(entry);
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

  Future<bool> _isImeiInStock(String imei15) async =>
      (await ref
          .read(redesignQueriesProvider(widget.db))
          .findActiveImeiUnit(imei15)) !=
      null;

  Future<void> _scanFromSearchBar() async {
    if (saving) return;
    FocusScope.of(context).unfocus();
    final scanned = await ImeiScannerSheet.scanSingle(
      context,
      allowLookupAny15Digit: true,
    );
    if (scanned == null || !mounted) return;
    final queries = ref.read(redesignQueriesProvider(widget.db));
    final unit = await queries.findActiveImeiUnit(scanned);
    if (!mounted) return;
    if (widget.sale) {
      if (unit == null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text(R.imeiNotFound)));
        return;
      }
      var matchedProduct = products
          .where((p) => p.read<String>('id') == unit.productId)
          .firstOrNull;
      if (matchedProduct == null) {
        final refreshed = await queries.products();
        if (!mounted) return;
        setState(() => products = refreshed);
        matchedProduct = refreshed
            .where((p) => p.read<String>('id') == unit.productId)
            .firstOrNull;
      }
      if (matchedProduct == null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text(R.imeiNotFound)));
        return;
      }
      final units = inStockByProduct.putIfAbsent(unit.productId, () => []);
      if (!units.any((u) => u.id == unit.id)) {
        units.add(unit);
      }
      select(matchedProduct, preselectImeiUnitId: unit.id);
    } else {
      if (unit != null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text(R.duplicateImeiInStock)));
        return;
      }
      setState(() => search.text = scanned);
    }
  }

  Future<void> _scanForSellEntry(_DraftEntry entry) async {
    if (saving) return;
    FocusScope.of(context).unfocus();
    final scanned = await ImeiScannerSheet.scanSingle(
      context,
      allowLookupAny15Digit: true,
      title: '${R.scanImei} · ${entry.input.name}',
    );
    if (scanned == null || !mounted) return;
    final unit = await ref
        .read(redesignQueriesProvider(widget.db))
        .findActiveImeiUnit(scanned);
    if (!mounted) return;
    if (unit == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text(R.imeiNotFound)));
      return;
    }
    if (unit.productId != entry.input.id) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'That IMEI belongs to ${unit.productName}, not ${entry.input.name}.',
          ),
        ),
      );
      return;
    }
    setState(() {
      final units = inStockByProduct.putIfAbsent(unit.productId, () => []);
      if (!units.any((u) => u.id == unit.id)) {
        units.add(unit);
      }
      if (!entry.selectedUnitIds.contains(unit.id)) {
        entry.selectedUnitIds.add(unit.id);
      }
    });
  }

  Future<void> _scanForBuyEntry(_DraftEntry entry) async {
    if (saving) return;
    FocusScope.of(context).unfocus();
    final existingImeis = _allSessionBuyImeis();
    final scanned = await ImeiScannerSheet.scanMultiple(
      context,
      condition: entry.condition,
      initialImeis: existingImeis,
      isInStockChecker: _isImeiInStock,
      title: '${R.scanImei} · ${entry.input.name}',
    );
    if (scanned == null || scanned.isEmpty || !mounted) return;
    setState(() {
      final currentSet = _allSessionBuyImeis();
      for (final item in scanned) {
        if (currentSet.add(item.imei)) {
          entry.imeiUnits.add(
            ImeiUnitInput(
              imei1: item.imei,
              condition: entry.condition,
              ptaStatus: entry.condition == ImeiCondition.used
                  ? entry.ptaStatus
                  : null,
              allowLuhnOverride: item.luhnOverridden,
            ),
          );
        }
      }
    });
  }

  Future<void> _addManualImeiForBuyEntry(_DraftEntry entry) async {
    if (saving) return;
    FocusScope.of(context).unfocus();
    final added = await showDialog<ScannedImei>(
      context: context,
      builder: (_) => _ManualImeiDialog(
        title: entry.imeiUnits.isEmpty ? R.addImeiTitle : R.addMoreImeis,
        condition: entry.condition,
        existingImeis: _allSessionBuyImeis(),
        isInStockChecker: _isImeiInStock,
      ),
    );
    if (added == null || !mounted) return;
    setState(() {
      entry.imeiUnits.add(
        ImeiUnitInput(
          imei1: added.imei,
          condition: entry.condition,
          ptaStatus: entry.condition == ImeiCondition.used
              ? entry.ptaStatus
              : null,
          allowLuhnOverride: added.luhnOverridden,
        ),
      );
    });
  }

  Future<void> _editImei2(_DraftEntry entry, int unitIndex) async {
    if (saving) return;
    FocusScope.of(context).unfocus();
    final unit = entry.imeiUnits[unitIndex];
    final existing = _allSessionBuyImeis();
    if (unit.imei2 != null) existing.remove(unit.imei2);
    final result = await showDialog<({String? imei2, bool luhnOverridden})>(
      context: context,
      builder: (_) => _Imei2Dialog(
        imei1: unit.imei1,
        initialImei2: unit.imei2,
        condition: entry.condition,
        existingImeis: existing,
        isInStockChecker: _isImeiInStock,
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      entry.imeiUnits[unitIndex] = unit.copyWith(
        imei2: result.imei2,
        clearImei2: result.imei2 == null,
        allowLuhnOverride:
            !isValidLuhn(unit.imei1) ||
            (result.imei2 != null && result.luhnOverridden),
      );
    });
  }

  ImeiLineProfitSummary? _sellProfitSummary(_DraftEntry entry) {
    if (!widget.sale || !entry.isImei || entry.selectedUnitIds.isEmpty) {
      return null;
    }
    int unitPrice;
    try {
      unitPrice = editableMoney(entry.price.text);
    } catch (_) {
      return null;
    }
    final available = inStockByProduct[entry.input.id] ?? const [];
    final byId = {for (final u in available) u.id: u};
    final selected = [for (final id in entry.selectedUnitIds) ?byId[id]];
    if (selected.length != entry.selectedUnitIds.length) return null;
    return ImeiLineProfitSummary.compute(
      units: selected,
      unitSalePricePaisa: unitPrice,
    );
  }

  String? _draftHelper(SaleDraftView draft) {
    for (final e in entries) {
      if (e.isImei && !widget.sale) {
        if (e.imeiUnits.isEmpty) {
          return 'Add at least 1 IMEI for ${e.input.name}';
        }
        if (e.hasInvalidBoxPackLuhn) {
          return R.imeiInvalidBoxPack;
        }
      }
      if (e.isImei && widget.sale && e.selectedUnitIds.isEmpty) {
        return 'Select at least 1 IMEI for ${e.input.name}';
      }
    }
    if (draft.issue != null) return draft.issue;
    if (_selectedAccount != null) {
      final paid = _effectivePaidPaisa(draft.total);
      if (paid == null) {
        return 'Enter a paid amount between 0 and ${money(draft.total)}.';
      }
      if (!widget.sale && cash != null && paid > cash!) {
        return 'Not enough cash. Available ${money(cash!)}';
      }
    }
    return null;
  }

  Future<void> review() async {
    if (saving) return;
    final draft = mapDraft(
      inputs: inputs,
      sale: widget.sale,
      freight: freight.text,
      cash: cash,
      checkCash: _selectedAccount == null,
    );
    final issue = _draftHelper(draft);
    if (issue != null) return;
    FocusScope.of(context).unfocus();
    setState(() => saving = true);
    final frozen = inputs;
    final profitVisible = ref.read(profitVisibilityProvider);

    final reviewItems = <ReceiptLine>[];
    final itemProfits = <int, ImeiLineProfitSummary>{};
    for (var i = 0; i < draft.lines.length; i++) {
      final base = draft.lines[i];
      final entry = entries[i];
      List<ReceiptImeiDetail> imeiDetails = const [];
      if (entry.isImei) {
        if (widget.sale) {
          final available = inStockByProduct[entry.input.id] ?? const [];
          final byId = {for (final u in available) u.id: u};
          final selected = [for (final id in entry.selectedUnitIds) ?byId[id]];
          imeiDetails = [for (final u in selected) u.toReceiptDetail()];
          if (selected.isNotEmpty) {
            itemProfits[i] = ImeiLineProfitSummary.compute(
              units: selected,
              unitSalePricePaisa: base.unitPrice,
            );
          }
        } else {
          imeiDetails = [
            for (final u in entry.effectiveImeiUnits)
              ReceiptImeiDetail(
                imei1: u.imei1,
                imei2: u.imei2,
                condition: u.condition,
                ptaStatus: u.ptaStatus,
              ),
          ];
        }
      }
      reviewItems.add(
        ReceiptLine(
          name: base.name,
          quantity: base.quantity,
          unitPrice: base.unitPrice,
          amount: base.amount,
          imeiUnits: imeiDetails,
        ),
      );
    }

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
          items: reviewItems,
          itemProfits: itemProfits,
          showProfit: profitVisible,
          accountName: _selectedAccount?.name,
          paidPaisa: _selectedAccount == null
              ? null
              : _effectivePaidPaisa(draft.total),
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
                accountId: _selectedAccount?.id,
                paidPaisa: _selectedAccount == null
                    ? null
                    : _effectivePaidPaisa(draft.total),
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
    final p = context.khata;
    final profitVisible = ref.watch(profitVisibilityProvider);
    final draft = mapDraft(
      inputs: inputs,
      sale: widget.sale,
      freight: freight.text,
      cash: cash,
      checkCash: _selectedAccount == null,
    );
    final draftIssue = _draftHelper(draft);
    final query = search.text.trim().toLowerCase();
    final digitsQuery = normalizeImei(query);
    final addedIds = {for (final e in entries) e.input.id};
    final active = products.where((p) => p.read<int>('active') == 1).toList();
    final available = active
        .where((p) => !addedIds.contains(p.read<String>('id')))
        .toList();
    final results = active.where((prod) {
      final id = prod.read<String>('id');
      final textMatch =
          '${prod.read<String>('name')} ${prod.readNullable<String>('code') ?? ''} ${prod.readNullable<String>('category') ?? ''}'
              .toLowerCase()
              .contains(query);
      if (textMatch) return true;
      if (digitsQuery.isEmpty) return false;
      final units = inStockByProduct[id];
      if (units == null) return false;
      return units.any(
        (u) =>
            u.imei1.contains(digitsQuery) ||
            (u.imei2?.contains(digitsQuery) ?? false),
      );
    }).toList();
    final recents = recent
        .map(
          (id) =>
              available.where((p) => p.read<String>('id') == id).firstOrNull,
        )
        .whereType<QueryRow>()
        .where((p) => !widget.sale || p.read<int>('quantity') > 0)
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
    final extrasTitle = R.moreDetails;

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
                onReview: saving || draftIssue != null ? null : review,
                reviewLabel: widget.sale ? R.reviewSale : R.reviewPurchase,
                helper: draftIssue,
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
                  Material(
                    color: Colors.transparent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTokens.radius),
                      side: BorderSide(color: p.divider),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(AppTokens.radius),
                      onTap: saving ? null : _pickAccount,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: AppTokens.touch,
                        ),
                        child: Padding(
                          padding: const EdgeInsetsDirectional.symmetric(
                            horizontal: AppTokens.compactGap,
                            vertical: 6,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.person_outline,
                                size: 18,
                                color: p.grey,
                              ),
                              const SizedBox(width: AppTokens.innerGap),
                              Expanded(
                                child: Text(
                                  _selectedAccount?.name ??
                                      (widget.sale
                                          ? 'Walk-in (Cash sale)'
                                          : 'Walk-in (Cash purchase)'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: AppTokens.body,
                                    fontWeight: _selectedAccount != null
                                        ? AppTokens.weightMedium
                                        : AppTokens.weightRegular,
                                    color: _selectedAccount != null
                                        ? p.ink
                                        : p.grey,
                                  ),
                                ),
                              ),
                              Icon(
                                Directionality.of(context) == TextDirection.rtl
                                    ? Icons.chevron_left
                                    : Icons.chevron_right,
                                size: 18,
                                color: p.grey,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppTokens.innerGap),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: AppSearchField(
                          compact: true,
                          controller: search,
                          onChanged: (_) => setState(() {}),
                          enabled: !saving,
                        ),
                      ),
                      const SizedBox(width: AppTokens.innerGap),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: p.surface,
                          borderRadius: BorderRadius.circular(AppTokens.radius),
                          border: Border.all(color: p.border),
                        ),
                        child: IconButton(
                          tooltip: R.scanImei,
                          constraints: const BoxConstraints.tightFor(
                            width: AppTokens.touch,
                            height: AppTokens.touch,
                          ),
                          color: p.brandText,
                          onPressed: saving ? null : _scanFromSearchBar,
                          icon: const Icon(Icons.qr_code_scanner),
                        ),
                      ),
                    ],
                  ),
                  if (query.isNotEmpty) ...[
                    if (results.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      ActivityCard(
                        children: [
                          for (final prod in results)
                            ProductResultTile(
                              compact: true,
                              name: prod.read<String>('name'),
                              price: widget.sale
                                  ? prod.read<int>('default_sale_price_paisa')
                                  : _lastCostPaisa(prod.read<String>('id')),
                              stock: prod.read<int>('quantity'),
                              added: addedIds.contains(prod.read<String>('id')),
                              disabled:
                                  widget.sale &&
                                  prod.read<int>('quantity') <= 0,
                              low:
                                  prod.readNullable<int>(
                                        'low_stock_threshold',
                                      ) !=
                                      null &&
                                  prod.read<int>('quantity') <=
                                      prod.read<int>('low_stock_threshold'),
                              onTap: () => select(prod),
                            ),
                        ],
                      ),
                    ],
                    if (results.isEmpty)
                      (widget.sale ||
                              (RegExp(
                                    r'^[\d\s-]+$',
                                  ).hasMatch(search.text.trim()) &&
                                  isValidImeiDigits(
                                    normalizeImei(search.text.trim()),
                                  )))
                          ? const Text(R.noMatches)
                          : TextButton(
                              onPressed: saving ? null : createProduct,
                              child: Text(R.newProduct(search.text.trim())),
                            ),
                  ],
                  if (entries.isEmpty && query.isEmpty) ...[
                    if (recents.isNotEmpty) ...[
                      const Text(R.recentlyUsed),
                      HorizontalEdgeFade(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsetsDirectional.only(end: 24),
                          child: Row(
                            children: [
                              for (final prod in recents)
                                Padding(
                                  padding: const EdgeInsetsDirectional.only(
                                    end: AppTokens.innerGap,
                                  ),
                                  child: ActionChip(
                                    backgroundColor: p.surface,
                                    side: BorderSide(color: p.border),
                                    shape: const StadiumBorder(),
                                    labelStyle: const TextStyle(
                                      fontSize: AppTokens.body,
                                    ),
                                    padding:
                                        const EdgeInsetsDirectional.symmetric(
                                          vertical: 8,
                                        ),
                                    label: Text(prod.read<String>('name')),
                                    onPressed:
                                        saving ||
                                            (widget.sale &&
                                                prod.read<int>('quantity') <= 0)
                                        ? null
                                        : () => select(prod),
                                  ),
                                ),
                            ],
                          ),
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
                          color: p.grey,
                        ),
                      ),
                    ),
                  ],
                  if (entries.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text(
                      'ITEMS · ${entries.length}',
                      style: VisualTokens.micro.copyWith(color: p.grey),
                    ),
                    const SizedBox(height: 8),
                    ActivityCard(
                      children: [
                        for (final e in entries) ...[
                          if (e != entries.first)
                            const Divider(height: VisualTokens.hairline),
                          if (e.isImei && !widget.sale)
                            _ImeiBuyLineCard(
                              key: ValueKey(e.input.id),
                              entry: e,
                              saving: saving,
                              lastCost: lastCosts[e.input.id],
                              total: lineAmount(e),
                              onChanged: () => setState(() {}),
                              onConditionChanged: (next) {
                                setState(() {
                                  e.condition = next;
                                  if (next == ImeiCondition.boxPack) {
                                    e.ptaStatus = null;
                                  }
                                });
                              },
                              onPtaChanged: (next) {
                                setState(() {
                                  e.ptaStatus = e.ptaStatus == next
                                      ? null
                                      : next;
                                });
                              },
                              onAddManual: () => _addManualImeiForBuyEntry(e),
                              onScan: () => _scanForBuyEntry(e),
                              onEditImei2: (idx) => _editImei2(e, idx),
                              onRemoveImei: (idx) =>
                                  setState(() => e.imeiUnits.removeAt(idx)),
                              onRemoveEntry: saving ? null : () => remove(e),
                            )
                          else if (e.isImei && widget.sale)
                            _ImeiSellLineCard(
                              key: ValueKey(e.input.id),
                              entry: e,
                              saving: saving,
                              units: inStockByProduct[e.input.id] ?? const [],
                              total: lineAmount(e),
                              profitSummary: _sellProfitSummary(e),
                              profitVisible: profitVisible,
                              onChanged: () => setState(() {}),
                              onToggleUnit: (unitId) {
                                setState(() {
                                  if (e.selectedUnitIds.contains(unitId)) {
                                    e.selectedUnitIds.remove(unitId);
                                  } else {
                                    e.selectedUnitIds.add(unitId);
                                  }
                                });
                              },
                              onScan: () => _scanForSellEntry(e),
                              onRemoveEntry: saving ? null : () => remove(e),
                            )
                          else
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
                    if (_selectedAccount != null) ...[
                      const SizedBox(height: AppTokens.innerGap),
                      SurfaceCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Builder(
                              builder: (_) {
                                if (!_paidNowEdited) {
                                  final expected = draft.total > 0
                                      ? money(
                                          draft.total,
                                        ).replaceFirst('PKR ', '')
                                      : '';
                                  if (_paidNow.text != expected) {
                                    _paidNow.value = TextEditingValue(
                                      text: expected,
                                      selection: TextSelection.collapsed(
                                        offset: expected.length,
                                      ),
                                    );
                                  }
                                }
                                return TextField(
                                  controller: _paidNow,
                                  enabled: !saving,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                  onChanged: (_) =>
                                      setState(() => _paidNowEdited = true),
                                  decoration: const InputDecoration(
                                    labelText: 'Paid now',
                                    prefixText: 'PKR ',
                                    hintText: '0',
                                    border: OutlineInputBorder(),
                                  ),
                                );
                              },
                            ),
                            const SizedBox(height: AppTokens.innerGap),
                            Wrap(
                              spacing: AppTokens.innerGap,
                              runSpacing: AppTokens.innerGap,
                              children: [
                                ChoiceChip(
                                  label: const Text('Full cash'),
                                  selected:
                                      _effectivePaidPaisa(draft.total) ==
                                      draft.total,
                                  onSelected: saving
                                      ? null
                                      : (_) => setState(() {
                                          _paidNowEdited = false;
                                          _paidNow.text = draft.total > 0
                                              ? money(
                                                  draft.total,
                                                ).replaceFirst('PKR ', '')
                                              : '';
                                        }),
                                ),
                                ChoiceChip(
                                  label: const Text('Full udhaar'),
                                  selected:
                                      _paidNowEdited &&
                                      _effectivePaidPaisa(draft.total) == 0,
                                  onSelected: saving
                                      ? null
                                      : (_) => setState(() {
                                          _paidNowEdited = true;
                                          _paidNow.text = '0';
                                        }),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Builder(
                              builder: (_) {
                                final paid = _effectivePaidPaisa(draft.total);
                                final onAccount = paid == null
                                    ? null
                                    : draft.total - paid;
                                return Text(
                                  onAccount == null
                                      ? 'Enter a valid paid amount'
                                      : 'On account: ${money(onAccount)}',
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(
                                        color: (onAccount ?? 0) > 0
                                            ? (widget.sale ? p.green : p.error)
                                            : p.grey,
                                        fontWeight: AppTokens.weightMedium,
                                      ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                  const SizedBox(height: 8),
                  ExpansionTile(
                    minTileHeight: 48,
                    tilePadding: const EdgeInsetsDirectional.symmetric(
                      horizontal: 4,
                    ),
                    iconColor: p.grey,
                    collapsedIconColor: p.grey,
                    title: Wrap(
                      spacing: AppTokens.innerGap,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          extrasTitle,
                          style: TextStyle(
                            fontSize: AppTokens.body,
                            color: p.grey,
                          ),
                        ),
                        if (filledExtras > 0)
                          Container(
                            padding: const EdgeInsetsDirectional.symmetric(
                              horizontal: AppTokens.innerGap,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: p.info,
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
                                    color: p.violet,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '$filledExtras filled',
                                  style: TextStyle(
                                    fontSize: AppTokens.caption,
                                    fontWeight: AppTokens.weightMedium,
                                    color: p.violet,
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

class _ImeiBuyLineCard extends StatelessWidget {
  const _ImeiBuyLineCard({
    super.key,
    required this.entry,
    required this.saving,
    required this.lastCost,
    required this.total,
    required this.onChanged,
    required this.onConditionChanged,
    required this.onPtaChanged,
    required this.onAddManual,
    required this.onScan,
    required this.onEditImei2,
    required this.onRemoveImei,
    required this.onRemoveEntry,
  });

  final _DraftEntry entry;
  final bool saving;
  final String? lastCost;
  final int? total;
  final VoidCallback onChanged;
  final ValueChanged<ImeiCondition> onConditionChanged;
  final ValueChanged<PtaStatus> onPtaChanged;
  final VoidCallback onAddManual;
  final VoidCallback onScan;
  final ValueChanged<int> onEditImei2;
  final ValueChanged<int> onRemoveImei;
  final VoidCallback? onRemoveEntry;

  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    final large =
        MediaQuery.textScalerOf(context).scale(1) >
        AppTokens.largeTextThreshold;
    final conditionSummary =
        entry.condition == ImeiCondition.used && entry.ptaStatus != null
        ? '${entry.condition.label} · ${entry.ptaStatus!.label}'
        : entry.condition.label;

    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  entry.input.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: VisualTokens.title15.copyWith(color: p.ink),
                ),
              ),
              if (!large) ...[
                const SizedBox(width: AppTokens.innerGap),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width / 3,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerEnd,
                    child: StockTag(R.inStock(entry.input.stock)),
                  ),
                ),
              ],
              IconButton(
                constraints: const BoxConstraints.tightFor(
                  width: AppTokens.touch,
                  height: AppTokens.touch,
                ),
                padding: EdgeInsets.zero,
                iconSize: 20,
                color: p.grey,
                tooltip: R.remove(entry.input.name),
                onPressed: onRemoveEntry,
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
          if (large) ...[
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: StockTag(R.inStock(entry.input.stock)),
              ),
            ),
            const SizedBox(height: AppTokens.fieldInset),
          ],
          Row(
            children: [
              Expanded(
                child: Text(
                  '${R.unitsCount(entry.imeiUnits.length)} · $conditionSummary',
                  style: TextStyle(
                    fontSize: AppTokens.caption,
                    color: p.grey,
                    fontWeight: AppTokens.weightMedium,
                  ),
                ),
              ),
              if (total != null) ...[
                const SizedBox(width: AppTokens.innerGap),
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: AppTokens.activityAmountWidth,
                  ),
                  child: AmountText(
                    total!,
                    currency: '',
                    numberStyle: VisualTokens.numRow,
                    rowCurrency: true,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: AppTokens.innerGap),
          Wrap(
            spacing: AppTokens.innerGap,
            runSpacing: AppTokens.fieldInset,
            children: [
              for (final cond in ImeiCondition.values)
                ChoiceChip(
                  label: Text(cond.label),
                  selected: entry.condition == cond,
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  selectedColor: p.info,
                  checkmarkColor: p.brandText,
                  labelStyle: TextStyle(
                    fontSize: AppTokens.caption,
                    fontWeight: AppTokens.weightMedium,
                    color: entry.condition == cond ? p.brandText : p.ink,
                  ),
                  onSelected: saving ? null : (_) => onConditionChanged(cond),
                ),
            ],
          ),
          if (entry.condition == ImeiCondition.used) ...[
            const SizedBox(height: AppTokens.fieldInset),
            Wrap(
              spacing: AppTokens.innerGap,
              runSpacing: AppTokens.fieldInset,
              children: [
                for (final status in PtaStatus.values)
                  ChoiceChip(
                    label: Text(status.label),
                    selected: entry.ptaStatus == status,
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    selectedColor: p.amberTint,
                    checkmarkColor: p.amber,
                    labelStyle: TextStyle(
                      fontSize: AppTokens.caption,
                      fontWeight: AppTokens.weightMedium,
                      color: entry.ptaStatus == status ? p.amber : p.ink,
                    ),
                    onSelected: saving ? null : (_) => onPtaChanged(status),
                  ),
              ],
            ),
          ],
          const SizedBox(height: AppTokens.innerGap),
          TradePriceField(
            controller: entry.price,
            enabled: !saving,
            onChanged: (_) => onChanged(),
            label: R.costPerPiece,
            formatter: const MoneyInputFormatter(),
          ),
          if (lastCost != null) ...[
            const SizedBox(height: AppTokens.fieldInset),
            Text(
              R.lastCost(lastCost!),
              style: TextStyle(fontSize: AppTokens.caption, color: p.grey),
            ),
          ],
          const SizedBox(height: AppTokens.innerGap),
          Row(
            children: [
              Expanded(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: AppTokens.touch),
                  child: OutlinedButton.icon(
                    onPressed: saving ? null : onAddManual,
                    icon: const Icon(Icons.add, size: 18),
                    label: Text(
                      entry.imeiUnits.isEmpty ? R.imeiButton : R.addMoreImeis,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppTokens.innerGap),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: p.info,
                  borderRadius: BorderRadius.circular(AppTokens.radius),
                ),
                child: IconButton(
                  tooltip: R.scanImei,
                  constraints: const BoxConstraints.tightFor(
                    width: AppTokens.touch,
                    height: AppTokens.touch,
                  ),
                  color: p.brandText,
                  onPressed: saving ? null : onScan,
                  icon: const Icon(Icons.qr_code_scanner),
                ),
              ),
            ],
          ),
          if (entry.hasInvalidBoxPackLuhn) ...[
            const SizedBox(height: AppTokens.innerGap),
            const InfoBanner(R.imeiInvalidBoxPack, error: true),
          ],
          if (entry.imeiUnits.isNotEmpty) ...[
            const SizedBox(height: AppTokens.innerGap),
            Container(
              decoration: BoxDecoration(
                color: p.canvas,
                borderRadius: BorderRadius.circular(AppTokens.radius),
                border: Border.all(color: p.border),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 220),
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsetsDirectional.symmetric(
                    horizontal: AppTokens.innerGap,
                    vertical: AppTokens.fieldInset,
                  ),
                  itemCount: entry.imeiUnits.length,
                  separatorBuilder: (_, _) =>
                      const Divider(height: VisualTokens.hairline),
                  itemBuilder: (context, index) {
                    final u = entry.imeiUnits[index];
                    final valid1 = isValidLuhn(u.imei1);
                    final valid2 = u.imei2 == null || isValidLuhn(u.imei2!);
                    final allValid = valid1 && valid2;
                    final badgeColor = allValid
                        ? p.green
                        : entry.condition == ImeiCondition.boxPack
                        ? p.error
                        : p.amber;
                    final badgeIcon = allValid
                        ? Icons.check_circle_outline
                        : entry.condition == ImeiCondition.boxPack
                        ? Icons.error_outline
                        : Icons.warning_amber_rounded;
                    final imeiText = Text(
                      '${index + 1}. ${u.imei1}',
                      softWrap: false,
                      style: VisualTokens.numRow.copyWith(
                        fontSize: AppTokens.body,
                        color: p.ink,
                      ),
                    );
                    final actions = Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextButton(
                          style: TextButton.styleFrom(
                            minimumSize: const Size(
                              AppTokens.touch,
                              AppTokens.touch,
                            ),
                            padding: const EdgeInsetsDirectional.symmetric(
                              horizontal: AppTokens.innerGap,
                            ),
                          ),
                          onPressed: saving ? null : () => onEditImei2(index),
                          child: Text(
                            u.imei2 == null ? R.addImei2 : R.editImei2,
                            style: const TextStyle(fontSize: AppTokens.caption),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Remove IMEI ${u.imei1}',
                          constraints: const BoxConstraints.tightFor(
                            width: AppTokens.touch,
                            height: AppTokens.touch,
                          ),
                          iconSize: 18,
                          color: p.grey,
                          onPressed: saving ? null : () => onRemoveImei(index),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    );
                    return Padding(
                      padding: const EdgeInsetsDirectional.symmetric(
                        vertical: 2,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (large) ...[
                            Row(
                              children: [
                                Expanded(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: AlignmentDirectional.centerStart,
                                    child: imeiText,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Icon(badgeIcon, size: 16, color: badgeColor),
                              ],
                            ),
                            if (u.imei2 != null)
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: AlignmentDirectional.centerStart,
                                child: Text(
                                  'IMEI 2: ${u.imei2}',
                                  style: VisualTokens.numRow.copyWith(
                                    fontSize: AppTokens.caption,
                                    color: p.grey,
                                  ),
                                ),
                              ),
                            Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: actions,
                            ),
                          ] else
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Flexible(
                                            child: FittedBox(
                                              fit: BoxFit.scaleDown,
                                              alignment: AlignmentDirectional
                                                  .centerStart,
                                              child: imeiText,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Icon(
                                            badgeIcon,
                                            size: 16,
                                            color: badgeColor,
                                          ),
                                        ],
                                      ),
                                      if (u.imei2 != null)
                                        FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment:
                                              AlignmentDirectional.centerStart,
                                          child: Text(
                                            'IMEI 2: ${u.imei2}',
                                            style: VisualTokens.numRow.copyWith(
                                              fontSize: AppTokens.caption,
                                              color: p.grey,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                actions,
                              ],
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ImeiSellLineCard extends StatelessWidget {
  const _ImeiSellLineCard({
    super.key,
    required this.entry,
    required this.saving,
    required this.units,
    required this.total,
    required this.profitSummary,
    required this.profitVisible,
    required this.onChanged,
    required this.onToggleUnit,
    required this.onScan,
    required this.onRemoveEntry,
  });

  final _DraftEntry entry;
  final bool saving;
  final List<ImeiUnitView> units;
  final int? total;
  final ImeiLineProfitSummary? profitSummary;
  final bool profitVisible;
  final VoidCallback onChanged;
  final ValueChanged<String> onToggleUnit;
  final VoidCallback onScan;
  final VoidCallback? onRemoveEntry;

  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    final large =
        MediaQuery.textScalerOf(context).scale(1) >
        AppTokens.largeTextThreshold;

    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  entry.input.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: VisualTokens.title15.copyWith(color: p.ink),
                ),
              ),
              if (!large) ...[
                const SizedBox(width: AppTokens.fieldInset),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width / 3,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerEnd,
                    child: StockTag(R.inStock(units.length)),
                  ),
                ),
              ],
              IconButton(
                tooltip: R.scanImei,
                constraints: const BoxConstraints.tightFor(
                  width: AppTokens.touch,
                  height: AppTokens.touch,
                ),
                padding: EdgeInsets.zero,
                iconSize: 20,
                color: p.brandText,
                onPressed: saving ? null : onScan,
                icon: const Icon(Icons.qr_code_scanner),
              ),
              IconButton(
                constraints: const BoxConstraints.tightFor(
                  width: AppTokens.touch,
                  height: AppTokens.touch,
                ),
                padding: EdgeInsets.zero,
                iconSize: 20,
                color: p.grey,
                tooltip: R.remove(entry.input.name),
                onPressed: onRemoveEntry,
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
          if (large) ...[
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: StockTag(R.inStock(units.length)),
              ),
            ),
          ],
          const SizedBox(height: AppTokens.fieldInset),
          if (large) ...[
            TradePriceField(
              controller: entry.price,
              enabled: !saving,
              onChanged: (_) => onChanged(),
              label: R.price,
              formatter: const MoneyInputFormatter(),
            ),
            if (total != null) ...[
              const SizedBox(height: AppTokens.fieldInset),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: AmountText(
                  total!,
                  numberStyle: VisualTokens.numRow,
                  rowCurrency: true,
                ),
              ),
            ],
          ] else
            Row(
              children: [
                Expanded(
                  child: TradePriceField(
                    controller: entry.price,
                    enabled: !saving,
                    onChanged: (_) => onChanged(),
                    label: R.price,
                    formatter: const MoneyInputFormatter(),
                  ),
                ),
                if (total != null) ...[
                  const SizedBox(width: AppTokens.compactGap),
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 64,
                      maxWidth: AppTokens.activityAmountWidth,
                    ),
                    child: AmountText(
                      total!,
                      numberStyle: VisualTokens.numRow,
                      rowCurrency: true,
                    ),
                  ),
                ],
              ],
            ),
          const SizedBox(height: AppTokens.innerGap),
          Text(
            '${R.selectImeisToSell} (${entry.selectedUnitIds.length}/${units.length})',
            style: TextStyle(
              fontSize: AppTokens.caption,
              color: p.grey,
              fontWeight: AppTokens.weightMedium,
            ),
          ),
          const SizedBox(height: AppTokens.fieldInset),
          if (units.isEmpty)
            Text(
              R.noInStockImeis,
              style: TextStyle(fontSize: AppTokens.caption, color: p.error),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 180),
              child: SingleChildScrollView(
                child: Wrap(
                  spacing: AppTokens.innerGap,
                  runSpacing: AppTokens.fieldInset,
                  children: [
                    for (final u in units)
                      FilterChip(
                        selected: entry.selectedUnitIds.contains(u.id),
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
                              color: entry.selectedUnitIds.contains(u.id)
                                  ? p.brandText
                                  : p.ink,
                            ),
                          ),
                        ),
                        onSelected: saving ? null : (_) => onToggleUnit(u.id),
                      ),
                  ],
                ),
              ),
            ),
          if (profitSummary case final summary?) ...[
            const SizedBox(height: AppTokens.fieldInset),
            Text(
              profitVisible
                  ? '${R.saleCostLabel} ${money(summary.totalCostPaisa)} · ${R.saleProfitLabel} ${summary.profitPaisa >= 0 ? '+' : ''}${money(summary.profitPaisa)}'
                  : '${R.saleCostLabel} ${R.hiddenProfit} · ${R.saleProfitLabel} ${R.hiddenProfit}',
              style: TextStyle(
                fontSize: AppTokens.caption,
                color: !profitVisible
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

class _ManualImeiDialog extends StatefulWidget {
  const _ManualImeiDialog({
    required this.title,
    required this.condition,
    required this.existingImeis,
    required this.isInStockChecker,
  });

  final String title;
  final ImeiCondition condition;
  final Set<String> existingImeis;
  final Future<bool> Function(String imei15) isInStockChecker;

  @override
  State<_ManualImeiDialog> createState() => _ManualImeiDialogState();
}

class _ManualImeiDialogState extends State<_ManualImeiDialog> {
  final _controller = TextEditingController();
  bool _checking = false;
  String? _error;
  bool _canOverrideLuhn = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit({bool overrideLuhn = false}) async {
    if (_checking) return;
    final inspected = inspectImei(_controller.text);
    if (!inspected.validDigits) {
      setState(() {
        _error = R.enterImeiManual;
        _canOverrideLuhn = false;
      });
      return;
    }
    if (widget.existingImeis.contains(inspected.normalized)) {
      setState(() {
        _error = R.duplicateImeiSession;
        _canOverrideLuhn = false;
      });
      return;
    }
    setState(() {
      _checking = true;
      _error = null;
      _canOverrideLuhn = false;
    });
    try {
      final inStock = await widget.isInStockChecker(inspected.normalized);
      if (!mounted) return;
      if (inStock) {
        setState(() => _error = R.duplicateImeiInStock);
        return;
      }
      if (!inspected.validLuhn) {
        if (widget.condition == ImeiCondition.boxPack) {
          setState(() => _error = R.imeiInvalidBoxPack);
          return;
        }
        if (!overrideLuhn) {
          setState(() {
            _error = R.imeiInvalidUsedWarning;
            _canOverrideLuhn = true;
          });
          return;
        }
      }
      Navigator.pop(
        context,
        ScannedImei(
          imei: inspected.normalized,
          luhnOverridden: !inspected.validLuhn,
        ),
      );
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    final inspected = inspectImei(_controller.text);
    final boxPackInvalidLuhn =
        widget.condition == ImeiCondition.boxPack &&
        inspected.validDigits &&
        !inspected.validLuhn;
    final effectiveError =
        _error ?? (boxPackInvalidLuhn ? R.imeiInvalidBoxPack : null);
    final disableAdd =
        _checking ||
        !inspected.validDigits ||
        _error != null ||
        (widget.condition == ImeiCondition.boxPack && !inspected.validLuhn);
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _controller,
              autofocus: true,
              enabled: !_checking,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(15),
              ],
              onChanged: (_) => setState(() {
                _error = null;
                _canOverrideLuhn = false;
              }),
              onSubmitted: (_) => _submit(),
              style: VisualTokens.numRow.copyWith(color: p.ink),
              decoration: InputDecoration(
                labelText: R.enterImeiManual,
                helperText: R.imeiDigitsCount(inspected.normalized.length),
              ),
            ),
            if (effectiveError != null) ...[
              const SizedBox(height: AppTokens.innerGap),
              InfoBanner(
                effectiveError,
                warning: _canOverrideLuhn,
                error: !_canOverrideLuhn,
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _checking ? null : () => Navigator.pop(context),
          child: const Text(R.backToEdit),
        ),
        if (_canOverrideLuhn)
          FilledButton(
            onPressed: _checking ? null : () => _submit(overrideLuhn: true),
            child: const Text(R.useAnyway),
          )
        else
          FilledButton(
            onPressed: disableAdd ? null : _submit,
            child: const Text(R.addAction),
          ),
      ],
    );
  }
}

class _Imei2Dialog extends StatefulWidget {
  const _Imei2Dialog({
    required this.imei1,
    required this.initialImei2,
    required this.condition,
    required this.existingImeis,
    required this.isInStockChecker,
  });

  final String imei1;
  final String? initialImei2;
  final ImeiCondition condition;
  final Set<String> existingImeis;
  final Future<bool> Function(String imei15) isInStockChecker;

  @override
  State<_Imei2Dialog> createState() => _Imei2DialogState();
}

class _Imei2DialogState extends State<_Imei2Dialog> {
  late final _controller = TextEditingController(
    text: widget.initialImei2 ?? '',
  );
  bool _checking = false;
  String? _error;
  bool _canOverrideLuhn = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit({bool overrideLuhn = false}) async {
    if (_checking) return;
    final cleaned = normalizeImei(_controller.text);
    if (cleaned.isEmpty) {
      Navigator.pop(context, (imei2: null, luhnOverridden: false));
      return;
    }
    final inspected = inspectImei(cleaned);
    if (!inspected.validDigits) {
      setState(() {
        _error = 'IMEI 2 must be exactly 15 digits.';
        _canOverrideLuhn = false;
      });
      return;
    }
    if (inspected.normalized == widget.imei1) {
      setState(() {
        _error = 'IMEI 2 must be different from IMEI 1.';
        _canOverrideLuhn = false;
      });
      return;
    }
    if (widget.existingImeis.contains(inspected.normalized)) {
      setState(() {
        _error = R.duplicateImeiSession;
        _canOverrideLuhn = false;
      });
      return;
    }
    setState(() {
      _checking = true;
      _error = null;
      _canOverrideLuhn = false;
    });
    try {
      final inStock = await widget.isInStockChecker(inspected.normalized);
      if (!mounted) return;
      if (inStock) {
        setState(() => _error = R.duplicateImeiInStock);
        return;
      }
      if (!inspected.validLuhn) {
        if (widget.condition == ImeiCondition.boxPack) {
          setState(() => _error = R.imeiInvalidBoxPack);
          return;
        }
        if (!overrideLuhn) {
          setState(() {
            _error = R.imeiInvalidUsedWarning;
            _canOverrideLuhn = true;
          });
          return;
        }
      }
      Navigator.pop(context, (
        imei2: inspected.normalized,
        luhnOverridden: !inspected.validLuhn,
      ));
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    final cleaned = normalizeImei(_controller.text);
    final digits = cleaned.length;
    final inspected = inspectImei(cleaned);
    String? liveError;
    if (cleaned.isNotEmpty && inspected.validDigits) {
      if (inspected.normalized == widget.imei1) {
        liveError = 'IMEI 2 must be different from IMEI 1.';
      } else if (widget.condition == ImeiCondition.boxPack &&
          !inspected.validLuhn) {
        liveError = R.imeiInvalidBoxPack;
      }
    }
    final effectiveError = _error ?? liveError;
    final canSubmit =
        !_checking &&
        _error == null &&
        liveError == null &&
        (cleaned.isEmpty ||
            (inspected.validDigits &&
                (widget.condition != ImeiCondition.boxPack ||
                    inspected.validLuhn)));
    return AlertDialog(
      title: const Text(R.imei2Label),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'IMEI 1: ${widget.imei1}',
              style: VisualTokens.numRow.copyWith(
                fontSize: AppTokens.caption,
                color: p.grey,
              ),
            ),
            const SizedBox(height: AppTokens.innerGap),
            TextField(
              controller: _controller,
              autofocus: true,
              enabled: !_checking,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(15),
              ],
              onChanged: (_) => setState(() {
                _error = null;
                _canOverrideLuhn = false;
              }),
              onSubmitted: (_) => _submit(),
              style: VisualTokens.numRow.copyWith(color: p.ink),
              decoration: InputDecoration(
                labelText: R.imei2Label,
                helperText: R.imeiDigitsCount(digits),
              ),
            ),
            if (effectiveError != null) ...[
              const SizedBox(height: AppTokens.innerGap),
              InfoBanner(
                effectiveError,
                warning: _canOverrideLuhn,
                error: !_canOverrideLuhn,
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (widget.initialImei2 != null)
          TextButton(
            onPressed: _checking
                ? null
                : () => Navigator.pop(context, (
                    imei2: null,
                    luhnOverridden: false,
                  )),
            child: const Text(R.clearSelection),
          ),
        TextButton(
          onPressed: _checking ? null : () => Navigator.pop(context),
          child: const Text(R.backToEdit),
        ),
        if (_canOverrideLuhn)
          FilledButton(
            onPressed: _checking ? null : () => _submit(overrideLuhn: true),
            child: const Text(R.useAnyway),
          )
        else
          FilledButton(
            onPressed: canSubmit ? _submit : null,
            child: const Text(R.done),
          ),
      ],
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
    child: _TradeSavedView(db: db, sale: sale, id: id),
  );
}

class _TradeSavedView extends ConsumerStatefulWidget {
  const _TradeSavedView({
    required this.db,
    required this.sale,
    required this.id,
  });
  final ShopDatabase db;
  final bool sale;
  final String id;
  @override
  ConsumerState<_TradeSavedView> createState() => _TradeSavedViewState();
}

class _TradeSavedViewState extends ConsumerState<_TradeSavedView> {
  final boundaryKey = GlobalKey();
  bool sharing = false;
  String? error;

  Future<void> _share({bool asText = false}) async {
    if (sharing) return;
    setState(() {
      sharing = true;
      error = null;
    });
    final result = await shareReceiptAction(
      ref: ref,
      db: widget.db,
      transactionId: widget.id,
      boundaryKey: boundaryKey,
      asText: asText,
      isMounted: () => mounted,
    );
    if (mounted) {
      setState(() {
        error = result;
        sharing = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final record = (db: widget.db, id: widget.id);
    final receiptAsync = widget.sale
        ? ref.watch(receiptDataProvider(record))
        : null;
    final receipt = receiptAsync?.asData?.value;
    return PopScope(
      canPop: !sharing,
      child: KhataScaffold(
        title: widget.sale ? R.saleSaved : R.purchaseSaved,
        body: widget.sale
            ? receiptAsync!.when(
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
                          onPressed: () =>
                              ref.invalidate(receiptDataProvider(record)),
                          child: const Text(R.retry),
                        ),
                      ],
                    ),
                  ),
                ),
                data: (value) => ReceiptPreview(
                  receipt: value,
                  captureKey: boundaryKey,
                  capture: sharing,
                ),
              )
            : ref
                  .watch(transactionDetailProvider(record))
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
                                transactionDetailProvider(record),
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
            if (widget.sale) ...[
              if (error != null) InfoBanner(error!, error: true),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: AppTokens.touch),
                child: FilledButton(
                  onPressed: sharing || receipt == null || receipt.cancelled
                      ? null
                      : _share,
                  child: const Text(R.shareReceipt),
                ),
              ),
              const SizedBox(height: AppTokens.innerGap),
            ],
            OutlinedButton(
              onPressed: sharing
                  ? null
                  : () async {
                      final products = await ref
                          .read(redesignQueriesProvider(widget.db))
                          .products();
                      if (context.mounted) {
                        Navigator.pushReplacement<void, void>(
                          context,
                          MaterialPageRoute(
                            builder: (_) => TradePage(
                              db: widget.db,
                              sale: widget.sale,
                              products: products,
                            ),
                          ),
                        );
                      }
                    },
              child: Text(widget.sale ? R.newSale : R.newPurchase),
            ),
            const SizedBox(height: AppTokens.innerGap),
            Row(
              mainAxisAlignment: widget.sale
                  ? MainAxisAlignment.spaceEvenly
                  : MainAxisAlignment.center,
              children: [
                if (widget.sale)
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: AppTokens.touch,
                    ),
                    child: TextButton(
                      onPressed: sharing || receipt == null || receipt.cancelled
                          ? null
                          : () => _share(asText: true),
                      child: const Text(R.shareAsText),
                    ),
                  ),
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: AppTokens.touch),
                  child: TextButton(
                    onPressed: sharing
                        ? null
                        : () {
                            ref.read(homeNavigationProvider.notifier).request();
                            Navigator.popUntil(context, (r) => r.isFirst);
                          },
                    child: const Text(R.done),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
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
  TrackingMode trackingMode = TrackingMode.quantity;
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
            trackingMode: trackingMode,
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
  Widget build(BuildContext context) {
    final p = context.khata;
    return PopScope(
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
          const SizedBox(height: AppTokens.compactGap),
          Text(
            R.trackingMode,
            style: VisualTokens.title15.copyWith(color: p.ink),
          ),
          const SizedBox(height: AppTokens.innerGap),
          Wrap(
            spacing: AppTokens.innerGap,
            runSpacing: AppTokens.innerGap,
            children: [
              for (final mode in TrackingMode.values)
                ChoiceChip(
                  label: Text(mode.label),
                  selected: trackingMode == mode,
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  selectedColor: p.info,
                  checkmarkColor: p.brandText,
                  labelStyle: TextStyle(
                    fontSize: AppTokens.body,
                    fontWeight: AppTokens.weightMedium,
                    color: trackingMode == mode ? p.brandText : p.ink,
                  ),
                  onSelected: saving
                      ? null
                      : (_) => setState(() => trackingMode = mode),
                ),
            ],
          ),
          if (error != null) ...[
            const SizedBox(height: AppTokens.compactGap),
            InfoBanner(error!, error: true),
          ],
          const SizedBox(height: AppTokens.compactGap),
        ],
      ),
    );
  }
}

class _TradeAccountPickerSheet extends StatefulWidget {
  const _TradeAccountPickerSheet({
    required this.db,
    required this.sale,
    required this.accounts,
    this.selectedId,
  });

  final ShopDatabase db;
  final bool sale;
  final List<AccountSummary> accounts;
  final String? selectedId;

  @override
  State<_TradeAccountPickerSheet> createState() =>
      _TradeAccountPickerSheetState();
}

class _TradeAccountPickerSheetState extends State<_TradeAccountPickerSheet> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _addNew() async {
    final createdId = await showAddEditAccountSheet(context, db: widget.db);
    if (createdId == null || !mounted) return;
    final created = await widget.db.getAccount(createdId);
    if (mounted && created != null) {
      Navigator.pop(context, created);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    final q = _search.text.trim().toLowerCase();
    final filtered = widget.accounts.where((a) {
      if (q.isEmpty) return true;
      return a.normalizedName.contains(q) ||
          (a.phone?.toLowerCase().contains(q) ?? false);
    }).toList();

    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        AppTokens.gap,
        AppTokens.gap,
        AppTokens.gap,
        MediaQuery.viewInsetsOf(context).bottom + AppTokens.gap,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Select account',
                  style: VisualTokens.sectionTitle.copyWith(color: p.ink),
                ),
              ),
              TextButton.icon(
                onPressed: _addNew,
                style: TextButton.styleFrom(
                  minimumSize: const Size(AppTokens.touch, AppTokens.touch),
                ),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('New'),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.innerGap),
          TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              hintText: 'Search name or phone',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: AppTokens.innerGap),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  leading: const Icon(Icons.storefront_outlined),
                  title: Text(
                    widget.sale
                        ? 'Walk-in (Cash sale)'
                        : 'Walk-in (Cash purchase)',
                  ),
                  trailing: widget.selectedId == null
                      ? Icon(Icons.check, color: p.violet)
                      : null,
                  onTap: () => Navigator.pop(context, 'walk_in'),
                ),
                const Divider(height: 1),
                for (final account in filtered) ...[
                  ListTile(
                    leading: const Icon(Icons.person_outline),
                    title: Text(account.name),
                    subtitle: account.balancePaisa == 0
                        ? const Text('Settled')
                        : Text(
                            account.balancePaisa > 0
                                ? "You'll get ${money(account.balancePaisa)}"
                                : "You'll give ${money(-account.balancePaisa)}",
                          ),
                    trailing: widget.selectedId == account.id
                        ? Icon(Icons.check, color: p.violet)
                        : null,
                    onTap: () => Navigator.pop(context, account),
                  ),
                  const Divider(height: 1),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
