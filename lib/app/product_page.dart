import 'package:drift/drift.dart' show QueryRow;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/finance.dart';
import '../core/imei.dart';
import '../data/shop_database.dart' show normalize;
import '../l10n/redesign_strings.dart';
import 'app.dart' show databaseProvider;
import 'design.dart';
import 'ledger_events.dart';
import 'redesign_widgets.dart' show MoneyInputFormatter, editableMoney;

/// Catalogue form with duplicate-name review and unique code validation.
class ProductPage extends ConsumerStatefulWidget {
  const ProductPage({super.key, required this.existing, this.product});
  final List<QueryRow> existing;
  final QueryRow? product;

  @override
  ConsumerState<ProductPage> createState() => _ProductPageState();
}

class _ProductPageState extends ConsumerState<ProductPage> {
  final fields = List.generate(5, (_) => TextEditingController());
  TrackingMode trackingMode = TrackingMode.quantity;
  bool trackingLocked = false;
  bool checkingMovements = false;
  String? error;
  bool saving = false;
  bool get editing => widget.product != null;

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    if (p != null) {
      fields[0].text = p.read<String>('name');
      fields[1].text = p.readNullable<String>('code') ?? '';
      fields[2].text = p.readNullable<String>('category') ?? '';
      fields[3].text = money(
        p.read<int>('default_sale_price_paisa'),
      ).replaceFirst('PKR ', '');
      fields[4].text =
          p.readNullable<int>('low_stock_threshold')?.toString() ?? '';
      trackingMode = p.data.containsKey('tracking_mode')
          ? TrackingMode.tryFromSql(p.readNullable<String>('tracking_mode'))
          : TrackingMode.quantity;
      checkingMovements = true;
      _loadMovementLock(p.read<String>('id'));
    }
  }

  Future<void> _loadMovementLock(String productId) async {
    try {
      final hasMovements = await ref
          .read(databaseProvider)
          .hasProductMovements(productId);
      if (mounted) {
        setState(() {
          trackingLocked = hasMovements;
          checkingMovements = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          trackingLocked = false;
          checkingMovements = false;
        });
      }
    }
  }

  @override
  void dispose() {
    for (final c in fields) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    final canEditTracking = !saving && !trackingLocked && !checkingMovements;
    return PopScope(
      canPop: !saving,
      child: KhataScaffold(
        title: editing ? 'Edit product' : 'Add product',
        footer: PrimaryButton(
          onPressed: saving ? null : _save,
          child: Text(
            saving
                ? R.saving
                : editing
                ? 'Save changes'
                : 'Save product',
          ),
        ),
        body: FormList(
          padding: const EdgeInsetsDirectional.all(AppTokens.gap),
          children: [
            if (error != null) ...[
              InfoBanner(error!, error: true),
              const SizedBox(height: AppTokens.compactGap),
            ],
            for (var i = 0; i < fields.length; i++)
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  bottom: AppTokens.gap,
                ),
                child: TextField(
                  controller: fields[i],
                  enabled: !saving,
                  keyboardType: i == 3
                      ? const TextInputType.numberWithOptions(decimal: true)
                      : i == 4
                      ? TextInputType.number
                      : TextInputType.text,
                  inputFormatters: i == 3
                      ? const [MoneyInputFormatter()]
                      : i == 4
                      ? [FilteringTextInputFormatter.digitsOnly]
                      : null,
                  decoration: InputDecoration(
                    labelText: [
                      'Product name',
                      'Code (optional)',
                      'Category (optional)',
                      'Selling price (PKR)',
                      'Low-stock alert (pieces)',
                    ][i],
                    helperText: i == 4
                        ? 'Optional. Leave blank to turn alerts off.'
                        : null,
                    helperMaxLines: 3,
                  ),
                ),
              ),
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
                    onSelected: canEditTracking
                        ? (_) => setState(() => trackingMode = mode)
                        : null,
                  ),
              ],
            ),
            if (trackingLocked) ...[
              const SizedBox(height: AppTokens.fieldInset),
              Text(
                R.trackingLockedNote,
                style: TextStyle(fontSize: AppTokens.caption, color: p.grey),
              ),
            ],
            const SizedBox(height: AppTokens.gap),
            if (editing)
              const Text(
                'Changes apply to product details and future sales. Recorded quantities, prices and costs stay the same.',
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      if (fields[0].text.trim().isEmpty) {
        throw const FormatException('Enter a product name.');
      }
      final trimmedPrice = fields[3].text.trim();
      final price = editableMoney(trimmedPrice.isEmpty ? '0' : trimmedPrice);
      final threshold = fields[4].text.trim().isEmpty
          ? null
          : int.tryParse(fields[4].text.trim());
      if (fields[4].text.trim().isNotEmpty &&
          (threshold == null || threshold < 0)) {
        throw const FormatException('Use a whole nonnegative threshold.');
      }
      final db = ref.read(databaseProvider);
      final existing = (await db.products())
          .where(
            (p) => p.read<String>('id') != widget.product?.read<String>('id'),
          )
          .toList();
      if (!mounted) return;
      if (existing.any(
        (p) =>
            p.readNullable<String>('code') != null &&
            p.read<String>('code') == fields[1].text.trim().toUpperCase(),
      )) {
        throw const FormatException('That product code already exists.');
      }
      if (existing.any(
        (p) => p.read<String>('normalized_name') == normalize(fields[0].text),
      )) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Similar product exists'),
            content: const Text(
              'A product already has this name. Keep both products?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Go back'),
              ),
              PrimaryButton(
                onPressed: () => Navigator.pop(c, true),
                child: Text(editing ? 'Use this name' : 'Add another'),
              ),
            ],
          ),
        );
        if (!mounted || confirmed != true) {
          return;
        }
      }
      if (editing) {
        await db.updateProduct(
          id: widget.product!.read<String>('id'),
          name: fields[0].text,
          code: fields[1].text,
          category: fields[2].text,
          price: price,
          threshold: threshold,
          trackingMode: trackingLocked ? null : trackingMode,
        );
      } else {
        await db.addProduct(
          fields[0].text,
          fields[1].text,
          fields[2].text,
          price,
          threshold,
          trackingMode: trackingMode,
        );
      }
      notifyLedgerChanged();
      if (mounted) {
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is FormatException
              ? e.message
              : 'Product could not be saved. Check its code and try again.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => saving = false);
      }
    }
  }
}
