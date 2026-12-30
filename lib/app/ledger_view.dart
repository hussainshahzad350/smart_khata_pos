import '../core/display_dates.dart';
import 'package:drift/drift.dart' show QueryRow;
import '../core/finance.dart';

class LedgerEvent {
  const LedgerEvent(
    this.original,
    this.reversal,
    this.day,
    this.cashEffect,
    this.displayCash,
    this.order,
  );
  final QueryRow original;
  final QueryRow? reversal;
  final String day;

  /// Effects in the chosen range, including reversals on their own posting day.
  final int cashEffect;
  final int displayCash;
  final int order;
  bool get cancelled => reversal != null;
}

bool matchesHistoryType(
  String type,
  String? filter, {
  bool existingStock = false,
}) => switch (filter) {
  null => true,
  'SALE' => type == 'SALE' || type == 'SALE_RETURN',
  'PURCHASE' => type == 'PURCHASE' || type == 'PURCHASE_RETURN',
  'CASH' =>
    const {
          'WITHDRAWAL',
          'INCOME',
          'CASH_ADJUSTMENT',
          'RECEIVE',
          'PAY',
          'ACCOUNT_OPENING',
        }.contains(type) ||
        (type == 'INVESTMENT' && !existingStock),
  'STOCK' =>
    type == 'STOCK_LOSS' ||
        type == 'OPENING' ||
        (type == 'INVESTMENT' && existingStock),
  _ => type == filter,
};

/// Collapses presentation only. No original or reversal record is removed.
List<LedgerEvent> ledgerEvents(
  List<QueryRow> all,
  Map<String, int> cash, {
  String? from,
  String? to,
  String? filter,
  Set<String>? productTransactions,
}) {
  final reversed = {
    for (final r in all)
      if (r.readNullable<String>('reverses_id') != null)
        r.read<String>('reverses_id'): r,
  };
  bool inRange(QueryRow r) {
    final day = r.read<String>('local_day');
    return (from == null || day.compareTo(from) >= 0) &&
        (to == null || day.compareTo(to) <= 0);
  }

  final result = <LedgerEvent>[];
  for (final original in all.where(
    (r) => r.read<String>('type') != 'REVERSAL',
  )) {
    final id = original.read<String>('id');
    final reversal = reversed[id];
    final origType = original.read<String>('type');
    final isExistingStock = origType == 'INVESTMENT' && (cash[id] ?? 0) == 0;
    if (!matchesHistoryType(origType, filter, existingStock: isExistingStock)) {
      continue;
    }
    if (productTransactions != null && !productTransactions.contains(id)) {
      continue;
    }
    final hasOriginal = inRange(original),
        hasReversal = reversal != null && inRange(reversal);
    if (!hasOriginal && !hasReversal) continue;
    final effect = checkedSigned(
      (hasOriginal ? BigInt.from(cash[id] ?? 0) : BigInt.zero) +
          (hasReversal
              ? BigInt.from(cash[reversal.read<String>('id')] ?? 0)
              : BigInt.zero),
    );
    final visible = hasOriginal ? original : reversal!;
    result.add(
      LedgerEvent(
        original,
        reversal,
        visible.read<String>('local_day'),
        effect,
        cash[id] ?? 0,
        visible.read<int>('sequence'),
      ),
    );
  }
  return result..sort((a, b) => b.order.compareTo(a.order));
}

String postingDayLabel(String day, {DateTime? now}) {
  final local = (now ?? DateTime.now()).toUtc().add(const Duration(hours: 5));
  final today = DateTime.utc(local.year, local.month, local.day);
  final parsed = DateTime.tryParse(day);
  if (parsed == null) return day;
  final distance = today
      .difference(DateTime.utc(parsed.year, parsed.month, parsed.day))
      .inDays;
  if (distance == 0) return 'Today';
  if (distance == 1) return 'Yesterday';
  return readableDate(day);
}

String? cancellationDescription(LedgerEvent event) {
  final reversal = event.reversal;
  if (reversal == null) return null;
  if (event.day != event.original.read<String>('local_day')) {
    return 'Cash correction: ${money(event.cashEffect)}';
  }
  return '${postingDayLabel(reversal.read<String>('local_day'))} · ${reversal.readNullable<String>('reversal_reason') ?? 'Corrected entry'}';
}
