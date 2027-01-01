import 'package:drift/drift.dart' show QueryRow;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../core/finance.dart';
import '../core/imei.dart';
import '../data/shop_database.dart';
import '../l10n/redesign_strings.dart';
import 'app.dart' show ProductPage;
import 'design.dart';
import 'redesign_widgets.dart' show MoneyInputFormatter, editableMoney;
import 'reports_page.dart';

bool _isImeiProduct(QueryRow row) =>
    row.data.containsKey('tracking_mode') &&
    TrackingMode.tryFromSql(row.readNullable<String>('tracking_mode')) ==
        TrackingMode.imei;

String _errorMessage(Object error) =>
    extractCleanLedgerError(error) ??
    'Existing stock could not be saved. Please retry.';

/// Owner-supplied stock omitted during setup; never spends shop cash.
class ExistingStockPage extends StatefulWidget {
  const ExistingStockPage({
    super.key,
    required this.db,
    required this.products,
    this.initialProductId,
  });
  final ShopDatabase db;
  final List<QueryRow> products;
  final String? initialProductId;
  @override
  State<ExistingStockPage> createState() => _ExistingStockPageState();
}

class _ExistingStockPageState extends State<ExistingStockPage> {
  late List<QueryRow> products = List.of(widget.products);
  late String? product = widget.initialProductId;
  final quantity = TextEditingController();
  final cost = TextEditingController();
  final note = TextEditingController();
  final operation = const Uuid().v4();
  bool reviewing = false;
  String? error;

  List<QueryRow> get _eligibleProducts => products
      .where((p) => p.read<int>('active') == 1 && !_isImeiProduct(p))
      .toList();

  String? get _selectedProductId =>
      _eligibleProducts.any((p) => p.read<String>('id') == product)
      ? product
      : null;

  @override
  void dispose() {
    quantity.dispose();
    cost.dispose();
    note.dispose();
    super.dispose();
  }

  Future<void> addProduct() async {
    final before = products.map((p) => p.read<String>('id')).toSet();
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => ProductPage(existing: products)),
    );
    final updated = await widget.db.products();
    if (!mounted) return;
    final added = updated
        .where((p) => !before.contains(p.read<String>('id')))
        .firstOrNull;
    setState(() {
      products = updated;
      if (added != null &&
          added.read<int>('active') == 1 &&
          !_isImeiProduct(added)) {
        product = added.read<String>('id');
      }
    });
  }

  Future<void> review() async {
    FocusScope.of(context).unfocus();
    setState(() {
      reviewing = true;
      error = null;
    });
    try {
      final q = int.tryParse(quantity.text.trim()) ?? 0;
      final unitCost = editableMoney(cost.text);
      final selectedId = _selectedProductId;
      final p = selectedId == null
          ? null
          : _eligibleProducts
                .where((p) => p.read<String>('id') == selectedId)
                .firstOrNull;
      if (selectedId == null || p == null || q <= 0) {
        throw const FormatException(
          'Select a product and enter a positive whole quantity.',
        );
      }
      final value = checked(BigInt.from(q) * BigInt.from(unitCost));
      final stock = await widget.db.stock();
      final stockAfter = checked(BigInt.from(stock) + BigInt.from(value));
      final warning = await widget.db.postingDayWarning();
      final savedNote = note.text.trim();
      if (!mounted) return;
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => ReviewPage(
            title: 'Review existing stock',
            amountLabel: 'Stock added at cost',
            amount: value,
            rows: {
              'Product': p.read<String>('name'),
              'Quantity': R.pieces(q),
              'Cost per piece': unitCost,
              'Stock value after': stockAfter,
              'Owner capital increase': value,
              if (savedNote.isNotEmpty) 'Note': savedNote,
            },
            wholeRupeeRows: const {'Stock value after'},
            confirmLabel: 'Confirm existing stock',
            note:
                '${warning == null ? '' : '$warning\n'}Only add pieces already owned that are missing from your records. Cash and profit stay the same. New purchases belong in Buy.',
            onConfirm: () async {
              final id = await widget.db.postExistingStock(
                operationId: operation,
                productId: selectedId,
                quantity: q,
                unitCost: unitCost,
                note: savedNote,
              );
              return SavedReceipt(
                'Existing stock added',
                '',
                {
                  'Cash available': await widget.db.cash(),
                  'Stock value': await widget.db.stock(),
                },
                secondaryLabel: 'View in History',
                secondary: (_) => TransactionPage(db: widget.db, id: id),
              );
            },
          ),
        ),
      );
    } catch (e) {
      if (mounted) setState(() => error = _errorMessage(e));
    } finally {
      if (mounted) setState(() => reviewing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final eligible = _eligibleProducts;
    final selectedId = _selectedProductId;
    return PopScope(
      canPop: !reviewing,
      child: KhataScaffold(
        title: 'Add existing stock',
        actions: const [
          InfoButton(
            title: 'About existing stock',
            body:
                'Add stock you already own but skipped during setup. Enter only the missing pieces and their original cost. This adds owner capital without changing cash or profit.',
          ),
        ],
        footer: PrimaryButton(
          onPressed: reviewing ? null : review,
          child: const Text('Review existing stock'),
        ),
        body: FormList(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              "Doesn't change cash or profit.",
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            KhataPickerField(
              label: 'Product',
              valueText: selectedId == null
                  ? null
                  : eligible
                        .where((p) => p.read<String>('id') == selectedId)
                        .firstOrNull
                        ?.read<String>('name'),
              hintText: 'Select product',
              enabled: !reviewing,
              onTap: () async {
                final picked = await showKhataOptionPicker<String>(
                  context: context,
                  title: 'Select product',
                  selectedValue: selectedId,
                  searchable: true,
                  searchHint: 'Search product name or code',
                  emptyText: 'No matching products.',
                  options: [
                    for (final p in eligible)
                      KhataOption<String>(
                        value: p.read<String>('id'),
                        label: p.read<String>('name'),
                        subtitle: R.inStock(p.read<int>('quantity')),
                        searchText: p.readNullable<String>('code'),
                      ),
                  ],
                );
                if (picked != null && mounted) {
                  setState(() => product = picked);
                }
              },
            ),
            const SizedBox(height: AppTokens.fieldInset),
            Text(
              'Add IMEI-tracked phones in Buy.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            TextButton.icon(
              onPressed: reviewing ? null : addProduct,
              icon: const Icon(Icons.add),
              label: const Text('Add product'),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: quantity,
              enabled: !reviewing,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(labelText: 'Quantity (pieces)'),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: cost,
              enabled: !reviewing,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: const [MoneyInputFormatter()],
              decoration: const InputDecoration(
                labelText: 'Cost per piece (PKR)',
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: note,
              enabled: !reviewing,
              decoration: const InputDecoration(labelText: 'Note (optional)'),
            ),
            if (error != null) ...[
              const SizedBox(height: AppTokens.compactGap),
              InfoBanner(error!, error: true),
            ],
          ],
        ),
      ),
    );
  }
}
