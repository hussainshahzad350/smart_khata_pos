import 'package:drift/drift.dart' show QueryRow;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../core/finance.dart';
import '../core/imei.dart';
import '../data/shop_database.dart';
import '../l10n/redesign_strings.dart';
import 'app.dart' show databaseProvider, snapshotProvider;
import 'design.dart';
import 'product_page.dart';
import 'redesign_widgets.dart' show MoneyInputFormatter, editableMoney;

bool _isOpeningImeiProduct(QueryRow row) =>
    row.data.containsKey('tracking_mode') &&
    TrackingMode.tryFromSql(row.readNullable<String>('tracking_mode')) ==
        TrackingMode.imei;

int _parseOpeningMoney(String raw, {required String invalidMessage}) {
  try {
    return editableMoney(raw);
  } on FormatException {
    throw FormatException(invalidMessage);
  }
}

/// Actual existing-shop cash and stock with an explicit posting review.
class OpeningPage extends ConsumerStatefulWidget {
  const OpeningPage({super.key, required this.products, this.initialName = ''});
  final List<QueryRow> products;
  final String initialName;

  @override
  ConsumerState<OpeningPage> createState() => _OpeningPageState();
}

class _OpeningPageState extends ConsumerState<OpeningPage> {
  final name = TextEditingController();
  final cash = TextEditingController();
  late final List<QueryRow> openingProducts;
  final quantities = <String, TextEditingController>{};
  final costs = <String, TextEditingController>{};
  final operationId = const Uuid().v4();
  bool saving = false;
  String? error;

  @override
  void initState() {
    super.initState();
    name.text = widget.initialName;
    openingProducts = List.of(widget.products);
    for (final p in openingProducts.where((p) => p.read<int>('active') == 1)) {
      final id = p.read<String>('id');
      quantities[id] = TextEditingController();
      costs[id] = TextEditingController();
    }
  }

  Future<void> addOpeningProduct() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => ProductPage(existing: openingProducts)),
    );
    final products = await ref.read(databaseProvider).products();
    if (!mounted) return;
    setState(() {
      openingProducts
        ..clear()
        ..addAll(products);
      for (final p in products.where((p) => p.read<int>('active') == 1)) {
        final id = p.read<String>('id');
        quantities.putIfAbsent(id, TextEditingController.new);
        costs.putIfAbsent(id, TextEditingController.new);
      }
    });
    ref.invalidate(snapshotProvider);
  }

  @override
  void dispose() {
    for (final c in [name, cash, ...quantities.values, ...costs.values]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: KhataScaffold(
      title: 'Opening setup',
      footer: PrimaryButton(
        onPressed: saving ? null : _review,
        child: Text(saving ? R.saving : 'Review opening balances'),
      ),
      body: FormList(
        padding: const EdgeInsetsDirectional.all(AppTokens.gap),
        children: [
          const Text(
            'Record the cash and stock belonging to this ledger today. Opening capital is cash plus stock at cost; it is not income. Leave products with no existing stock blank.',
          ),
          const SizedBox(height: AppTokens.gap),
          TextField(
            controller: name,
            decoration: const InputDecoration(
              labelText: 'Business name',
              floatingLabelBehavior: FloatingLabelBehavior.always,
            ),
          ),
          const SizedBox(height: AppTokens.gap),
          TextField(
            controller: cash,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: const [MoneyInputFormatter()],
            decoration: const InputDecoration(
              labelText: 'Opening cash (PKR)',
              floatingLabelBehavior: FloatingLabelBehavior.always,
              hintText: '0',
              helperText: 'Enter actual cash, including zero.',
              helperMaxLines: 3,
            ),
          ),
          const SizedBox(height: AppTokens.gap),
          TextButton.icon(
            onPressed: saving ? null : addOpeningProduct,
            icon: const Icon(Icons.add),
            label: const Text('Add product for existing stock'),
          ),
          const SizedBox(height: AppTokens.gap),
          for (final p in openingProducts.where(
            (p) => quantities.containsKey(p.read<String>('id')),
          ))
            SurfaceCard(
              padding: EdgeInsetsDirectional.zero,
              child: Padding(
                padding: const EdgeInsetsDirectional.all(AppTokens.gap),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.read<String>('name')),
                    if (_isOpeningImeiProduct(p)) ...[
                      const SizedBox(height: AppTokens.innerGap),
                      Text(
                        'Add IMEI units in Buy after setup.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ] else ...[
                      const SizedBox(height: AppTokens.compactGap),
                      TextField(
                        controller: quantities[p.read<String>('id')],
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Existing quantity - pieces',
                        ),
                      ),
                      const SizedBox(height: AppTokens.compactGap),
                      TextField(
                        controller: costs[p.read<String>('id')],
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: const [MoneyInputFormatter()],
                        decoration: const InputDecoration(
                          labelText: 'Actual unit cost - PKR',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          if (error != null) ...[
            const SizedBox(height: AppTokens.compactGap),
            InfoBanner(error!, error: true),
          ],
          const SizedBox(height: AppTokens.gap),
        ],
      ),
    ),
  );

  Future<void> _review() async {
    setState(() {
      saving = true;
      error = null;
    });
    try {
      if (name.text.trim().isEmpty) {
        throw const FormatException('Enter your business name.');
      }
      final trimmedCash = cash.text.trim();
      final cashPaisa = trimmedCash.isEmpty
          ? 0
          : _parseOpeningMoney(
              trimmedCash,
              invalidMessage: 'Enter a valid opening cash amount.',
            );
      final lines = <OpeningLine>[];
      var stock = BigInt.zero;
      final imeiIds = {
        for (final p in openingProducts)
          if (_isOpeningImeiProduct(p)) p.read<String>('id'),
      };
      for (final id in quantities.keys) {
        if (imeiIds.contains(id)) continue;
        final text = quantities[id]!.text.trim();
        final costText = costs[id]!.text.trim();
        if (text.isEmpty && costText.isEmpty) {
          continue;
        }
        final qty = int.tryParse(text);
        if (qty == null || qty <= 0) {
          throw const FormatException(
            'Existing stock needs a positive whole quantity.',
          );
        }
        if (costText.isEmpty) {
          throw const FormatException(
            'Enter actual unit cost for each product with existing stock.',
          );
        }
        final cost = _parseOpeningMoney(
          costText,
          invalidMessage: 'Enter a valid actual unit cost.',
        );
        lines.add(OpeningLine(id, qty, cost));
        stock += BigInt.from(qty) * BigInt.from(cost);
      }
      final capital = checked(stock + BigInt.from(cashPaisa));
      if (!mounted) return;
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => ReviewPage(
            title: 'Review opening balances',
            amountLabel: 'Opening capital',
            amount: capital,
            rows: {
              'Cash': cashPaisa,
              AppStrings.stockValue: checked(stock),
              'Shop name': name.text,
              'Opening capital': capital,
            },
            before: 0,
            after: cashPaisa,
            confirmLabel: 'Confirm opening',
            note:
                'Opening setup can be posted only once. Check these actual balances before recording purchases.',
            onConfirm: () async {
              await ref
                  .read(databaseProvider)
                  .openShop(operationId, name.text, cashPaisa, lines);
              return SavedReceipt('Your shop is ready', name.text, {
                'Cash available': cashPaisa,
                AppStrings.stockValue: checked(stock),
                'Opening capital': capital,
              });
            },
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is FormatException
              ? e.message
              : 'Opening was not saved. Your details are still here. Please retry.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => saving = false);
      }
    }
  }
}
