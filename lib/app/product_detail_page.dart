import 'package:drift/drift.dart' show QueryRow;
import 'package:flutter/material.dart';

import '../core/finance.dart';
import '../data/shop_database.dart';
import '../l10n/redesign_strings.dart';
import 'cash_page.dart';
import 'design.dart';
import 'existing_stock_page.dart';
import 'ledger_events.dart';
import 'product_card.dart';
import 'product_page.dart';
import 'redesign_models.dart';
import 'trade_page.dart';

class ProductDetailPage extends StatefulWidget {
  const ProductDetailPage({
    super.key,
    required this.db,
    required this.product,
    required this.products,
  });
  final ShopDatabase db;
  final QueryRow product;
  final List<QueryRow> products;

  @override
  State<ProductDetailPage> createState() => _ProductDetailPageState();
}

class _ProductDetailPageState extends State<ProductDetailPage> {
  late QueryRow product = widget.product;
  late List<QueryRow> products = widget.products;
  ShopDatabase get db => widget.db;
  bool updating = false;
  String? error;
  List<ImeiUnitView> inStockUnits = const [];

  bool get isImei =>
      product.data.containsKey('tracking_mode') &&
      TrackingMode.tryFromSql(product.readNullable<String>('tracking_mode')) ==
          TrackingMode.imei;

  @override
  void initState() {
    super.initState();
    if (isImei) {
      _loadImeiUnits();
    }
  }

  Future<void> _loadImeiUnits() async {
    try {
      final units = await RedesignQueries(
        db,
      ).inStockImeiUnits(product.read<String>('id'));
      if (mounted) {
        setState(() => inStockUnits = units);
      }
    } catch (_) {
      // Retain existing units snapshot if a background read fails.
    }
  }

  Future<void> refresh() async {
    if (!mounted) return;
    try {
      final updated = await db.products();
      if (!mounted) return;
      final currentId = product.read<String>('id');
      final next = updated
          .where((p) => p.read<String>('id') == currentId)
          .firstOrNull;
      if (next == null) {
        Navigator.pop(context);
        return;
      }
      final nextIsImei =
          next.data.containsKey('tracking_mode') &&
          TrackingMode.tryFromSql(next.readNullable<String>('tracking_mode')) ==
              TrackingMode.imei;
      final units = nextIsImei
          ? await RedesignQueries(db).inStockImeiUnits(next.read<String>('id'))
          : const <ImeiUnitView>[];
      if (!mounted) return;
      setState(() {
        products = updated;
        product = next;
        inStockUnits = units;
      });
    } catch (_) {
      // Retain existing product detail snapshot if a background read fails.
    }
  }

  Future<void> _openAndRefresh(Widget page) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => page),
    );
    await refresh();
  }

  Future<void> edit() =>
      _openAndRefresh(ProductPage(existing: products, product: product));

  Future<void> unarchive() async {
    if (updating) return;
    setState(() {
      updating = true;
      error = null;
    });
    try {
      await db.unarchive(product.read<String>('id'));
      notifyLedgerChanged();
      await refresh();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Product unarchived')));
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Product could not be unarchived. Please retry.',
        );
      }
    } finally {
      if (mounted) setState(() => updating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    final q = product.read<int>('quantity');
    final v = product.read<int>('value_paisa');
    final archived = product.read<int>('active') == 0;
    final large =
        MediaQuery.textScalerOf(context).scale(1) >
        AppTokens.largeTextThreshold;

    return PopScope(
      canPop: !updating,
      child: KhataScaffold(
        title: product.read<String>('name'),
        actions: [
          IconButton(
            tooltip: 'Edit product',
            icon: const Icon(Icons.edit_outlined),
            onPressed: updating ? null : edit,
          ),
          PopupMenuButton<String>(
            enabled: !updating,
            tooltip: 'Product options',
            iconColor: p.violet,
            onSelected: (value) async {
              if (value == 'loss') {
                await _openAndRefresh(
                  CashPage(
                    db: db,
                    products: products,
                    initialProductId: product.read<String>('id'),
                  ),
                );
              } else if (value == 'unarchive') {
                await unarchive();
              } else {
                final yes = await showDialog<bool>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: const Text('Archive product?'),
                    content: const Text(
                      'Its stock and history will be retained. You can unarchive it from Stock → Archived.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(c, false),
                        child: const Text('Keep'),
                      ),
                      PrimaryButton(
                        onPressed: () => Navigator.pop(c, true),
                        child: const Text('Archive'),
                      ),
                    ],
                  ),
                );
                if (!mounted) return;
                if (yes == true) {
                  setState(() {
                    updating = true;
                    error = null;
                  });
                  try {
                    await db.archive(product.read<String>('id'));
                    notifyLedgerChanged();
                    if (context.mounted) Navigator.pop(context);
                  } catch (_) {
                    if (mounted) {
                      setState(
                        () => error =
                            'Product could not be archived. Please retry.',
                      );
                    }
                  } finally {
                    if (mounted) setState(() => updating = false);
                  }
                }
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'loss',
                enabled: q > 0 && !archived,
                child: const Text('Record stock loss'),
              ),
              PopupMenuItem(
                value: archived ? 'unarchive' : 'archive',
                child: Text(archived ? 'Unarchive product' : 'Archive product'),
              ),
            ],
          ),
        ],
        body: ListView(
          padding: const EdgeInsetsDirectional.all(AppTokens.gap),
          children: [
            if (error != null) ...[
              InfoBanner(error!, error: true),
              const SizedBox(height: AppTokens.compactGap),
            ],
            ProductCard(product: product),
            const SizedBox(height: AppTokens.gap),
            SurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Quantity · ${R.pieces(q)}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: AppTokens.compactGap),
                  MoneyRow(
                    label: 'Average cost',
                    amount: q == 0 ? 0 : stockCost(v, q, 1),
                  ),
                  MoneyRow(label: AppStrings.stockValue, amount: v),
                  if (isImei)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        top: AppTokens.fieldInset,
                      ),
                      child: Text(
                        '${R.trackingMode} · ${TrackingMode.imei.label}',
                      ),
                    ),
                  if (product.readNullable<String>('code') != null)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        top: AppTokens.fieldInset,
                      ),
                      child: Text('Code · ${product.read<String>('code')}'),
                    ),
                  if (product.readNullable<String>('category') != null)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        top: AppTokens.fieldInset,
                      ),
                      child: Text(
                        'Category · ${product.read<String>('category')}',
                      ),
                    ),
                ],
              ),
            ),
            if (isImei) ...[
              const SizedBox(height: AppTokens.gap),
              SurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '${R.inStockImeis} (${inStockUnits.length})',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: AppTokens.innerGap),
                    if (inStockUnits.isEmpty)
                      Text(
                        R.noInStockImeis,
                        style: Theme.of(context).textTheme.bodySmall,
                      )
                    else
                      for (var i = 0; i < inStockUnits.length; i++) ...[
                        if (i > 0) const Divider(height: AppTokens.compactGap),
                        _ImeiUnitRow(unit: inStockUnits[i], large: large, p: p),
                      ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: AppTokens.gap),
            if (archived) ...[
              const InfoBanner(
                'This product is archived. Unarchive it to use it in new entries.',
              ),
              const SizedBox(height: AppTokens.gap),
              PrimaryButton(
                onPressed: updating ? null : unarchive,
                child: const Text('Unarchive product'),
              ),
            ] else ...[
              PrimaryButton(
                onPressed: q == 0
                    ? null
                    : () => _openAndRefresh(
                        TradePage(
                          db: db,
                          sale: true,
                          products: products,
                          initialProduct: product,
                        ),
                      ),
                child: Text(q == 0 ? R.outOfStock : 'Sell this product'),
              ),
              const SizedBox(height: AppTokens.innerGap),
              OutlinedButton(
                onPressed: () => _openAndRefresh(
                  TradePage(
                    db: db,
                    sale: false,
                    products: products,
                    initialProduct: product,
                  ),
                ),
                child: const Text('Buy this product'),
              ),
              if (!isImei) ...[
                const SizedBox(height: AppTokens.innerGap),
                TextButton(
                  onPressed: () => _openAndRefresh(
                    ExistingStockPage(
                      db: db,
                      products: products,
                      initialProductId: product.read<String>('id'),
                    ),
                  ),
                  child: const Text('Add existing stock'),
                ),
              ],
            ],
            const SizedBox(height: AppTokens.gap),
            SurfaceCard(
              padding: EdgeInsetsDirectional.zero,
              child: Column(
                children: [
                  ActionRow(
                    icon: Icons.history,
                    title: 'Stock movements',
                    subtitle: 'Purchases, sales and losses',
                    onTap: () => Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => LedgerDetailPage(
                          title: 'Stock movements',
                          product: true,
                          load: () => db.movements(product.read<String>('id')),
                        ),
                      ),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.notifications_outlined),
                    title: const Text('Low stock alert'),
                    subtitle: Text(
                      product.readNullable<int>('low_stock_threshold') == null
                          ? 'Not enabled'
                          : 'Alert at ${R.pieces(product.read<int>('low_stock_threshold'))}',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ImeiUnitRow extends StatelessWidget {
  const _ImeiUnitRow({
    required this.unit,
    required this.large,
    required this.p,
  });

  final ImeiUnitView unit;
  final bool large;
  final KhataPalette p;

  @override
  Widget build(BuildContext context) {
    final imeiInfo = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            unit.imei1,
            softWrap: false,
            style: VisualTokens.numRow.copyWith(color: p.ink),
          ),
        ),
        if (unit.imei2 != null)
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              'IMEI 2: ${unit.imei2}',
              softWrap: false,
              style: VisualTokens.numRow.copyWith(
                fontSize: AppTokens.caption,
                color: p.grey,
              ),
            ),
          ),
        const SizedBox(height: 2),
        StatusChip(
          label: unit.conditionBadge,
          icon: unit.condition == ImeiCondition.used
              ? Icons.phone_android
              : Icons.inventory_2_outlined,
          tone: unit.condition == ImeiCondition.used
              ? StatusTone.caution
              : StatusTone.neutral,
        ),
      ],
    );
    final costWidget = AmountText(
      unit.costPaisa,
      numberStyle: VisualTokens.numRow,
      rowCurrency: true,
      textAlign: large ? TextAlign.start : TextAlign.end,
    );
    if (large) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [imeiInfo, const SizedBox(height: 4), costWidget],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: imeiInfo),
        const SizedBox(width: AppTokens.innerGap),
        ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppTokens.activityAmountWidth,
          ),
          child: costWidget,
        ),
      ],
    );
  }
}
