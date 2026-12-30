import '../core/display_dates.dart';
export '../core/display_dates.dart' show karachiDay, postingTime;
export '../core/imei.dart'
    show
        TrackingMode,
        ImeiCondition,
        PtaStatus,
        ImeiUnitStatus,
        ImeiUnitInput,
        ImeiLuhnWarning,
        normalizeImei,
        isValidImeiDigits,
        isValidLuhn,
        inspectImei,
        validateImeiInput,
        validateImeiBatch;
import '../l10n/redesign_strings.dart';
import 'package:drift/drift.dart' show QueryRow, Variable;
import '../core/finance.dart';
import '../data/shop_database.dart';
import '../data/trade.dart';
import 'design.dart' show roundedRupees;

int wholeRupees(int paisa) => roundedRupees(paisa);

/// Customer-safe IMEI detail printed on a sale receipt.
///
/// Strictly excludes cost, profit, freight, internal unit IDs, and private notes.
class ReceiptImeiDetail {
  const ReceiptImeiDetail({
    required this.imei1,
    this.imei2,
    required this.condition,
    this.ptaStatus,
  });

  final String imei1;
  final String? imei2;
  final ImeiCondition condition;
  final PtaStatus? ptaStatus;

  /// Non-null ONLY when `condition == ImeiCondition.used` and `ptaStatus != null`.
  String? get usedPtaLabel =>
      condition == ImeiCondition.used && ptaStatus != null
      ? '${condition.label} · ${ptaStatus!.label}'
      : null;
}

/// Owner-only projection of a serialized IMEI unit (includes landed cost & notes).
///
/// Never embed directly in [ReceiptData]; convert via [toReceiptDetail].
class ImeiUnitView {
  const ImeiUnitView({
    required this.id,
    required this.productId,
    required this.productName,
    required this.imei1,
    this.imei2,
    required this.costPaisa,
    required this.condition,
    this.ptaStatus,
    required this.status,
    required this.purchaseTxId,
    this.saleTxId,
    this.notes,
    required this.createdAtUtc,
    this.defaultSalePricePaisa = 0,
    this.lineId,
    this.linkEvent,
  });

  final String id;
  final String productId;
  final String productName;
  final String imei1;
  final String? imei2;
  final int costPaisa;
  final ImeiCondition condition;
  final PtaStatus? ptaStatus;
  final ImeiUnitStatus status;
  final String purchaseTxId;
  final String? saleTxId;
  final String? notes;
  final String createdAtUtc;
  final int defaultSalePricePaisa;
  final String? lineId;
  final String? linkEvent;

  String get conditionBadge =>
      condition == ImeiCondition.used && ptaStatus != null
      ? '${condition.label} · ${ptaStatus!.label}'
      : condition.label;

  /// Exact owner profit for selling this unit at [salePricePaisa].
  int profitForPrice(int salePricePaisa) =>
      checkedSigned(BigInt.from(salePricePaisa) - BigInt.from(costPaisa));

  /// Converts to a strictly customer-safe receipt detail.
  ReceiptImeiDetail toReceiptDetail() => ReceiptImeiDetail(
    imei1: imei1,
    imei2: imei2,
    condition: condition,
    ptaStatus: ptaStatus,
  );

  factory ImeiUnitView.fromRow(QueryRow row) => ImeiUnitView(
    id: row.read<String>('id'),
    productId: row.read<String>('product_id'),
    productName: row.read<String>('product_name'),
    imei1: row.read<String>('imei1'),
    imei2: row.readNullable<String>('imei2'),
    costPaisa: row.read<int>('cost_paisa'),
    condition: ImeiCondition.fromSql(row.read<String>('condition')),
    ptaStatus: PtaStatus.tryFromSql(row.readNullable<String>('pta_status')),
    status: ImeiUnitStatus.fromSql(row.read<String>('status')),
    purchaseTxId: row.read<String>('purchase_tx_id'),
    saleTxId: row.readNullable<String>('sale_tx_id'),
    notes: row.readNullable<String>('notes'),
    createdAtUtc: row.read<String>('created_at_utc'),
    defaultSalePricePaisa: row.data.containsKey('default_sale_price_paisa')
        ? row.read<int>('default_sale_price_paisa')
        : 0,
    lineId: row.data.containsKey('link_line_id')
        ? row.readNullable<String>('link_line_id')
        : null,
    linkEvent: row.data.containsKey('link_event')
        ? row.readNullable<String>('link_event')
        : null,
  );
}

/// Owner-only exact cost and profit summary for selected IMEI units on a sale.
class ImeiLineProfitSummary {
  const ImeiLineProfitSummary({
    required this.totalCostPaisa,
    required this.totalRevenuePaisa,
    required this.profitPaisa,
  });

  final int totalCostPaisa;
  final int totalRevenuePaisa;
  final int profitPaisa;

  bool get isBelowCost => totalRevenuePaisa < totalCostPaisa;

  static ImeiLineProfitSummary compute({
    required List<ImeiUnitView> units,
    required int unitSalePricePaisa,
  }) {
    final cost = checked(
      units.fold(BigInt.zero, (sum, u) => sum + BigInt.from(u.costPaisa)),
    );
    final revenue = checked(
      BigInt.from(units.length) * BigInt.from(unitSalePricePaisa),
    );
    return ImeiLineProfitSummary(
      totalCostPaisa: cost,
      totalRevenuePaisa: revenue,
      profitPaisa: checkedSigned(BigInt.from(revenue) - BigInt.from(cost)),
    );
  }
}

/// Customer-facing immutable line: no accounting or inventory fields.
class ReceiptLine {
  const ReceiptLine({
    required this.name,
    required this.quantity,
    required this.unitPrice,
    required this.amount,
    this.imeiUnits = const [],
  });
  final String name;
  final int quantity, unitPrice, amount;
  final List<ReceiptImeiDetail> imeiUnits;
}

/// Customer-safe return status badge for a sale receipt (no accounting fields).
enum ReceiptReturnStatus { none, partial, full }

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
    this.returnStatus = ReceiptReturnStatus.none,
    this.paidPaisa,
    this.accountName,
  }) : items = List.unmodifiable(items);
  final String shop, number, date, time;
  final List<ReceiptLine> items;
  final int total;
  final bool cancelled;
  final ReceiptReturnStatus returnStatus;
  final int? paidPaisa;
  final String? accountName;

  int get effectivePaidPaisa => (paidPaisa ?? total).clamp(0, total);
  int get balanceDuePaisa => (total - effectivePaidPaisa).clamp(0, total);
  bool get isFullCash => balanceDuePaisa == 0;
  String get paymentBadgeLabel {
    if (isFullCash) return R.paidInCash;
    if (effectivePaidPaisa == 0) return 'On account';
    return 'Partial payment';
  }

  String get text => [
    shop,
    R.receiptTitle(number),
    '${readableDate(date)} · $time',
    if (accountName != null && accountName!.trim().isNotEmpty)
      accountName!.trim(),
    for (final l in items) ...[
      '${l.name}\n${l.quantity} × ${money(l.unitPrice)}  ${money(l.amount)}',
      for (final u in l.imeiUnits) ...[
        'IMEI: ${u.imei1}',
        if (u.imei2 != null) 'IMEI 2: ${u.imei2}',
        if (u.usedPtaLabel != null) u.usedPtaLabel!,
      ],
    ],
    R.totalText(money(total)),
    if (!isFullCash) ...[
      'Paid: ${money(effectivePaidPaisa)}',
      'Balance due: ${money(balanceDuePaisa)}',
    ],
    paymentBadgeLabel,
    R.thankYou,
    if (cancelled)
      R.cancelled
    else if (returnStatus == ReceiptReturnStatus.full)
      'Returned'
    else if (returnStatus == ReceiptReturnStatus.partial)
      'Partially returned',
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
    if (type == 'SALE_RETURN') return 'Sale return · $time';
    if (type == 'PURCHASE_RETURN') return 'Purchase return · $time';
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
  const DraftInput(
    this.id,
    this.name,
    this.quantity,
    this.price,
    this.stock, {
    this.trackingMode = TrackingMode.quantity,
    this.imeiUnits,
    this.imeiUnitIds,
  });
  final String id, name, quantity, price;
  final int stock;
  final TrackingMode trackingMode;
  final List<ImeiUnitInput>? imeiUnits;
  final List<String>? imeiUnitIds;
  bool get isImei => trackingMode == TrackingMode.imei;
}

SaleDraftView mapDraft({
  required List<DraftInput> inputs,
  required bool sale,
  required String freight,
  int? cash,
  bool checkCash = true,
}) {
  try {
    return _mapDraft(
      inputs: inputs,
      sale: sale,
      freight: freight,
      cash: cash,
      checkCash: checkCash,
    );
  } on FormatException {
    return SaleDraftView(total: 0, lines: const [], issue: R.amountRange);
  }
}

SaleDraftView _mapDraft({
  required List<DraftInput> inputs,
  required bool sale,
  required String freight,
  int? cash,
  bool checkCash = true,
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
    if (l.isImei) {
      if (!sale && (l.imeiUnits == null || l.imeiUnits!.length != qty)) {
        return SaleDraftView(
          total: 0,
          lines: lines,
          issue:
              'Add $qty IMEI ${qty == 1 ? 'number' : 'numbers'} for ${l.name}.',
        );
      }
      if (sale && (l.imeiUnitIds == null || l.imeiUnitIds!.length != qty)) {
        return SaleDraftView(
          total: 0,
          lines: lines,
          issue:
              'Select $qty IMEI ${qty == 1 ? 'unit' : 'units'} for ${l.name}.',
        );
      }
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
        : !sale && checkCash && cash == null
        ? R.checkingCash
        : !sale && checkCash && amount > cash!
        ? R.cashGuard(money(cash))
        : null,
  );
}

/// Returnable quantity and stock context for one line of a sale or purchase.
class ReturnableLine {
  const ReturnableLine({
    required this.lineId,
    required this.productId,
    required this.name,
    required this.originalQty,
    required this.alreadyReturnedQty,
    required this.remainingReturnableQty,
    required this.currentStockQty,
    required this.unitPricePaisa,
    required this.remainingCostPaisa,
    this.trackingMode = TrackingMode.quantity,
    this.returnableImeiUnits = const [],
  });

  final String lineId;
  final String productId;
  final String name;
  final int originalQty;
  final int alreadyReturnedQty;
  final int remainingReturnableQty;
  final int currentStockQty;
  final int unitPricePaisa;
  final int remainingCostPaisa;
  final TrackingMode trackingMode;
  final List<ImeiUnitView> returnableImeiUnits;

  bool get isImeiTracked => trackingMode == TrackingMode.imei;

  /// Purchase return cap: cannot return more than unsold stock or remaining purchase qty.
  int get maxPurchaseReturnQty => isImeiTracked
      ? returnableImeiUnits.length
      : remainingReturnableQty < currentStockQty
      ? remainingReturnableQty
      : currentStockQty;
}

/// Summary of a linked SALE_RETURN or PURCHASE_RETURN displayed on an original entry.
class LinkedReturnSummary {
  const LinkedReturnSummary({
    required this.id,
    required this.type,
    required this.number,
    required this.day,
    required this.time,
    required this.total,
    required this.cancelled,
  });

  final String id;
  final String type;
  final String number;
  final String day;
  final String time;
  final int total;
  final bool cancelled;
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
    this.linkedOriginalId,
    this.linkedOriginalNumber,
    List<LinkedReturnSummary> linkedReturns = const [],
    List<ReturnableLine> returnableLines = const [],
    this.availableCash = 0,
    this.reversalCashImpact = 0,
    this.reverseBlockedReason,
    this.returnStatus = ReceiptReturnStatus.none,
    this.reason,
    List<String?> itemDispositions = const [],
    List<List<ImeiUnitView>> itemImeiUnits = const [],
    List<int> itemCosts = const [],
    this.returnProfitAdjustmentPaisa = 0,
    this.accountId,
    this.accountName,
    this.accountBalancePaisa = 0,
    this.paidPaisa = 0,
  }) : items = List.unmodifiable(items),
       linkedReturns = List.unmodifiable(linkedReturns),
       returnableLines = List.unmodifiable(returnableLines),
       itemDispositions = List.unmodifiable(itemDispositions),
       itemImeiUnits = List.unmodifiable([
         for (final list in itemImeiUnits)
           List<ImeiUnitView>.unmodifiable(list),
       ]),
       itemCosts = List.unmodifiable(itemCosts);
  final String id, type, number, day, time;
  final int total,
      freight,
      availableCash,
      reversalCashImpact,
      returnProfitAdjustmentPaisa,
      accountBalancePaisa,
      paidPaisa;
  final List<ReceiptLine> items;
  final bool cancelled, stockOnly;
  final String? note,
      reference,
      latestId,
      latestNumber,
      reversalId,
      originalId,
      linkedOriginalId,
      linkedOriginalNumber,
      reverseBlockedReason,
      reason,
      accountId,
      accountName;
  final List<LinkedReturnSummary> linkedReturns;
  final List<ReturnableLine> returnableLines;
  final ReceiptReturnStatus returnStatus;
  final List<String?> itemDispositions;

  /// Owner-only per-line IMEI units (parallel to [items]), including unit cost & notes.
  final List<List<ImeiUnitView>> itemImeiUnits;

  /// Owner-only per-line cost in paisa (parallel to [items]).
  final List<int> itemCosts;

  /// Owner-only exact profit for a sale (`null` for non-sales), adjusted for active returns.
  int? get saleProfitPaisa {
    if (type != 'SALE' || itemCosts.length != items.length) return null;
    final cost = itemCosts.fold(BigInt.zero, (s, c) => s + BigInt.from(c));
    return checkedSigned(
      BigInt.from(total) - cost + BigInt.from(returnProfitAdjustmentPaisa),
    );
  }

  String get title => recordLabel(type, existingStock: stockOnly);
  bool get hasActiveLinkedReturns => linkedReturns.any((r) => !r.cancelled);
  bool get canCancel =>
      id == latestId &&
      type != 'OPENING' &&
      type != 'REVERSAL' &&
      !cancelled &&
      !hasActiveLinkedReturns;
  bool get canReverse =>
      !canCancel &&
      !cancelled &&
      const {
        'EXPENSE',
        'WITHDRAWAL',
        'INCOME',
        'INVESTMENT',
        'ACCOUNT_OPENING',
        'RECEIVE',
        'PAY',
      }.contains(type);
  bool get canReturn =>
      !cancelled &&
      (type == 'SALE' || type == 'PURCHASE') &&
      returnableLines.any((l) => l.remainingReturnableQty > 0);
}

/// Read-only projections. No schema, costing, allocation, or reversal rules here.
class RedesignQueries {
  const RedesignQueries(this.db);
  final ShopDatabase db;
  Future<List<QueryRow>> products() => db.products();
  Future<bool> hasProductMovements(String productId) =>
      db.hasProductMovements(productId);

  /// Active `IN_STOCK` IMEI units for [productId], oldest first.
  Future<List<ImeiUnitView>> inStockImeiUnits(String productId) async => [
    for (final row in await db.inStockImeiUnits(productId))
      ImeiUnitView.fromRow(row),
  ];

  /// All active `IN_STOCK` IMEI units across the shop.
  Future<List<ImeiUnitView>> allInStockImeiUnits() async => [
    for (final row in await db.allInStockImeiUnits()) ImeiUnitView.fromRow(row),
  ];

  /// Finds the active `IN_STOCK` unit matching full 15-digit [imei15] on `imei1` or `imei2`.
  Future<ImeiUnitView?> findActiveImeiUnit(String imei15) async {
    final row = await db.findActiveImeiUnit(imei15);
    return row == null ? null : ImeiUnitView.fromRow(row);
  }

  /// Product IDs matching any partial or full `imei1` or `imei2` on `IN_STOCK` units.
  Future<Set<String>> searchProductIdsMatchingImei(String digitsQuery) =>
      db.searchProductIdsMatchingImei(digitsQuery);

  /// Searches products by model name, code, OR active `imei1`/`imei2` substring.
  Future<List<QueryRow>> searchProducts(
    String query, {
    bool activeOnly = false,
  }) async {
    final all = await db.products();
    final filtered = activeOnly
        ? all.where((p) => p.read<int>('active') == 1).toList()
        : all;
    final trimmed = query.trim();
    if (trimmed.isEmpty) return filtered;
    final needle = normalize(trimmed);
    final codeNeedle = trimmed.toUpperCase();
    final imeiMatchedIds = await db.searchProductIdsMatchingImei(trimmed);
    return [
      for (final p in filtered)
        if (p.read<String>('normalized_name').contains(needle) ||
            (p
                    .readNullable<String>('code')
                    ?.toUpperCase()
                    .contains(codeNeedle) ??
                false) ||
            imeiMatchedIds.contains(p.read<String>('id')))
          p,
    ];
  }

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
      'SALE_RETURN' => 'SR',
      'PURCHASE_RETURN' => 'PR',
      'ACCOUNT_OPENING' => 'AO',
      'RECEIVE' => 'RC',
      'PAY' => 'PY',
      'EXPENSE' => 'E',
      'REVERSAL' => 'R',
      _ => 'T',
    }}${count.toString().padLeft(3, '0')}';
  }

  Future<List<ReceiptLine>> lines(String id, {String? imeiEvent}) async {
    final rawLines = await db.transactionLines(id);
    final imeiByLine = <String, List<ReceiptImeiDetail>>{};
    if (imeiEvent != null) {
      for (final row in await db.transactionImeiUnits(id, event: imeiEvent)) {
        final lineId = row.read<String>('link_line_id');
        imeiByLine
            .putIfAbsent(lineId, () => [])
            .add(ImeiUnitView.fromRow(row).toReceiptDetail());
      }
    }
    return [
      for (final l in rawLines)
        ReceiptLine(
          name: l.read<String>('name'),
          quantity: l.read<int>('quantity'),
          unitPrice: l.read<int>('unit_price_paisa'),
          amount: checked(
            BigInt.from(l.read<int>('quantity')) *
                BigInt.from(l.read<int>('unit_price_paisa')),
          ),
          imeiUnits: List.unmodifiable(
            imeiByLine[l.read<String>('id')] ?? const <ReceiptImeiDetail>[],
          ),
        ),
    ];
  }

  /// Computes returnable line breakdown for a SALE or PURCHASE transaction.
  Future<List<ReturnableLine>> returnableLines(String transactionId) async {
    final h = await db.transactionHeader(transactionId);
    final type = h.read<String>('type');
    if (type != 'SALE' && type != 'PURCHASE') return const [];
    final reversed = await db
        .customSelect(
          'SELECT id FROM transactions WHERE reverses_id=?',
          variables: [Variable(transactionId)],
        )
        .get();
    if (reversed.isNotEmpty) return const [];
    final returnType = type == 'SALE' ? 'SALE_RETURN' : 'PURCHASE_RETURN';
    final returned = await db.returnedLineTotals(
      transactionId,
      returnType: returnType,
    );
    final rawLines = await db
        .customSelect(
          'SELECT l.*, p.name, p.tracking_mode, COALESCE(b.quantity, 0) AS current_stock '
          'FROM transaction_lines l '
          'JOIN products p ON p.id=l.product_id '
          'LEFT JOIN product_balances b ON b.product_id=l.product_id '
          'WHERE l.transaction_id=?',
          variables: [Variable(transactionId)],
        )
        .get();

    final returnableImeiByLine = <String, List<ImeiUnitView>>{};
    final linkEvent = type == 'SALE' ? 'OUT' : 'IN';
    for (final row in await db.transactionImeiUnits(
      transactionId,
      event: linkEvent,
    )) {
      final status = row.read<String>('status');
      final eligible = type == 'SALE'
          ? status == ImeiUnitStatus.sold.sqlValue &&
                row.readNullable<String>('sale_tx_id') == transactionId
          : status == ImeiUnitStatus.inStock.sqlValue;
      if (!eligible) continue;
      final lineId = row.read<String>('link_line_id');
      returnableImeiByLine
          .putIfAbsent(lineId, () => [])
          .add(ImeiUnitView.fromRow(row));
    }

    return [
      for (final l in rawLines)
        () {
          final lineId = l.read<String>('id');
          final origQty = l.read<int>('quantity');
          final origCost = l.read<int>('cost_paisa');
          final mode = TrackingMode.fromSql(l.read<String>('tracking_mode'));
          final prior = returned[lineId];
          final retQty = prior?.qty ?? 0;
          final retCost = prior?.cost ?? 0;
          final remQty = origQty - retQty;
          final remCost = origCost - retCost;
          return ReturnableLine(
            lineId: lineId,
            productId: l.read<String>('product_id'),
            name: l.read<String>('name'),
            originalQty: origQty,
            alreadyReturnedQty: retQty,
            remainingReturnableQty: remQty < 0 ? 0 : remQty,
            currentStockQty: l.read<int>('current_stock'),
            unitPricePaisa: l.read<int>('unit_price_paisa'),
            remainingCostPaisa: remCost < 0 ? 0 : remCost,
            trackingMode: mode,
            returnableImeiUnits: List.unmodifiable(
              returnableImeiByLine[lineId] ?? const <ImeiUnitView>[],
            ),
          );
        }(),
    ];
  }

  ReceiptReturnStatus _returnStatusForLines(
    List<ReturnableLine> returnable, {
    required bool cancelled,
  }) {
    if (cancelled || returnable.isEmpty) return ReceiptReturnStatus.none;
    var origTotal = 0;
    var retTotal = 0;
    for (final l in returnable) {
      origTotal += l.originalQty;
      retTotal += l.alreadyReturnedQty;
    }
    if (retTotal <= 0) return ReceiptReturnStatus.none;
    if (retTotal >= origTotal) return ReceiptReturnStatus.full;
    return ReceiptReturnStatus.partial;
  }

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
    final returnable = cancelled
        ? const <ReturnableLine>[]
        : await returnableLines(id);
    final accountId = h.readNullable<String>('account_id');
    final account = accountId == null ? null : await db.getAccount(accountId);
    final paidPaisa = h.readNullable<int>('paid_paisa');
    return ReceiptData(
      shop: shop.read<String>('business_name'),
      number: await number(h),
      date: h.read<String>('local_day'),
      time: postingTime(h.read<String>('posted_at_utc')),
      items: await lines(id, imeiEvent: 'OUT'),
      total: h.read<int>('total_paisa'),
      cancelled: cancelled,
      returnStatus: _returnStatusForLines(returnable, cancelled: cancelled),
      paidPaisa: paidPaisa,
      accountName: account?.name,
    );
  }

  Future<TransactionDetail> detail(String id) async {
    final h = await db.transactionHeader(id);
    final type = h.read<String>('type');
    final history = await db.history();
    final latest = await db.cancellableId();
    final latestHeader = history
        .where((row) => row.read<String>('id') == latest)
        .firstOrNull;
    final reversal = history
        .where((row) => row.readNullable<String>('reverses_id') == id)
        .firstOrNull;
    final rawLines = await db.transactionLines(id);
    final txImeiByLine = <String, List<ImeiUnitView>>{};
    for (final row in await db.transactionImeiUnits(id)) {
      final lineId = row.read<String>('link_line_id');
      txImeiByLine.putIfAbsent(lineId, () => []).add(ImeiUnitView.fromRow(row));
    }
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
          imeiUnits: List.unmodifiable([
            for (final u in txImeiByLine[l.read<String>('id')] ?? const [])
              u.toReceiptDetail(),
          ]),
        ),
    ];
    final itemImeiUnits = [
      for (final l in rawLines)
        txImeiByLine[l.read<String>('id')] ?? const <ImeiUnitView>[],
    ];
    final itemCosts = [for (final l in rawLines) l.read<int>('cost_paisa')];
    final itemDispositions = [
      for (final l in rawLines) l.readNullable<String>('return_disposition'),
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
    final cashRows = await db.cashDetails(id);
    final stockOnly =
        type != 'SALE' &&
        type != 'PURCHASE' &&
        type != 'SALE_RETURN' &&
        type != 'PURCHASE_RETURN' &&
        detailItems.isNotEmpty &&
        cashRows.isEmpty;
    final availableCash = await db.cash();
    final cancelled = reversal != null;

    final linkedOriginalId = h.readNullable<String>('linked_transaction_id');
    String? linkedOriginalNumber;
    if (linkedOriginalId != null) {
      final origHeader = history
          .where((row) => row.read<String>('id') == linkedOriginalId)
          .firstOrNull;
      if (origHeader != null) {
        linkedOriginalNumber = await number(origHeader);
      }
    }

    final rawLinkedReturns = (type == 'SALE' || type == 'PURCHASE')
        ? await db.linkedReturns(id)
        : const <QueryRow>[];
    final linkedReturns = <LinkedReturnSummary>[
      for (final lr in rawLinkedReturns)
        LinkedReturnSummary(
          id: lr.read<String>('id'),
          type: lr.read<String>('type'),
          number: await number(lr),
          day: lr.read<String>('local_day'),
          time: postingTime(lr.read<String>('posted_at_utc')),
          total: lr.read<int>('total_paisa'),
          cancelled: lr.read<int>('cancelled') != 0,
        ),
    ];

    final returnable = !cancelled && (type == 'SALE' || type == 'PURCHASE')
        ? await returnableLines(id)
        : const <ReturnableLine>[];
    final returnStatus = _returnStatusForLines(
      returnable,
      cancelled: cancelled,
    );

    final reversalCashImpact = checkedSigned(
      -cashRows.fold(
        BigInt.zero,
        (sum, r) => sum + BigInt.from(r.read<int>('signed_amount_paisa')),
      ),
    );
    String? reverseBlockedReason;
    if (!cancelled &&
        const {
          'EXPENSE',
          'WITHDRAWAL',
          'INCOME',
          'INVESTMENT',
          'ACCOUNT_OPENING',
          'RECEIVE',
          'PAY',
        }.contains(type)) {
      if (cashRows.isNotEmpty) {
        if (BigInt.from(availableCash) + BigInt.from(reversalCashImpact) <
            BigInt.zero) {
          reverseBlockedReason =
              'Not enough cash. Available ${money(availableCash)}.';
        }
      } else if (type == 'INVESTMENT' && rawLines.isNotEmpty) {
        final stockRows = await db
            .customSelect(
              'SELECT m.product_id, m.source_line_id, m.quantity_delta, p.name, p.tracking_mode, COALESCE(b.quantity, 0) AS current_qty '
              'FROM stock_movements m '
              'JOIN products p ON p.id=m.product_id '
              'LEFT JOIN product_balances b ON b.product_id=m.product_id '
              'WHERE m.transaction_id=?',
              variables: [Variable(id)],
            )
            .get();
        for (final row in stockRows) {
          final need = row.read<int>('quantity_delta');
          final cur = row.read<int>('current_qty');
          final mode = TrackingMode.fromSql(row.read<String>('tracking_mode'));
          if (mode == TrackingMode.imei) {
            final units =
                txImeiByLine[row.read<String>('source_line_id')] ?? const [];
            final inStockCount = units
                .where((u) => u.status == ImeiUnitStatus.inStock)
                .length;
            if (units.length != need || inStockCount != need) {
              reverseBlockedReason =
                  'Only $inStockCount ${inStockCount == 1 ? 'unit' : 'units'} of ${row.read<String>('name')} from this entry currently in stock.';
              break;
            }
          } else if (cur < need) {
            reverseBlockedReason =
                'Only $cur ${cur == 1 ? 'piece' : 'pieces'} of ${row.read<String>('name')} currently in stock.';
            break;
          }
        }
      }
    }

    var returnProfitAdjBig = BigInt.zero;
    if (type == 'SALE') {
      for (final lr in rawLinkedReturns) {
        if (lr.read<int>('cancelled') == 0 &&
            lr.read<String>('type') == 'SALE_RETURN') {
          returnProfitAdjBig +=
              BigInt.from(lr.read<int>('sales_paisa')) -
              BigInt.from(lr.read<int>('cogs_paisa')) -
              BigInt.from(lr.read<int>('stock_loss_paisa'));
        }
      }
    }
    final returnProfitAdjustmentPaisa = checkedSigned(returnProfitAdjBig);
    final accountId = h.readNullable<String>('account_id');
    final paidPaisa = h.read<int>('paid_paisa');
    String? accountName;
    int accountBalancePaisa = 0;
    if (accountId != null) {
      final acct = await db.getAccount(accountId);
      accountName = acct?.name;
      accountBalancePaisa = acct?.balancePaisa ?? 0;
    }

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
      cancelled: cancelled,
      note: h.readNullable<String>('note'),
      reference: h.readNullable<String>('invoice_reference'),
      latestId: latest,
      latestNumber: latestHeader == null ? null : await number(latestHeader),
      reversalId: reversal?.read<String>('id'),
      originalId: h.readNullable<String>('reverses_id'),
      accountId: accountId,
      accountName: accountName,
      accountBalancePaisa: accountBalancePaisa,
      paidPaisa: paidPaisa,
      linkedOriginalId: linkedOriginalId,
      linkedOriginalNumber: linkedOriginalNumber,
      linkedReturns: linkedReturns,
      returnableLines: returnable,
      availableCash: availableCash,
      reversalCashImpact: reversalCashImpact,
      reverseBlockedReason: reverseBlockedReason,
      returnStatus: returnStatus,
      reason: h.readNullable<String>('reversal_reason'),
      itemDispositions: itemDispositions,
      itemImeiUnits: itemImeiUnits,
      itemCosts: itemCosts,
      returnProfitAdjustmentPaisa: returnProfitAdjustmentPaisa,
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
      switch (filter) {
        case 'CASH':
          conditions.add(
            "(COALESCE(o.type,t.type) IN ('EXPENSE','INCOME','WITHDRAWAL','CASH_ADJUSTMENT') "
            "OR (COALESCE(o.type,t.type)='INVESTMENT' "
            "AND NOT EXISTS(SELECT 1 FROM transaction_lines l WHERE l.transaction_id=COALESCE(o.id,t.id))))",
          );
        case 'STOCK':
          conditions.add(
            "(COALESCE(o.type,t.type) IN ('STOCK_LOSS','OPENING') "
            "OR (COALESCE(o.type,t.type)='INVESTMENT' "
            "AND EXISTS(SELECT 1 FROM transaction_lines l WHERE l.transaction_id=COALESCE(o.id,t.id))))",
          );
        default:
          final types = switch (filter) {
            'SALE' => ['SALE', 'SALE_RETURN'],
            'PURCHASE' => ['PURCHASE', 'PURCHASE_RETURN'],
            _ => [filter],
          };
          conditions.add(
            "COALESCE(o.type,t.type) IN (${List.filled(types.length, '?').join(',')})",
          );
          args.addAll(types.map(Variable.new));
      }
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
      final isReturn = type == 'SALE_RETURN' || type == 'PURCHASE_RETURN';
      final subtitle = type == 'CASH_ADJUSTMENT'
          ? R.countedCash(time)
          : type == 'STOCK_LOSS' && ls.isNotEmpty
          ? '${ls.first.name} × ${ls.first.quantity}, $time'
          : type == 'REVERSAL'
          ? R.reverses(
              postingTime(h.read<String>('original_time')),
              label.toLowerCase(),
            )
          : (type == 'SALE' || isReturn || existingStock) && ls.isNotEmpty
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
          productTitle:
              (type == 'SALE' || type == 'PURCHASE' || isReturn) &&
                  ls.isNotEmpty
              ? '${ls.first.name}${ls.length == 1 ? '' : ' + ${ls.length - 1} more'}'
              : null,
          postedTime: time,
          day: h.read<String>('local_day'),
          sequence: h.read<int>('sequence'),
          amount: type == 'OPENING' || type == 'STOCK_LOSS'
              ? null
              : (type == 'SALE' || type == 'PURCHASE') &&
                    (h.readNullable<int>('cash') ?? 0) == 0
              ? (type == 'SALE'
                    ? h.read<int>('total_paisa')
                    : -h.read<int>('total_paisa'))
              : type == 'REVERSAL' &&
                    (h.readNullable<int>('cash') ?? 0) == 0 &&
                    (h.readNullable<String>('original_type') == 'SALE' ||
                        h.readNullable<String>('original_type') == 'PURCHASE')
              ? (h.readNullable<String>('original_type') == 'SALE'
                    ? -h.read<int>('total_paisa')
                    : h.read<int>('total_paisa'))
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
  'SALE_RETURN' => 'Sale return',
  'PURCHASE_RETURN' => 'Purchase return',
  'OPENING' => R.openingStock,
  'ACCOUNT_OPENING' => 'Account opening balance',
  'RECEIVE' => 'Received payment',
  'PAY' => 'Paid cash',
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
    TrackingMode trackingMode = TrackingMode.quantity,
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
      trackingMode: trackingMode,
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
    String? accountId,
    int? paidPaisa,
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
      cash: sale || accountId != null ? null : await db.cash(),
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
            imeiUnits: inputs[i].imeiUnits,
            imeiUnitIds: inputs[i].imeiUnitIds,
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
      accountId: accountId,
      paidPaisa: paidPaisa,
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

/// Application command adapter for linked returns and older-entry reversals.
class ReturnApplication {
  const ReturnApplication(this.db);
  final ShopDatabase db;

  Future<String> reverseEntry({
    required String operationId,
    required String originalId,
    required String reason,
  }) => db.reverseEntry(
    operationId: operationId,
    originalId: originalId,
    reason: reason,
  );

  Future<String> postSaleReturn({
    required String operationId,
    required String originalSaleId,
    required List<SaleReturnLineInput> lines,
    required String reason,
    ReturnSettlement? settlement,
  }) => db.postSaleReturn(
    operationId: operationId,
    originalSaleId: originalSaleId,
    lines: lines,
    reason: reason,
    settlement: settlement,
  );

  Future<String> postPurchaseReturn({
    required String operationId,
    required String originalPurchaseId,
    required List<PurchaseReturnLineInput> lines,
    required String reason,
    ReturnSettlement? settlement,
  }) => db.postPurchaseReturn(
    operationId: operationId,
    originalPurchaseId: originalPurchaseId,
    lines: lines,
    reason: reason,
    settlement: settlement,
  );
}
