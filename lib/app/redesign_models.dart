import '../core/display_dates.dart';
export '../core/display_dates.dart' show karachiDay, postingTime;
import '../l10n/redesign_strings.dart';
import 'package:drift/drift.dart' show QueryRow, Variable;
import '../core/finance.dart';
import '../data/shop_database.dart';
import '../data/trade.dart';
import 'design.dart' show roundedRupees;

int wholeRupees(int paisa) => roundedRupees(paisa);

/// Customer-facing immutable line: no accounting or inventory fields.
class ReceiptLine {
  const ReceiptLine({
    required this.name,
    required this.quantity,
    required this.unitPrice,
    required this.amount,
  });
  final String name;
  final int quantity, unitPrice, amount;
}

/// The complete customer-safe receipt projection.
class ReceiptData {
  ReceiptData({
    required this.shop,
    required this.number,
    required this.date,
    required this.time,
    required List<ReceiptLine> items,
    required this.total,
    required this.cancelled,
  }) : items = List.unmodifiable(items);
  final String shop, number, date, time;
  final List<ReceiptLine> items;
  final int total;
  final bool cancelled;
  String get text => [
    shop,
    R.receiptTitle(number),
    '${readableDate(date)} · $time',
    for (final l in items)
      '${l.name}\n${l.quantity} × ${money(l.unitPrice)}  ${money(l.amount)}',
    R.totalText(money(total)),
    R.paidInCash,
    R.thankYou,
    if (cancelled) R.cancelled,
  ].join('\n');
}

class ActivityItem {
  const ActivityItem({
    required this.id,
    required this.type,
    required this.title,
    required this.subtitle,
    required this.day,
    required this.sequence,
    required this.amount,
    required this.cancelled,
    this.productTitle,
    this.postedTime,
  });
  final String id, type, title, subtitle, day;
  final String? productTitle, postedTime;
  final int sequence;
  final int? amount;
  final bool cancelled;
  String get displayTitle => productTitle ?? title;
  String get displaySubtitle {
    final time = postedTime;
    if (time == null) return subtitle;
    if (type == 'SALE') return '${R.sale} · $time';
    if (type == 'PURCHASE') return '${R.purchase} · $time';
    if (type == 'REVERSAL') return '$subtitle · $time';
    final detail = subtitle == time
        ? ''
        : subtitle.endsWith(', $time')
        ? subtitle.substring(0, subtitle.length - time.length - 2).trim()
        : subtitle.trim();
    if (detail.isEmpty || detail == title) return time;
    return '$detail · $time';
  }
}

class HomeSnapshot {
  HomeSnapshot({
    required this.cash,
    required this.stock,
    required this.sales,
    required this.profit,
    required List<ActivityItem> activity,
  }) : activity = List.unmodifiable(activity);
  final int cash, stock, sales, profit;
  final List<ActivityItem> activity;
  factory HomeSnapshot.map({
    required int cash,
    required int stock,
    required List<QueryRow> headers,
    required List<ActivityItem> activity,
    required DateTime now,
  }) {
    var sales = BigInt.zero, profit = BigInt.zero;
    for (final h in headers.where(
      (h) => h.read<String>('local_day') == karachiDay(now),
    )) {
      sales += BigInt.from(h.read<int>('sales_paisa'));
      for (final field in [
        'sales_paisa',
        'other_income_paisa',
        'cash_adjustment_paisa',
      ]) {
        profit += BigInt.from(h.read<int>(field));
      }
      for (final field in ['cogs_paisa', 'expense_paisa', 'stock_loss_paisa']) {
        profit -= BigInt.from(h.read<int>(field));
      }
    }
    return HomeSnapshot(
      cash: cash,
      stock: stock,
      sales: checkedSigned(sales),
      profit: checkedSigned(profit),
      activity: activity.take(6).toList(),
    );
  }
}

class SaleDraftView {
  SaleDraftView({
    required this.total,
    required List<ReceiptLine> lines,
    this.issue,
  }) : lines = List.unmodifiable(lines);
  final int total;
  final List<ReceiptLine> lines;
  final String? issue;
}

class DraftInput {
  const DraftInput(this.id, this.name, this.quantity, this.price, this.stock);
  final String id, name, quantity, price;
  final int stock;
}

SaleDraftView mapDraft({
  required List<DraftInput> inputs,
  required bool sale,
  required String freight,
  int? cash,
}) {
  try {
    return _mapDraft(inputs: inputs, sale: sale, freight: freight, cash: cash);
  } on FormatException {
    return SaleDraftView(total: 0, lines: const [], issue: R.amountRange);
  }
}

SaleDraftView _mapDraft({
  required List<DraftInput> inputs,
  required bool sale,
  required String freight,
  int? cash,
}) {
  final lines = <ReceiptLine>[];
  var total = BigInt.zero;
  for (final l in inputs) {
    final qty = int.tryParse(l.quantity);
    if (qty == null || qty <= 0) {
      return SaleDraftView(
        total: 0,
        lines: lines,
        issue: R.fixQuantity(l.name),
      );
    }
    if (sale && qty > l.stock) {
      return SaleDraftView(
        total: 0,
        lines: lines,
        issue: R.stockError(R.pieces(l.stock)),
      );
    }
    int price;
    try {
      price = parseMoney(l.price.replaceAll(',', ''));
    } catch (_) {
      return SaleDraftView(
        total: 0,
        lines: lines,
        issue: sale ? R.enterPrice(l.name) : R.enterCost(l.name),
      );
    }
    if (!sale && price == 0) {
      return SaleDraftView(total: 0, lines: lines, issue: R.enterCost(l.name));
    }
    final amount = checked(BigInt.from(qty) * BigInt.from(price));
    lines.add(
      ReceiptLine(
        name: l.name,
        quantity: qty,
        unitPrice: price,
        amount: amount,
      ),
    );
    total += BigInt.from(amount);
  }
  try {
    if (!sale) {
      total += BigInt.from(
        parseMoney(
          freight.replaceAll(',', '').isEmpty
              ? '0'
              : freight.replaceAll(',', ''),
        ),
      );
    }
  } catch (_) {
    return SaleDraftView(total: 0, lines: lines, issue: R.freightRequired);
  }
  final amount = checked(total);
  return SaleDraftView(
    total: amount,
    lines: lines,
    issue: inputs.isEmpty
        ? R.addAProduct
        : !sale && cash == null
        ? R.checkingCash
        : !sale && amount > cash!
        ? R.cashGuard(money(cash))
        : null,
  );
}

class TransactionDetail {
  TransactionDetail({
    required this.id,
    required this.type,
    required this.number,
    required this.day,
    required this.time,
    required this.total,
    required List<ReceiptLine> items,
    required this.cancelled,
    this.freight = 0,
    this.stockOnly = false,
    this.note,
    this.reference,
    this.latestId,
    this.latestNumber,
    this.reversalId,
    this.originalId,
  }) : items = List.unmodifiable(items);
  final String id, type, number, day, time;
  final int total, freight;
  final List<ReceiptLine> items;
  final bool cancelled, stockOnly;
  final String? note, reference, latestId, latestNumber, reversalId, originalId;
  String get title => recordLabel(type, existingStock: stockOnly);
  bool get canCancel =>
      id == latestId && type != 'OPENING' && type != 'REVERSAL' && !cancelled;
}

/// Read-only projections. No schema, costing, allocation, or reversal rules here.
class RedesignQueries {
  const RedesignQueries(this.db);
  final ShopDatabase db;
  Future<List<QueryRow>> products() => db.products();
  Future<({int? cash, List<String> recent, Map<String, String> lastCosts})>
  draftStart({required bool sale}) async {
    final cash = sale ? null : await db.cash();
    final rows = await db
        .customSelect(
          "SELECT l.product_id,MAX(t.sequence) n FROM transaction_lines l JOIN transactions t ON t.id=l.transaction_id WHERE t.type IN ('SALE','PURCHASE') GROUP BY l.product_id ORDER BY n DESC LIMIT 5",
        )
        .get();
    return (
      cash: cash,
      recent: rows.map((r) => r.read<String>('product_id')).toList(),
      lastCosts: sale ? const <String, String>{} : await lastPurchaseCosts(),
    );
  }

  Future<HomeSnapshot> home(DateTime now) async {
    final today = await db
        .customSelect(
          'SELECT * FROM transactions WHERE local_day=?',
          variables: [Variable(karachiDay(now))],
        )
        .get();
    final stock =
        (await db
                .customSelect(
                  'SELECT COALESCE(SUM(value_paisa),0) n FROM product_balances',
                )
                .getSingle())
            .read<int>('n');
    return HomeSnapshot.map(
      cash: await db.cash(),
      stock: stock,
      headers: today,
      activity: await activity(limit: 6),
      now: now,
    );
  }

  Future<Map<String, String>> lastPurchaseCosts() async {
    final rows = await db
        .customSelect(
          "SELECT l.product_id,l.unit_price_paisa FROM transaction_lines l JOIN transactions t ON t.id=l.transaction_id WHERE t.type='PURCHASE' AND t.reverses_id IS NULL AND NOT EXISTS (SELECT 1 FROM transactions r WHERE r.reverses_id=t.id) ORDER BY t.sequence DESC",
        )
        .get();
    final result = <String, String>{};
    for (final r in rows) {
      result.putIfAbsent(
        r.read<String>('product_id'),
        () => money(r.read<int>('unit_price_paisa')),
      );
    }
    return result;
  }

  Future<String> number(QueryRow header) async {
    final type = header.read<String>('type');
    final count =
        (await db
                .customSelect(
                  'SELECT COUNT(*) n FROM transactions WHERE type=? AND sequence<=?',
                  variables: [
                    Variable(type),
                    Variable(header.read<int>('sequence')),
                  ],
                )
                .getSingle())
            .read<int>('n');
    return '${switch (type) {
      'SALE' => 'S',
      'PURCHASE' => 'P',
      'EXPENSE' => 'E',
      'REVERSAL' => 'R',
      _ => 'T',
    }}${count.toString().padLeft(3, '0')}';
  }

  Future<List<ReceiptLine>> lines(String id) async => [
    for (final l in await db.transactionLines(id))
      ReceiptLine(
        name: l.read<String>('name'),
        quantity: l.read<int>('quantity'),
        unitPrice: l.read<int>('unit_price_paisa'),
        amount: checked(
          BigInt.from(l.read<int>('quantity')) *
              BigInt.from(l.read<int>('unit_price_paisa')),
        ),
      ),
  ];
  Future<ReceiptData> receipt(String id) async {
    final h = await db.transactionHeader(id);
    if (h.read<String>('type') != 'SALE') {
      throw StateError('Receipts are available for sales only.');
    }
    final shop = await db
        .customSelect('SELECT business_name FROM settings')
        .getSingle();
    final cancelled =
        (await db
                .customSelect(
                  'SELECT id FROM transactions WHERE reverses_id=?',
                  variables: [Variable(id)],
                )
                .get())
            .isNotEmpty;
    return ReceiptData(
      shop: shop.read<String>('business_name'),
      number: await number(h),
      date: h.read<String>('local_day'),
      time: postingTime(h.read<String>('posted_at_utc')),
      items: await lines(id),
      total: h.read<int>('total_paisa'),
      cancelled: cancelled,
    );
  }

  Future<TransactionDetail> detail(String id) async {
    final h = await db.transactionHeader(id);
    final type = h.read<String>('type');
    final history = await db.history();
    final latest = await db.cancellableId();
    final latestHeader = history
        .where((h) => h.read<String>('id') == latest)
        .firstOrNull;
    final reversal = history
        .where((h) => h.readNullable<String>('reverses_id') == id)
        .firstOrNull;
    final rawLines = await db.transactionLines(id);
    final detailItems = [
      for (final l in rawLines)
        ReceiptLine(
          name: l.read<String>('name'),
          quantity: l.read<int>('quantity'),
          unitPrice: l.read<int>('unit_price_paisa'),
          amount: checked(
            BigInt.from(l.read<int>('quantity')) *
                BigInt.from(l.read<int>('unit_price_paisa')),
          ),
        ),
    ];
    final freight = type == 'PURCHASE'
        ? checked(
            rawLines.fold(
              BigInt.zero,
              (sum, l) =>
                  sum + BigInt.from(l.read<int>('allocated_freight_paisa')),
            ),
          )
        : 0;
    final stockOnly =
        type != 'SALE' &&
        type != 'PURCHASE' &&
        detailItems.isNotEmpty &&
        (await db.cashDetails(id)).isEmpty;
    return TransactionDetail(
      id: id,
      type: type,
      number: await number(h),
      day: h.read<String>('local_day'),
      time: postingTime(h.read<String>('posted_at_utc')),
      total: h.read<int>('total_paisa'),
      freight: freight,
      items: detailItems,
      stockOnly: stockOnly,
      cancelled: reversal != null,
      note: h.readNullable<String>('note'),
      reference: h.readNullable<String>('invoice_reference'),
      latestId: latest,
      latestNumber: latestHeader == null ? null : await number(latestHeader),
      reversalId: reversal?.read<String>('id'),
      originalId: h.readNullable<String>('reverses_id'),
    );
  }

  Future<List<ActivityItem>> activity({
    String? filter,
    String? from,
    String? to,
    int limit = 50,
    int offset = 0,
    int? beforeSequence,
  }) async {
    final conditions = <String>[];
    final args = <Variable>[];
    if (filter != null) {
      final types = switch (filter) {
        'CASH' => [
          'EXPENSE',
          'INCOME',
          'INVESTMENT',
          'WITHDRAWAL',
          'CASH_ADJUSTMENT',
        ],
        'STOCK' => ['STOCK_LOSS', 'OPENING'],
        _ => [filter],
      };
      conditions.add(
        "COALESCE(o.type,t.type) IN (${List.filled(types.length, '?').join(',')})",
      );
      args.addAll(types.map(Variable.new));
    }
    if (beforeSequence != null) {
      conditions.add('t.sequence<?');
      args.add(Variable(beforeSequence));
    }
    if (from != null) {
      conditions.add('t.local_day>=?');
      args.add(Variable(from));
    }
    if (to != null) {
      conditions.add('t.local_day<=?');
      args.add(Variable(to));
    }
    args.addAll([Variable(limit), Variable(offset)]);
    final rows = await db
        .customSelect(
          'SELECT t.*,o.type original_type,o.posted_at_utc original_time, EXISTS(SELECT 1 FROM transactions r WHERE r.reverses_id=t.id) cancelled, EXISTS(SELECT 1 FROM transaction_lines l WHERE l.transaction_id=t.reverses_id) original_has_lines, (SELECT c.category FROM cash_movements c WHERE c.transaction_id=t.id LIMIT 1) cash_category, (SELECT SUM(c.signed_amount_paisa) FROM cash_movements c WHERE c.transaction_id=t.id) cash FROM transactions t LEFT JOIN transactions o ON o.id=t.reverses_id ${conditions.isEmpty ? '' : 'WHERE ${conditions.join(' AND ')}'} ORDER BY t.sequence DESC LIMIT ? OFFSET ?',
          variables: args,
        )
        .get();
    final result = <ActivityItem>[];
    for (final h in rows) {
      final id = h.read<String>('id'), type = h.read<String>('type');
      final ls = await lines(id);
      final cash = h.readNullable<int>('cash');
      final existingStock =
          (type == 'INVESTMENT' && ls.isNotEmpty && cash == null) ||
          (type == 'REVERSAL' &&
              h.read<String>('original_type') == 'INVESTMENT' &&
              h.read<int>('original_has_lines') != 0 &&
              cash == null);
      final label = recordLabel(
        type == 'REVERSAL' ? h.read<String>('original_type') : type,
        existingStock: existingStock,
      );
      final time = postingTime(h.read<String>('posted_at_utc'));
      final note = h.readNullable<String>('note')?.trim() ?? '';
      final subtitle = type == 'CASH_ADJUSTMENT'
          ? R.countedCash(time)
          : type == 'STOCK_LOSS' && ls.isNotEmpty
          ? '${ls.first.name} × ${ls.first.quantity}, $time'
          : type == 'REVERSAL'
          ? R.reverses(
              postingTime(h.read<String>('original_time')),
              label.toLowerCase(),
            )
          : (type == 'SALE' || existingStock) && ls.isNotEmpty
          ? '${ls.first.name}${ls.length == 1 ? ' × ${ls.first.quantity}' : ' + ${ls.length - 1} more'}, $time'
          : ls.isNotEmpty
          ? R.itemTime(R.items(ls.length), time)
          : note.isNotEmpty && type == 'EXPENSE'
          ? '$note, $time'
          : time;
      result.add(
        ActivityItem(
          id: id,
          type: type,
          title: type == 'REVERSAL'
              ? R.cancelledRecord(label)
              : type == 'EXPENSE' &&
                    h.readNullable<String>('cash_category') != null
              ? '$label, ${h.read<String>('cash_category')}'
              : label,
          subtitle: subtitle,
          productTitle: (type == 'SALE' || type == 'PURCHASE') && ls.isNotEmpty
              ? '${ls.first.name}${ls.length == 1 ? '' : ' + ${ls.length - 1} more'}'
              : null,
          postedTime: time,
          day: h.read<String>('local_day'),
          sequence: h.read<int>('sequence'),
          amount: type == 'OPENING' || type == 'STOCK_LOSS'
              ? null
              : h.readNullable<int>('cash'),
          cancelled: h.read<int>('cancelled') != 0,
        ),
      );
    }
    return result;
  }
}

String recordLabel(String type, {bool existingStock = false}) => switch (type) {
  'SALE' => R.sale,
  'PURCHASE' => R.purchase,
  'OPENING' => R.openingStock,
  'INVESTMENT' => existingStock ? 'Existing stock added' : R.investment,
  'INCOME' => R.income,
  'WITHDRAWAL' => R.withdrawal,
  'STOCK_LOSS' => R.stockLoss,
  'CASH_ADJUSTMENT' => R.cashAdjustment,
  'EXPENSE' => R.expense,
  _ => R.cancellation,
};

/// Application command adapter: presentation submits a validated draft only.
class TradeApplication {
  const TradeApplication(this.db);
  final ShopDatabase db;
  Future<QueryRow> createProduct({
    required String name,
    required String code,
    required String category,
    required String price,
  }) async {
    if (name.trim().isEmpty) throw const FormatException(R.nameRequired);
    final before = (await db.products())
        .map((p) => p.read<String>('id'))
        .toSet();
    await db.addProduct(
      name,
      code,
      category,
      parseMoney(
        price.replaceAll(',', '').isEmpty ? '0' : price.replaceAll(',', ''),
      ),
      null,
    );
    return (await db.products()).singleWhere(
      (p) => !before.contains(p.read<String>('id')),
    );
  }

  Future<String> post({
    required String operation,
    required bool sale,
    required List<DraftInput> inputs,
    required String freight,
    required String note,
    required String reference,
    bool acknowledge = false,
  }) async {
    final prior = await db
        .customSelect(
          'SELECT id FROM transactions WHERE operation_id=?',
          variables: [Variable(operation)],
        )
        .getSingleOrNull();
    if (prior != null) return prior.read<String>('id');
    final draft = mapDraft(
      inputs: inputs,
      sale: sale,
      freight: freight,
      cash: sale ? null : await db.cash(),
    );
    if (draft.issue != null) throw StateError(draft.issue!);
    return db.postTrade(
      operationId: operation,
      sale: sale,
      lines: [
        for (var i = 0; i < inputs.length; i++)
          TradeLine(
            inputs[i].id,
            draft.lines[i].quantity,
            draft.lines[i].unitPrice,
          ),
      ],
      freight: sale
          ? 0
          : parseMoney(
              freight.replaceAll(',', '').isEmpty
                  ? '0'
                  : freight.replaceAll(',', ''),
            ),
      note: note,
      reference: reference,
      acknowledgeLowPrice: acknowledge,
    );
  }
}

/// Cancellation delegates unchanged reversal rules to the existing command.
class CancellationApplication {
  const CancellationApplication(this.db);
  final ShopDatabase db;
  Future<void> cancel({
    required String id,
    required String operation,
    required String reason,
  }) async {
    await db.cancelLatest(
      operationId: operation,
      originalId: id,
      reason: reason,
    );
  }
}
