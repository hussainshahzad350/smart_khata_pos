import 'reports_page.dart';
import 'design.dart';
import 'redesign_models.dart';
import 'redesign_widgets.dart' show MoneyInputFormatter, editableMoney;

import 'package:drift/drift.dart' show QueryRow;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../core/finance.dart';
import '../data/shop_database.dart';
import '../l10n/redesign_strings.dart';

String _errorMessage(Object error) => switch (error) {
  FormatException(:final message) when message.isNotEmpty => message,
  StateError(:final message) when message.isNotEmpty => message,
  ArgumentError(:final message) when message != null && '$message'.isNotEmpty =>
    '$message',
  _ => error.toString(),
};

/// Cash-entry and stock-loss form; actual cash counts show their signed effect.
class CashPage extends StatefulWidget {
  const CashPage({
    super.key,
    required this.db,
    this.kind,
    this.products = const [],
    this.initialProductId,
  });
  final ShopDatabase db;
  final CashKind? kind;
  final List<QueryRow> products;
  final String? initialProductId;
  @override
  State<CashPage> createState() => _CashPageState();
}

/// Labels shared by navigation and the review screen.
String cashLabel(CashKind kind) => switch (kind) {
  CashKind.investment => 'Add investment',
  CashKind.withdrawal => 'Owner withdrawal',
  CashKind.expense => 'Record expense',
  CashKind.income => 'Other income',
  CashKind.adjustment => 'Count cash',
};

class _CashPageState extends State<CashPage> {
  List<QueryRow> get _availableLossProducts => widget.products
      .where((p) => p.read<int>('active') == 1 && p.read<int>('quantity') > 0)
      .toList();

  QueryRow? get _selectedLossProduct => product == null
      ? null
      : _availableLossProducts
            .where((p) => p.read<String>('id') == product)
            .firstOrNull;

  bool get _isSelectedProductImei {
    final p = _selectedLossProduct;
    if (p == null) return false;
    return p.data.containsKey('tracking_mode') &&
        TrackingMode.tryFromSql(p.readNullable<String>('tracking_mode')) ==
            TrackingMode.imei;
  }

  List<ImeiUnitView> _inStockImeis = const [];
  final Set<String> _selectedImeiIds = {};
  bool _loadingImeis = false;
  int _imeiLoadSeq = 0;

  @override
  void initState() {
    super.initState();
    if (loss) {
      final initial = widget.initialProductId;
      product =
          initial != null &&
              _availableLossProducts.any((p) => p.read<String>('id') == initial)
          ? initial
          : null;
      if (product != null && _isSelectedProductImei) {
        _loadImeisFor(product!);
      }
    } else {
      product = widget.initialProductId;
    }
    widget.db.cash().then((value) {
      if (mounted) setState(() => availableCash = value);
    });
  }

  Future<void> _loadImeisFor(String productId) async {
    final seq = ++_imeiLoadSeq;
    setState(() {
      _loadingImeis = true;
      _inStockImeis = const [];
      _selectedImeiIds.clear();
    });
    try {
      final units = await RedesignQueries(widget.db)
          .inStockImeiUnits(productId);
      if (mounted && seq == _imeiLoadSeq) {
        setState(() {
          _inStockImeis = units;
          _loadingImeis = false;
        });
      }
    } catch (_) {
      if (mounted && seq == _imeiLoadSeq) {
        setState(() => _loadingImeis = false);
      }
    }
  }

  int? availableCash;
  final amount = TextEditingController();
  final category = TextEditingController();
  final reason = TextEditingController();
  final operation = const Uuid().v4();
  String? product;
  bool saving = false;
  String? error;
  bool get loss => widget.kind == null;
  bool get isExpense => widget.kind == CashKind.expense;

  String _effectiveCategory() => switch (widget.kind) {
    CashKind.expense => category.text.trim(),
    CashKind.investment => 'Investment',
    CashKind.withdrawal => 'Owner',
    CashKind.income => 'Other income',
    CashKind.adjustment => 'Cash count',
    null => '',
  };

  int? _parsedAdjustmentCount() {
    if (amount.text.trim().isEmpty) return null;
    try {
      return editableMoney(amount.text);
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    amount.dispose();
    category.dispose();
    reason.dispose();
    super.dispose();
  }

  Future<void> save() async {
    FocusScope.of(context).unfocus();
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final balance = await widget.db.cash();
      final profit = (await widget.db.totals()).profit;
      var delta = 0;
      var effect = 0;
      var value = 0;
      var quantity = 0;
      List<String>? selectedImeiIds;
      List<ImeiUnitView> selectedUnits = const [];
      if (loss) {
        final current = await widget.db.products();
        final p = current
            .where((p) => p.read<String>('id') == product)
            .firstOrNull;
        if (p == null) {
          throw const FormatException(
            'Select a product and available positive quantity.',
          );
        }
        final mode = p.data.containsKey('tracking_mode')
            ? TrackingMode.tryFromSql(p.readNullable<String>('tracking_mode'))
            : TrackingMode.quantity;
        if (mode == TrackingMode.imei) {
          if (_selectedImeiIds.isEmpty) {
            throw const FormatException('Select at least 1 IMEI unit.');
          }
          final byId = {for (final u in _inStockImeis) u.id: u};
          selectedUnits = [for (final id in _selectedImeiIds) ?byId[id]];
          if (selectedUnits.length != _selectedImeiIds.length) {
            throw const FormatException(
              'Selected IMEI units are no longer available.',
            );
          }
          quantity = selectedUnits.length;
          selectedImeiIds = [for (final u in selectedUnits) u.id];
          effect = -checked(
            selectedUnits.fold(
              BigInt.zero,
              (sum, u) => sum + BigInt.from(u.costPaisa),
            ),
          );
        } else {
          quantity = int.tryParse(amount.text.trim()) ?? 0;
          if (quantity <= 0 || quantity > p.read<int>('quantity')) {
            throw const FormatException(
              'Select a product and available positive quantity.',
            );
          }
          effect = -stockCost(
            p.read<int>('value_paisa'),
            p.read<int>('quantity'),
            quantity,
          );
        }
      } else {
        value = editableMoney(amount.text);
        delta = widget.kind == CashKind.adjustment
            ? checkedSigned(BigInt.from(value) - BigInt.from(balance))
            : (widget.kind == CashKind.expense ||
                  widget.kind == CashKind.withdrawal)
            ? -value
            : value;
        effect = switch (widget.kind!) {
          CashKind.expense => -value,
          CashKind.income => value,
          CashKind.adjustment => delta,
          _ => 0,
        };
      }
      if (widget.kind == CashKind.adjustment && delta == 0) {
        setState(() => error = 'Matches recorded cash — nothing to save.');
        return;
      }
      final effectiveCategory = _effectiveCategory();
      if (isExpense &&
          (effectiveCategory.isEmpty || reason.text.trim().isEmpty)) {
        throw const FormatException('Enter category and reason.');
      }
      if (!isExpense && reason.text.trim().isEmpty) {
        throw const FormatException('Enter a reason.');
      }
      final nextBalance = BigInt.from(balance) + BigInt.from(delta);
      if (nextBalance < BigInt.zero) {
        throw FormatException(R.cashGuard(money(balance)));
      }
      final after = checked(nextBalance);
      final profitAfter = checkedSigned(
        BigInt.from(profit) + BigInt.from(effect),
      );
      final clockWarning = await widget.db.postingDayWarning();
      if (!mounted) return;
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => ReviewPage(
            title: loss
                ? 'Review stock loss'
                : switch (widget.kind!) {
                    CashKind.investment => 'Review investment',
                    CashKind.withdrawal => 'Review withdrawal',
                    CashKind.expense => 'Review expense',
                    CashKind.income => 'Review income',
                    CashKind.adjustment => 'Review cash difference',
                  },
            amountLabel: loss
                ? 'Stock loss at cost'
                : widget.kind == CashKind.adjustment
                ? 'Cash difference'
                : 'Amount',
            amount: loss ? -effect : delta,
            rows: {
              if (loss) 'Quantity': R.pieces(quantity),
              if (loss && selectedUnits.isNotEmpty)
                'IMEI': selectedUnits.map((u) => u.imei1).join(', '),
              if (isExpense) 'Category': effectiveCategory,
              'Reason': reason.text,
              if (widget.kind == CashKind.adjustment)
                'Actual counted cash': value,
            },
            before: loss ? null : balance,
            after: loss ? null : after,
            confirmLabel: 'Confirm entry',
            noteContent: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (clockWarning != null) Text(clockWarning),
                for (final entry in {
                  'Profit change': effect,
                  'Recorded profit after': profitAfter,
                }.entries)
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('${entry.key}: '),
                      AmountText(
                        entry.value,
                        size: AppTokens.body,
                        signed: entry.key == 'Profit change',
                        textAlign: TextAlign.start,
                        wholeRupees: entry.key == 'Recorded profit after',
                      ),
                    ],
                  ),
              ],
            ),
            onConfirm: () async {
              final id = loss
                  ? await widget.db.postStockLoss(
                      operationId: operation,
                      productId: product!,
                      quantity: quantity,
                      reason: reason.text,
                      imeiUnitIds: selectedImeiIds,
                    )
                  : await widget.db.postCash(
                      operationId: operation,
                      kind: widget.kind!,
                      amount: value,
                      category: effectiveCategory,
                      reason: reason.text,
                    );
              return SavedReceipt(
                loss ? 'Stock loss saved' : 'Entry saved',
                '',
                {
                  'Cash available': await widget.db.cash(),
                  AppStrings.stockValue: await widget.db.stock(),
                  AppStrings.profit: (await widget.db.totals()).profit,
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
      if (mounted) setState(() => saving = false);
    }
  }

  Widget _buildCountPreview(
    BuildContext context,
    int currentCash,
    int enteredCount,
  ) {
    final int diff;
    try {
      diff = checkedSigned(
        BigInt.from(enteredCount) - BigInt.from(currentCash),
      );
    } catch (_) {
      return const SizedBox.shrink();
    }
    final statusColor = diff > 0
        ? context.khata.green
        : diff < 0
        ? context.khata.error
        : context.khata.grey;
    final statusValue = diff == 0
        ? Text(
            'Matches current cash',
            textAlign: TextAlign.end,
            style: TextStyle(
              color: statusColor,
              fontWeight: AppTokens.weightMedium,
            ),
          )
        : Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            children: [
              Text(
                diff > 0 ? 'Surplus' : 'Shortage',
                style: TextStyle(
                  color: statusColor,
                  fontWeight: AppTokens.weightMedium,
                ),
              ),
              AmountText(diff, signed: true, color: statusColor),
            ],
          );
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MoneyRow(label: 'Current cash', amount: currentCash),
          MoneyRow(label: 'Entered count', amount: enteredCount),
          const Divider(height: AppTokens.gap),
          LayoutBuilder(
            builder: (context, bounds) => Padding(
              padding: const EdgeInsetsDirectional.symmetric(vertical: 4),
              child:
                  MediaQuery.textScalerOf(context).scale(1) >
                          AppTokens.largeTextThreshold ||
                      bounds.maxWidth < 280
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text('Difference'),
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: statusValue,
                        ),
                      ],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Expanded(flex: 2, child: Text('Difference')),
                        const SizedBox(width: AppTokens.innerGap),
                        Expanded(
                          flex: 3,
                          child: Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: statusValue,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    final lossProducts = loss ? _availableLossProducts : const <QueryRow>[];
    final enteredCount = widget.kind == CashKind.adjustment
        ? _parsedAdjustmentCount()
        : null;
    return PopScope(
      canPop: !saving,
      child: KhataScaffold(
        title: loss ? 'Record stock loss' : cashLabel(widget.kind!),
        actions: [
          if (loss || widget.kind != CashKind.income)
            InfoButton(
              title: loss ? 'About stock loss' : 'How this works',
              body: loss
                  ? 'Remove missing or damaged pieces at recorded stock cost. Cash stays the same.'
                  : switch (widget.kind!) {
                      CashKind.investment => 'New owner money increases capital. Reinvested sale receipts are already cash.',
                      CashKind.withdrawal => 'Personal withdrawals reduce capital without reducing profit.',
                      CashKind.expense => 'Operating expense reduces cash and profit. Add purchase freight on the Buy screen.',
                      CashKind.adjustment => 'Enter actual cash counted. Any shortage or surplus changes recorded profit.',
                      CashKind.income => '',
                    },
            ),
        ],
        footer: PrimaryButton(
          onPressed: saving || (loss && lossProducts.isEmpty) ? null : save,
          child: Text(saving ? 'Saving…' : 'Review entry'),
        ),
        body: loss && lossProducts.isEmpty
            ? const SingleChildScrollView(
                child: EmptyMessage(
                  title: 'No stock in hand',
                  message: 'Only products with available stock can be recorded as stock loss.',
                  icon: Icons.inventory_2_outlined,
                ),
              )
            : FormList(
                padding: const EdgeInsetsDirectional.all(AppTokens.gap),
                children: [
                  if (widget.kind == CashKind.adjustment &&
                      availableCash != null) ...[
                    const Text('Recorded cash'),
                    AmountText(
                      availableCash!,
                      size: AppTokens.heroAmount,
                      color: p.violet,
                      textAlign: TextAlign.start,
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (!loss && widget.kind == CashKind.expense) ...[
                    Text(
                      'Add purchase freight on the Buy screen.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (loss)
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: product,
                      decoration: const InputDecoration(labelText: 'Product'),
                      items: [
                        for (final item in lossProducts)
                          DropdownMenuItem(
                            value: item.read<String>('id'),
                            child: Text(
                              '${item.read<String>('name')} (${R.inStock(item.read<int>('quantity'))})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: saving
                          ? null
                          : (v) {
                              setState(() {
                                product = v;
                                _selectedImeiIds.clear();
                                _inStockImeis = const [];
                              });
                              if (v != null && _isSelectedProductImei) {
                                _loadImeisFor(v);
                              }
                            },
                    ),
                  const SizedBox(height: 12),
                  if (loss && _isSelectedProductImei) ...[
                    Text(
                      '${R.selectImeisToLose} (${_selectedImeiIds.length}/${_inStockImeis.length})',
                      style: VisualTokens.title15.copyWith(color: p.ink),
                    ),
                    const SizedBox(height: AppTokens.innerGap),
                    if (_loadingImeis)
                      const Padding(
                        padding: EdgeInsetsDirectional.symmetric(
                          vertical: AppTokens.innerGap,
                        ),
                        child: LinearProgressIndicator(),
                      )
                    else if (_inStockImeis.isEmpty)
                      Text(
                        R.noInStockImeis,
                        style: TextStyle(
                          fontSize: AppTokens.caption,
                          color: p.grey,
                        ),
                      )
                    else
                      Wrap(
                        spacing: AppTokens.innerGap,
                        runSpacing: AppTokens.fieldInset,
                        children: [
                          for (final u in _inStockImeis)
                            FilterChip(
                              selected: _selectedImeiIds.contains(u.id),
                              materialTapTargetSize:
                                  MaterialTapTargetSize.padded,
                              selectedColor: p.errorTint,
                              checkmarkColor: p.error,
                              label: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: AlignmentDirectional.centerStart,
                                child: Text(
                                  u.condition == ImeiCondition.used
                                      ? '${u.imei1} · ${u.conditionBadge} · ${money(u.costPaisa)}'
                                      : '${u.imei1} · ${money(u.costPaisa)}',
                                  softWrap: false,
                                  style: VisualTokens.numRow.copyWith(
                                    fontSize: AppTokens.caption,
                                    color: _selectedImeiIds.contains(u.id)
                                        ? p.error
                                        : p.ink,
                                  ),
                                ),
                              ),
                              onSelected: saving
                                  ? null
                                  : (selected) {
                                      setState(() {
                                        if (selected) {
                                          _selectedImeiIds.add(u.id);
                                        } else {
                                          _selectedImeiIds.remove(u.id);
                                        }
                                      });
                                    },
                            ),
                        ],
                      ),
                  ] else
                    TextField(
                      controller: amount,
                      onChanged: (_) => setState(() {}),
                      enabled: !saving,
                      keyboardType: TextInputType.numberWithOptions(
                        decimal: !loss,
                      ),
                      inputFormatters: loss
                          ? [FilteringTextInputFormatter.digitsOnly]
                          : const [MoneyInputFormatter()],
                      decoration: InputDecoration(
                        labelText: loss
                            ? 'Quantity (pieces)'
                            : widget.kind == CashKind.adjustment
                            ? 'Actual counted cash (PKR)'
                            : 'Amount (PKR)',
                      ),
                    ),
                  if (widget.kind == CashKind.adjustment &&
                      availableCash != null &&
                      enteredCount != null) ...[
                    const SizedBox(height: AppTokens.compactGap),
                    _buildCountPreview(context, availableCash!, enteredCount),
                  ],
                  if (isExpense) ...[
                    const SizedBox(height: 12),
                    KhataPickerField(
                      label: 'Category',
                      valueText: category.text.isEmpty ? null : category.text,
                      hintText: 'Select category',
                      enabled: !saving,
                      onTap: () async {
                        const categories = [
                          'Rent',
                          'Electricity',
                          'Transport',
                          'Household',
                          'Repairs',
                          'Other',
                          'Services',
                        ];
                        final picked = await showKhataOptionPicker<String>(
                          context: context,
                          title: 'Select category',
                          selectedValue: category.text.isEmpty
                              ? null
                              : category.text,
                          options: [
                            for (final label in categories)
                              KhataOption<String>(value: label, label: label),
                          ],
                        );
                        if (picked != null && mounted) {
                          setState(() => category.text = picked);
                        }
                      },
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: reason,
                    enabled: !saving,
                    decoration: const InputDecoration(
                      labelText: 'Reason / note',
                    ),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: AppTokens.compactGap),
                    InfoBanner(error!, error: true),
                  ],
                  const SizedBox(height: 16),
                ],
              ),
      ),
    );
  }
}
