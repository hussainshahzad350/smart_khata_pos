import 'package:drift/drift.dart' show QueryRow;
import 'package:flutter/material.dart';
import '../core/display_dates.dart';
import 'design.dart';
import '../data/shop_database.dart';

/// One read for the lists, rather than a separate database query for every row.
Future<Map<String, String>> entryItemSummaries(ShopDatabase db) async {
  final rows = await db
      .customSelect(
        'SELECT l.transaction_id,l.quantity,p.name FROM transaction_lines l '
        'JOIN products p ON p.id=l.product_id ORDER BY l.transaction_id,p.normalized_name',
      )
      .get();
  final items = <String, List<String>>{}, counts = <String, int>{};
  for (final row in rows) {
    final id = row.read<String>('transaction_id');
    counts[id] = (counts[id] ?? 0) + 1;
    final preview = items.putIfAbsent(id, () => []);
    if (preview.length < 2) {
      preview.add('${row.read<int>('quantity')} × ${row.read<String>('name')}');
    }
  }
  return {
    for (final item in items.entries)
      item.key: [
        ...item.value,
        if (counts[item.key]! > 2)
          '+${counts[item.key]! - 2} more ${counts[item.key] == 3 ? 'product' : 'products'}',
      ].join(', '),
  };
}

String entryLabel(String type) => switch (type) {
  'OPENING' => 'Opening balance',
  'ACCOUNT_OPENING' => 'Account opening balance',
  'PURCHASE' => 'Purchase',
  'SALE' => 'Sale',
  'SALE_RETURN' => 'Sale return',
  'PURCHASE_RETURN' => 'Purchase return',
  'RECEIVE' => 'Received payment',
  'PAY' => 'Paid cash',
  'EXPENSE' => 'Expense',
  'INCOME' => 'Other income',
  'INVESTMENT' => 'Investment',
  'WITHDRAWAL' => 'Owner withdrawal',
  'STOCK_LOSS' => 'Stock loss',
  'CASH_ADJUSTMENT' => 'Cash adjustment',
  'REVERSAL' => AppStrings.cancelledEntry,
  _ => 'Transaction',
};
IconData entryIcon(String type) => switch (type) {
  'SALE' => Icons.shopping_bag_outlined,
  'PURCHASE' => Icons.download_outlined,
  'SALE_RETURN' => Icons.assignment_return_outlined,
  'PURCHASE_RETURN' => Icons.keyboard_return_rounded,
  'ACCOUNT_OPENING' => Icons.person_outline,
  'RECEIVE' => Icons.south_west_rounded,
  'PAY' => Icons.north_east_rounded,
  'EXPENSE' => Icons.credit_card_outlined,
  'INCOME' => Icons.add_circle_outline,
  'INVESTMENT' => Icons.south_west_rounded,
  'WITHDRAWAL' => Icons.north_east_rounded,
  'STOCK_LOSS' => Icons.inventory_2_outlined,
  'CASH_ADJUSTMENT' => Icons.calculate_outlined,
  'REVERSAL' => Icons.undo_rounded,
  _ => Icons.account_balance_wallet_outlined,
};
String entryReference(QueryRow row) =>
    '${switch (row.read<String>('type')) {
      'PURCHASE' => 'P',
      'SALE' => 'S',
      'SALE_RETURN' => 'SR',
      'PURCHASE_RETURN' => 'PR',
      'ACCOUNT_OPENING' => 'AO',
      'RECEIVE' => 'RC',
      'PAY' => 'PY',
      'EXPENSE' => 'E',
      'REVERSAL' => 'R',
      _ => 'T',
    }}${row.read<int>('sequence').toString().padLeft(3, '0')}';

class EntryCard extends StatelessWidget {
  const EntryCard({
    super.key,
    required this.row,
    required this.cash,
    required this.onTap,
    this.cancelled = false,
    this.subtitleOverride,
    this.itemsSummary,
    this.grouped = false,
  });
  final QueryRow row;
  final int cash;
  final VoidCallback onTap;
  final bool cancelled;
  final String? subtitleOverride;
  final String? itemsSummary;
  final bool grouped;
  @override
  Widget build(BuildContext context) {
    final type = row.read<String>('type');
    final postedAt = row.read<String>('posted_at_utc');
    final time = DateTime.tryParse(postedAt) == null
        ? ''
        : postingTime(postedAt);
    final title = type == 'INVESTMENT' && itemsSummary != null
        ? 'Existing stock added'
        : entryLabel(type);
    final suffix = grouped || time.isEmpty ? '' : ' · $time';
    final subtitle = type == 'REVERSAL'
        ? '${AppStrings.cancelledEntry}$suffix'
        : type == 'OPENING'
        ? 'Owner capital$suffix'
        : '${itemsSummary ?? (row.readNullable<String>('note')?.isNotEmpty == true ? row.read<String>('note') : entryLabel(type))}$suffix';
    return EntryTile(
      title: title,
      subtitle: subtitleOverride == null
          ? subtitle
          : itemsSummary == null
          ? subtitleOverride
          : '$subtitle\n$subtitleOverride',
      amount: cash,
      icon: entryIcon(type),
      cancelled: cancelled,
      grouped: grouped,
      onTap: onTap,
      amountCaption: cash == 0 && !cancelled
          ? type == 'INVESTMENT' && itemsSummary != null
                ? 'Stock only'
                : 'No payment'
          : cancelled || grouped
          ? null
          : cash > 0
          ? 'Cash in'
          : cash < 0
          ? 'Cash out'
          : 'No payment',
    );
  }
}
