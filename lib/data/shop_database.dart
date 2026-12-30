import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:uuid/uuid.dart';

import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'backup_service.dart';
import '../core/finance.dart';
import '../core/imei.dart';
import 'trade.dart';
part 'shop_database.g.dart';
part 'ledger_commands.dart';
part 'account_commands.dart';

/// Opening inventory entered before the first financial posting.
class OpeningLine {
  const OpeningLine(this.productId, this.quantity, this.cost);
  final String productId;
  final int quantity;
  final int cost;
}

/// Local, versioned Phase 1 ledger. All writes go through commands here.
@DriftDatabase(tables: [])
class ShopDatabase extends _$ShopDatabase {
  ShopDatabase({String name = 'smart_khata'})
    : super(
        driftDatabase(
          name: name,
          native: DriftNativeOptions(
            databasePath: () async {
              final directory = await getApplicationDocumentsDirectory();
              final file = File('${directory.path}/$name.sqlite');
              await BackupService.recoverPending(file);
              await BackupService.ensurePreMigrationBackup(file);
              return file.path;
            },
          ),
        ),
      );
  ShopDatabase.testing(super.executor);
  @override
  int get schemaVersion => 3;
  bool _maintenance = false;

  /// Frozen v1 schema fingerprint used to validate legacy backups and snapshots.
  static List<String> get schemaStatementsV1 => List.unmodifiable(_schemaV1);

  /// Frozen v2 schema fingerprint used to validate legacy v2 backups and snapshots.
  static List<String> get schemaStatementsV2 => List.unmodifiable(_schemaV2);

  /// Current v3 schema fingerprint used to reject incompatible or altered restore files.
  static List<String> get schemaStatements => List.unmodifiable(_schema);

  /// Blocks commands while an exclusive backup or restore is in progress.
  void enterMaintenance() {
    if (_maintenance) throw StateError('Backup or restore is already running.');
    _maintenance = true;
  }

  /// Releases the application write lock after maintenance.
  void exitMaintenance() => _maintenance = false;
  void _assertWritable() {
    if (_maintenance) throw StateError('Wait for backup or restore to finish.');
  }

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (_) async {
      for (final sql in _schema) {
        await customStatement(sql);
      }
    },
    onUpgrade: (_, from, to) async {
      if (from == 1 && to == 2) {
        await _migrateV1ToV2();
      } else if (from == 2 && to == 3) {
        await _migrateV2ToV3();
      } else if (from == 1 && to == 3) {
        await _migrateV1ToV3();
      } else {
        throw StateError('Unsupported schema migration $from -> $to.');
      }
    },
    beforeOpen: (_) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  Future<void> _applyV1ToV2Ddl() async {
    // 1. Rebuild products with exact v2 DDL so sqlite_master matches fresh v2 byte-for-byte.
    await customStatement(
      'CREATE TEMP TABLE _mig_products AS SELECT * FROM products',
    );
    await customStatement('DROP TABLE products');
    await customStatement(_productsTableV2);
    await customStatement(_productSearchIndex);
    await customStatement(
      "INSERT INTO products (id,name,normalized_name,code,category,default_sale_price_paisa,low_stock_threshold,active,created_at_utc,tracking_mode) "
      "SELECT id,name,normalized_name,code,category,default_sale_price_paisa,low_stock_threshold,active,created_at_utc,'QUANTITY' FROM _mig_products",
    );
    await customStatement('DROP TABLE _mig_products');

    // 2. Rebuild transactions with exact v2 DDL (SALE_RETURN, PURCHASE_RETURN, linked_transaction_id).
    await customStatement(
      'CREATE TEMP TABLE _mig_transactions AS SELECT * FROM transactions',
    );
    await customStatement('DROP TABLE transactions');
    await customStatement(_transactionsTableV2);
    await customStatement(_oneOpeningIndex);
    await customStatement(_transactionDayIndex);
    await customStatement(_transactionLinkedIndex);
    await customStatement(
      'INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,note,invoice_reference,reverses_id,linked_transaction_id,reversal_reason,sales_paisa,cogs_paisa,other_income_paisa,expense_paisa,stock_loss_paisa,cash_adjustment_paisa,investment_paisa,withdrawal_paisa) '
      'SELECT id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,note,invoice_reference,reverses_id,NULL,reversal_reason,sales_paisa,cogs_paisa,other_income_paisa,expense_paisa,stock_loss_paisa,cash_adjustment_paisa,investment_paisa,withdrawal_paisa FROM _mig_transactions',
    );
    await customStatement('DROP TABLE _mig_transactions');

    // 3. Rebuild transaction_lines with exact v2 DDL (original_line_id, return_disposition).
    await customStatement(
      'CREATE TEMP TABLE _mig_transaction_lines AS SELECT * FROM transaction_lines',
    );
    await customStatement('DROP TABLE transaction_lines');
    await customStatement(_transactionLinesTableV2);
    await customStatement(_transactionLinesOriginalIndex);
    await customStatement(
      'INSERT INTO transaction_lines (id,transaction_id,product_id,quantity,unit_price_paisa,allocated_freight_paisa,revenue_paisa,cost_paisa,original_line_id,return_disposition) '
      'SELECT id,transaction_id,product_id,quantity,unit_price_paisa,allocated_freight_paisa,revenue_paisa,cost_paisa,NULL,NULL FROM _mig_transaction_lines',
    );
    await customStatement('DROP TABLE _mig_transaction_lines');

    // 4. Create dormant Phase C IMEI tables and indexes.
    for (final sql in _imeiSchemaV2) {
      await customStatement(sql);
    }
  }

  Future<void> _applyV2ToV3Ddl() async {
    // 1. Create unified accounts table and indexes.
    await customStatement(_accountsTableV3);
    await customStatement(_accountsSearchIndex);
    await customStatement(_accountsPhoneIndex);

    // 2. Rebuild transactions with exact v3 DDL (account_id, paid_paisa, account_opening_paisa, new types).
    await customStatement(
      'CREATE TEMP TABLE _mig_transactions AS SELECT * FROM transactions',
    );
    await customStatement('DROP TABLE transactions');
    await customStatement(_transactionsTableV3);
    await customStatement(_oneOpeningIndex);
    await customStatement(_transactionDayIndex);
    await customStatement(_transactionLinkedIndex);
    await customStatement(_transactionAccountIndex);
    await customStatement(
      'INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,note,invoice_reference,reverses_id,linked_transaction_id,reversal_reason,account_id,paid_paisa,sales_paisa,cogs_paisa,other_income_paisa,expense_paisa,stock_loss_paisa,cash_adjustment_paisa,investment_paisa,withdrawal_paisa,account_opening_paisa) '
      "SELECT id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,note,invoice_reference,reverses_id,linked_transaction_id,reversal_reason,NULL,CASE WHEN type IN ('SALE','PURCHASE','SALE_RETURN','PURCHASE_RETURN') THEN total_paisa ELSE 0 END,sales_paisa,cogs_paisa,other_income_paisa,expense_paisa,stock_loss_paisa,cash_adjustment_paisa,investment_paisa,withdrawal_paisa,0 FROM _mig_transactions",
    );
    await customStatement('DROP TABLE _mig_transactions');

    // 3. Create immutable account_movements ledger table and indexes.
    await customStatement(_accountMovementsTableV3);
    await customStatement(_accountMovAccountIndex);
    await customStatement(_accountMovTxIndex);
  }

  Future<void> _verifyAfterMigration(String label) async {
    final fkIssues = await customSelect('PRAGMA foreign_key_check').get();
    if (fkIssues.isNotEmpty) {
      throw StateError('Foreign key check failed after $label.');
    }
    final integrity = await customSelect('PRAGMA integrity_check').get();
    if (integrity.any((row) => row.data.values.single != 'ok')) {
      throw StateError('Integrity check failed after $label.');
    }
    if (await isOpen()) {
      await verifyLedger();
    } else if (await cash() != 0 ||
        await stock() != 0 ||
        await netAccountBalance() != 0) {
      throw StateError('Unopened shop contains financial balances.');
    }
  }

  Future<void> _migrateV1ToV2() async {
    await customStatement('PRAGMA foreign_keys = OFF');
    try {
      await transaction(() async {
        await _applyV1ToV2Ddl();
        await _verifyAfterMigration('v1 to v2 migration');
      });
    } finally {
      await customStatement('PRAGMA foreign_keys = ON');
    }
  }

  Future<void> _migrateV2ToV3() async {
    await customStatement('PRAGMA foreign_keys = OFF');
    try {
      await transaction(() async {
        await _applyV2ToV3Ddl();
        await _verifyAfterMigration('v2 to v3 migration');
      });
    } finally {
      await customStatement('PRAGMA foreign_keys = ON');
    }
  }

  Future<void> _migrateV1ToV3() async {
    // PRAGMA foreign_keys only takes effect outside a transaction in SQLite.
    await customStatement('PRAGMA foreign_keys = OFF');
    try {
      await transaction(() async {
        await _applyV1ToV2Ddl();
        await _applyV2ToV3Ddl();
        await _verifyAfterMigration('v1 to v3 migration');
      });
    } finally {
      await customStatement('PRAGMA foreign_keys = ON');
    }
  }

  /// Returns active and archived catalogue records with their stock projection.
  Future<List<QueryRow>> products() => customSelect(
    'SELECT p.*, COALESCE(b.quantity,0) AS quantity, COALESCE(b.value_paisa,0) AS value_paisa FROM products p LEFT JOIN product_balances b ON b.product_id=p.id ORDER BY normalized_name',
  ).get();

  /// True only after the atomic opening transaction has committed.
  Future<bool> isOpen() async =>
      (await customSelect('SELECT id FROM settings').get()).isNotEmpty;

  /// Last completed export; a cancelled file picker does not update this date.
  Future<DateTime?> lastBackupAt() async {
    final row = await customSelect(
      'SELECT last_backup_at_utc FROM settings',
    ).getSingleOrNull();
    final text = row?.readNullable<String>('last_backup_at_utc');
    return text == null ? null : DateTime.tryParse(text);
  }

  /// Returns immutable financial headers in reverse posting order.
  Future<List<QueryRow>> history() =>
      customSelect('SELECT * FROM transactions ORDER BY sequence DESC').get();

  /// Derives available cash from posted movements rather than an editable field.
  Future<int> cash() async => (await customSelect(
    'SELECT COALESCE(SUM(signed_amount_paisa),0) AS total FROM cash_movements',
  ).getSingle()).read<int>('total');

  /// Derives inventory cost from the stock ledger, in integer paisa.
  Future<int> stock() async => (await customSelect(
    'SELECT COALESCE(SUM(value_delta_paisa),0) AS total FROM stock_movements',
  ).getSingle()).read<int>('total');

  /// Derives net shop-wide account balance (+ receivable, - payable) from immutable movements.
  Future<int> netAccountBalance() async => (await customSelect(
    'SELECT COALESCE(SUM(signed_amount_paisa),0) AS total FROM account_movements',
  ).getSingle()).read<int>('total');

  /// Today's sales and all-time profit, from immutable report contributions.
  Future<({int sales, int profit})> totals({List<QueryRow>? rows}) async {
    final day = DateTime.now()
        .toUtc()
        .add(const Duration(hours: 5))
        .toIso8601String()
        .substring(0, 10);
    rows ??= await history();
    var sales = BigInt.zero;
    var profit = BigInt.zero;
    for (final row in rows) {
      if (row.read<String>('local_day') == day) {
        sales += BigInt.from(row.read<int>('sales_paisa'));
      }
      for (final field in [
        'sales_paisa',
        'other_income_paisa',
        'cash_adjustment_paisa',
      ]) {
        profit += BigInt.from(row.read<int>(field));
      }
      for (final field in ['cogs_paisa', 'expense_paisa', 'stock_loss_paisa']) {
        profit -= BigInt.from(row.read<int>(field));
      }
    }
    return (sales: checkedSigned(sales), profit: checkedSigned(profit));
  }

  /// Posts cash or credit (udhaar) trades atomically; retries return the original posting.
  ///
  /// When [accountId] is null (Walk-in), the trade must be paid in full.
  /// When [accountId] is provided, [paidPaisa] defaults to the trade total and
  /// must satisfy `0 <= paidPaisa <= total`; the remainder posts to `account_movements`
  /// (`+` receivable on sale, `-` payable on purchase).
  Future<String> postTrade({
    required String operationId,
    required bool sale,
    required List<TradeLine> lines,
    int freight = 0,
    String note = '',
    String reference = '',
    bool acknowledgeLowPrice = false,
    String? accountId,
    int? paidPaisa,
  }) => transaction(() async {
    _assertWritable();
    final prior = await customSelect(
      'SELECT id FROM transactions WHERE operation_id=?',
      variables: [Variable(operationId)],
    ).get();
    if (prior.isNotEmpty) return prior.single.read<String>('id');
    if (!await isOpen()) throw StateError('Complete opening setup first.');
    if (operationId.trim().isEmpty ||
        lines.isEmpty ||
        freight < 0 ||
        (sale && freight != 0)) {
      throw ArgumentError('Check products and freight.');
    }
    final resolvedAccountId = (accountId == null || accountId.trim().isEmpty)
        ? null
        : accountId.trim();
    if (resolvedAccountId != null) {
      final acct = await customSelect(
        'SELECT id, active FROM accounts WHERE id=?',
        variables: [Variable(resolvedAccountId)],
      ).getSingleOrNull();
      if (acct == null || acct.read<int>('active') != 1) {
        throw StateError('Select an active account.');
      }
    }
    final merged = <String, TradeLine>{};
    for (final line in lines) {
      if (line.quantity <= 0 || line.price < 0 || (!sale && line.price == 0)) {
        throw ArgumentError('Use positive quantities and purchase costs.');
      }
      final old = merged[line.productId];
      if (old != null && old.price != line.price) {
        throw ArgumentError('Use one price for each product.');
      }
      final mergedUnits = (old?.imeiUnits != null || line.imeiUnits != null)
          ? <ImeiUnitInput>[...?old?.imeiUnits, ...?line.imeiUnits]
          : null;
      final mergedUnitIds =
          (old?.imeiUnitIds != null || line.imeiUnitIds != null)
          ? <String>[...?old?.imeiUnitIds, ...?line.imeiUnitIds]
          : null;
      merged[line.productId] = TradeLine(
        line.productId,
        checked(BigInt.from(old?.quantity ?? 0) + BigInt.from(line.quantity)),
        line.price,
        imeiUnits: mergedUnits,
        imeiUnitIds: mergedUnitIds,
      );
    }
    final entries = merged.values.toList()
      ..sort((a, b) => a.productId.compareTo(b.productId));
    final amounts = entries
        .map((l) => checked(BigInt.from(l.quantity) * BigInt.from(l.price)))
        .toList();
    final allocations = sale
        ? List.filled(entries.length, 0)
        : allocateFreight(amounts, freight);
    final total = checked(
      amounts.fold(BigInt.from(freight), (a, b) => a + BigInt.from(b)),
    );
    final int effectivePaid;
    if (resolvedAccountId == null) {
      if (paidPaisa != null && paidPaisa != total) {
        throw ArgumentError('Walk-in trades must be paid in full.');
      }
      effectivePaid = total;
    } else {
      effectivePaid = paidPaisa ?? total;
      if (effectivePaid < 0 || effectivePaid > total) {
        throw ArgumentError(
          'Paid amount must be between 0 and the trade total.',
        );
      }
    }
    if (!sale && effectivePaid > await cash()) {
      throw StateError('Not enough cash. Available ${money(await cash())}');
    }
    final catalogue = {
      for (final p in await products()) p.read<String>('id'): p,
    };
    final costs = <int>[];
    final warnings = <String>[];

    // Collect IMEI inputs across all purchase lines to validate batch-wide uniqueness.
    final rawPurchaseImeiUnits = <ImeiUnitInput>[];
    final purchaseImeiRanges = <int, ({int start, int count})>{};
    final saleSelectedUnitIds = <int, List<String>>{};
    final allSaleUnitIds = <String>{};

    for (var i = 0; i < entries.length; i++) {
      final line = entries[i];
      final p = catalogue[line.productId];
      if (p == null || p.read<int>('active') != 1) {
        throw StateError('Select an active product.');
      }
      final name = p.read<String>('name');
      final mode = TrackingMode.fromSql(p.read<String>('tracking_mode'));
      if (sale && line.quantity > p.read<int>('quantity')) {
        throw StateError('Not enough stock: $name.');
      }

      if (mode == TrackingMode.quantity) {
        if ((line.imeiUnits?.isNotEmpty ?? false) ||
            (line.imeiUnitIds?.isNotEmpty ?? false)) {
          throw ArgumentError(
            'IMEI details are only allowed for IMEI-tracked products.',
          );
        }
        final cost = sale
            ? stockCost(
                p.read<int>('value_paisa'),
                p.read<int>('quantity'),
                line.quantity,
              )
            : checked(BigInt.from(amounts[i]) + BigInt.from(allocations[i]));
        costs.add(cost);
        if (sale && (amounts[i] == 0 || amounts[i] < cost)) {
          warnings.add(name);
        }
      } else if (!sale) {
        // IMEI Purchase
        if (line.imeiUnitIds?.isNotEmpty ?? false) {
          throw ArgumentError('Do not pass IMEI unit IDs on a purchase.');
        }
        final units = line.imeiUnits;
        if (units == null || units.length != line.quantity) {
          throw ArgumentError(
            'Provide ${line.quantity} IMEI ${line.quantity == 1 ? 'unit' : 'units'} for $name.',
          );
        }
        purchaseImeiRanges[i] = (
          start: rawPurchaseImeiUnits.length,
          count: units.length,
        );
        rawPurchaseImeiUnits.addAll(units);
        final cost = checked(
          BigInt.from(amounts[i]) + BigInt.from(allocations[i]),
        );
        costs.add(cost);
      } else {
        // IMEI Sale
        if (line.imeiUnits?.isNotEmpty ?? false) {
          throw ArgumentError('Pass IMEI unit IDs when selling IMEI stock.');
        }
        final unitIds = line.imeiUnitIds;
        if (unitIds == null || unitIds.length != line.quantity) {
          throw ArgumentError(
            'Select ${line.quantity} IMEI ${line.quantity == 1 ? 'unit' : 'units'} for $name.',
          );
        }
        for (final unitId in unitIds) {
          if (!allSaleUnitIds.add(unitId)) {
            throw ArgumentError('Each selected IMEI unit must be unique.');
          }
        }
        final rows = await _loadImeiUnitsByIds(unitIds);
        if (rows.length != unitIds.length) {
          throw StateError('Selected IMEI unit is not available for $name.');
        }
        var lineCostBig = BigInt.zero;
        for (final unitId in unitIds) {
          final row = rows[unitId]!;
          if (row.read<String>('product_id') != line.productId) {
            throw StateError('Selected IMEI unit does not belong to $name.');
          }
          if (row.read<String>('status') != ImeiUnitStatus.inStock.sqlValue) {
            throw StateError('Selected IMEI unit is no longer in stock.');
          }
          lineCostBig += BigInt.from(row.read<int>('cost_paisa'));
        }
        final cost = checked(lineCostBig);
        costs.add(cost);
        saleSelectedUnitIds[i] = unitIds;
        if (amounts[i] == 0 || amounts[i] < cost) {
          warnings.add(name);
        }
      }
    }

    List<ImeiUnitInput> validatedPurchaseImeis = const [];
    if (!sale && rawPurchaseImeiUnits.isNotEmpty) {
      validatedPurchaseImeis = validateImeiBatch(rawPurchaseImeiUnits);
      await _assertImeisAvailableForInStock([
        for (final u in validatedPurchaseImeis) ...[
          u.imei1,
          if (u.imei2 != null) u.imei2!,
        ],
      ]);
    }

    if (warnings.isNotEmpty && !acknowledgeLowPrice) {
      throw SalePriceWarning(warnings);
    }
    final cogs = sale
        ? checked(costs.fold(BigInt.zero, (a, b) => a + BigInt.from(b)))
        : 0;
    final last = (await customSelect(
      'SELECT MAX(sequence) AS n FROM transactions',
    ).getSingle()).read<int>('n');
    final id = const Uuid().v4();
    final now = DateTime.now().toUtc();
    final nowIso = now.toIso8601String();
    final type = sale ? 'SALE' : 'PURCHASE';
    await customStatement(
      'INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,note,invoice_reference,account_id,paid_paisa,sales_paisa,cogs_paisa) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [
        id,
        operationId,
        checked(BigInt.from(last) + BigInt.one),
        type,
        nowIso,
        now.add(const Duration(hours: 5)).toIso8601String().substring(0, 10),
        total,
        note.trim(),
        reference.trim(),
        resolvedAccountId,
        effectivePaid,
        sale ? total : 0,
        cogs,
      ],
    );
    for (var i = 0; i < entries.length; i++) {
      final line = entries[i];
      final lineId = const Uuid().v4();
      final p = catalogue[line.productId]!;
      final sign = sale ? -1 : 1;
      final quantity = checked(
        BigInt.from(p.read<int>('quantity')) +
            BigInt.from(sign) * BigInt.from(line.quantity),
      );
      final value = checked(
        BigInt.from(p.read<int>('value_paisa')) +
            BigInt.from(sign) * BigInt.from(costs[i]),
      );
      await customStatement(
        'INSERT INTO transaction_lines (id,transaction_id,product_id,quantity,unit_price_paisa,allocated_freight_paisa,revenue_paisa,cost_paisa) VALUES (?,?,?,?,?,?,?,?)',
        [
          lineId,
          id,
          line.productId,
          line.quantity,
          line.price,
          allocations[i],
          sale ? amounts[i] : 0,
          costs[i],
        ],
      );
      await customStatement(
        'INSERT INTO stock_movements VALUES (?,?,?,?,?,?)',
        [
          const Uuid().v4(),
          id,
          line.productId,
          lineId,
          sign * line.quantity,
          sign * costs[i],
        ],
      );
      await customStatement(
        'INSERT INTO product_balances VALUES (?,?,?) ON CONFLICT(product_id) DO UPDATE SET quantity=excluded.quantity,value_paisa=excluded.value_paisa',
        [line.productId, quantity, value],
      );

      final purchaseRange = purchaseImeiRanges[i];
      if (purchaseRange != null) {
        final lineUnits = validatedPurchaseImeis.sublist(
          purchaseRange.start,
          purchaseRange.start + purchaseRange.count,
        );
        final unitFreights = allocations[i] == 0
            ? List.filled(line.quantity, 0)
            : allocateFreight(
                List.filled(line.quantity, line.price),
                allocations[i],
              );
        for (var u = 0; u < lineUnits.length; u++) {
          final unit = lineUnits[u];
          final unitId = const Uuid().v4();
          final unitCost = checked(
            BigInt.from(line.price) + BigInt.from(unitFreights[u]),
          );
          await customStatement(
            'INSERT INTO imei_units (id,product_id,imei1,imei2,cost_paisa,condition,pta_status,status,purchase_tx_id,sale_tx_id,notes,created_at_utc) VALUES (?,?,?,?,?,?,?,?,?,NULL,?,?)',
            [
              unitId,
              line.productId,
              unit.imei1,
              unit.imei2,
              unitCost,
              unit.condition.sqlValue,
              unit.ptaStatus?.sqlValue,
              ImeiUnitStatus.inStock.sqlValue,
              id,
              unit.notes,
              nowIso,
            ],
          );
          await customStatement(
            'INSERT INTO transaction_imei_links (id,transaction_id,line_id,imei_unit_id,event) VALUES (?,?,?,?,?)',
            [const Uuid().v4(), id, lineId, unitId, 'IN'],
          );
        }
      }

      final soldIds = saleSelectedUnitIds[i];
      if (soldIds != null) {
        for (final unitId in soldIds) {
          await customStatement(
            "UPDATE imei_units SET status='SOLD',sale_tx_id=? WHERE id=?",
            [id, unitId],
          );
          await customStatement(
            'INSERT INTO transaction_imei_links (id,transaction_id,line_id,imei_unit_id,event) VALUES (?,?,?,?,?)',
            [const Uuid().v4(), id, lineId, unitId, 'OUT'],
          );
        }
      }
    }
    if (effectivePaid != 0) {
      await customStatement('INSERT INTO cash_movements VALUES (?,?,?,?,?)', [
        const Uuid().v4(),
        id,
        sale ? effectivePaid : -effectivePaid,
        type,
        null,
      ]);
    }
    final creditPaisa = total - effectivePaid;
    if (resolvedAccountId != null && creditPaisa != 0) {
      await customStatement(
        'INSERT INTO account_movements (id,transaction_id,account_id,signed_amount_paisa,category,reason) '
        'VALUES (?,?,?,?,?,?)',
        [
          const Uuid().v4(),
          id,
          resolvedAccountId,
          sale ? creditPaisa : -creditPaisa,
          type,
          note.trim().isEmpty ? null : note.trim(),
        ],
      );
    }
    await verifyLedger();
    return id;
  });

  /// Loads `imei_units` rows keyed by ID in chunks safe for unlimited batches.
  Future<Map<String, QueryRow>> _loadImeiUnitsByIds(List<String> ids) async {
    if (ids.isEmpty) return const {};
    final result = <String, QueryRow>{};
    const chunkSize = 400;
    for (var start = 0; start < ids.length; start += chunkSize) {
      final end = start + chunkSize > ids.length
          ? ids.length
          : start + chunkSize;
      final chunk = ids.sublist(start, end);
      final placeholders = List.filled(chunk.length, '?').join(',');
      final rows = await customSelect(
        'SELECT * FROM imei_units WHERE id IN ($placeholders)',
        variables: chunk.map(Variable.new).toList(),
      ).get();
      for (final row in rows) {
        result[row.read<String>('id')] = row;
      }
    }
    return result;
  }

  /// Ensures none of [imeis] collide with any currently `IN_STOCK` row's
  /// `imei1` OR `imei2`, or duplicate within [imeis] itself.
  Future<void> _assertImeisAvailableForInStock(
    Iterable<String> imeis, {
    Set<String> ignoreUnitIds = const {},
  }) async {
    final seen = <String>{};
    for (final imei in imeis) {
      if (!seen.add(imei)) {
        throw StateError('Duplicate IMEI in entry: $imei.');
      }
    }
    if (seen.isEmpty) return;
    final list = seen.toList();
    const chunkSize = 400;
    for (var start = 0; start < list.length; start += chunkSize) {
      final end = start + chunkSize > list.length
          ? list.length
          : start + chunkSize;
      final chunk = list.sublist(start, end);
      final placeholders = List.filled(chunk.length, '?').join(',');
      final rows = await customSelect(
        "SELECT id,imei1,imei2 FROM imei_units "
        "WHERE status='IN_STOCK' AND (imei1 IN ($placeholders) OR imei2 IN ($placeholders))",
        variables: [...chunk.map(Variable.new), ...chunk.map(Variable.new)],
      ).get();
      for (final row in rows) {
        if (ignoreUnitIds.contains(row.read<String>('id'))) continue;
        final i1 = row.read<String>('imei1');
        final i2 = row.readNullable<String>('imei2');
        final conflict = seen.contains(i1) ? i1 : (i2 ?? i1);
        throw StateError('IMEI $conflict is already in stock.');
      }
    }
  }

  /// Active `IN_STOCK` IMEI units for a single product, oldest first.
  Future<List<QueryRow>> inStockImeiUnits(String productId) => customSelect(
    "SELECT u.*, p.name AS product_name, p.default_sale_price_paisa "
    "FROM imei_units u "
    "JOIN products p ON p.id=u.product_id "
    "WHERE u.product_id=? AND u.status='IN_STOCK' "
    "ORDER BY u.created_at_utc ASC, u.imei1 ASC",
    variables: [Variable(productId)],
  ).get();

  /// All active `IN_STOCK` IMEI units across the shop.
  Future<List<QueryRow>> allInStockImeiUnits() => customSelect(
    "SELECT u.*, p.name AS product_name, p.default_sale_price_paisa "
    "FROM imei_units u "
    "JOIN products p ON p.id=u.product_id "
    "WHERE u.status='IN_STOCK' "
    "ORDER BY p.normalized_name ASC, u.created_at_utc ASC, u.imei1 ASC",
  ).get();

  /// Finds the active `IN_STOCK` unit matching a full 15-digit [imei15] on
  /// either `imei1` or `imei2`.
  Future<QueryRow?> findActiveImeiUnit(String imei15) async {
    final normalized = normalizeImei(imei15);
    if (!isValidImeiDigits(normalized)) return null;
    return customSelect(
      "SELECT u.*, p.name AS product_name, p.default_sale_price_paisa "
      "FROM imei_units u "
      "JOIN products p ON p.id=u.product_id "
      "WHERE u.status='IN_STOCK' AND (u.imei1=? OR u.imei2=?) "
      "LIMIT 1",
      variables: [Variable(normalized), Variable(normalized)],
    ).getSingleOrNull();
  }

  /// Product IDs that have at least one `IN_STOCK` IMEI unit whose `imei1` or
  /// `imei2` contains the digits in [digitsQuery] (partial or full match).
  Future<Set<String>> searchProductIdsMatchingImei(String digitsQuery) async {
    final digits = normalizeImei(digitsQuery);
    if (digits.isEmpty || !RegExp(r'^[0-9]+$').hasMatch(digits)) {
      return const {};
    }
    final pattern = '%$digits%';
    final rows = await customSelect(
      "SELECT DISTINCT product_id FROM imei_units "
      "WHERE status='IN_STOCK' AND (imei1 LIKE ? OR (imei2 IS NOT NULL AND imei2 LIKE ?))",
      variables: [Variable(pattern), Variable(pattern)],
    ).get();
    return {for (final r in rows) r.read<String>('product_id')};
  }

  /// Immutable IMEI audit links for [transactionId], optionally filtered by [event].
  Future<List<QueryRow>> transactionImeiUnits(
    String transactionId, {
    String? event,
  }) => customSelect(
    'SELECT u.*, p.name AS product_name, p.default_sale_price_paisa, '
    'l.line_id AS link_line_id, l.event AS link_event '
    'FROM transaction_imei_links l '
    'JOIN imei_units u ON u.id=l.imei_unit_id '
    'JOIN products p ON p.id=u.product_id '
    'WHERE l.transaction_id=? AND (? IS NULL OR l.event=?) '
    'ORDER BY l.rowid ASC',
    variables: [
      Variable(transactionId),
      Variable<String>(event),
      Variable<String>(event),
    ],
  ).get();

  /// Historical lines retain the cost calculated when the transaction posted.
  Future<List<QueryRow>> transactionLines(String id) => customSelect(
    'SELECT l.*,p.name,p.tracking_mode FROM transaction_lines l JOIN products p ON p.id=l.product_id WHERE transaction_id=?',
    variables: [Variable(id)],
  ).get();

  /// Product movements in posting order, including the opening balance.
  Future<List<QueryRow>> movements(String id) => customSelect(
    'SELECT m.*,t.type,t.local_day,t.sequence FROM stock_movements m JOIN transactions t ON t.id=m.transaction_id WHERE product_id=? ORDER BY t.sequence DESC',
    variables: [Variable(id)],
  ).get();

  /// True if the product has any stock movements or IMEI unit history.
  Future<bool> hasProductMovements(String productId) async {
    final mov = await customSelect(
      'SELECT 1 FROM stock_movements WHERE product_id=? LIMIT 1',
      variables: [Variable(productId)],
    ).get();
    if (mov.isNotEmpty) return true;
    final units = await customSelect(
      'SELECT 1 FROM imei_units WHERE product_id=? LIMIT 1',
      variables: [Variable(productId)],
    ).get();
    return units.isNotEmpty;
  }

  /// Creates a zero-stock product; catalogue edits never introduce stock or cash.
  Future<void> addProduct(
    String name,
    String code,
    String category,
    int price,
    int? threshold, {
    TrackingMode trackingMode = TrackingMode.quantity,
  }) async {
    _assertWritable();
    if (name.trim().isEmpty ||
        price < 0 ||
        (threshold != null && threshold < 0)) {
      throw ArgumentError('Check product details.');
    }
    await customStatement(
      'INSERT INTO products (id,name,normalized_name,code,category,default_sale_price_paisa,low_stock_threshold,active,created_at_utc,tracking_mode) VALUES (?,?,?,?,?,?,?,?,?,?)',
      [
        const Uuid().v4(),
        name.trim(),
        normalize(name),
        code.trim().isEmpty ? null : code.trim().toUpperCase(),
        category.trim().isEmpty ? null : category.trim(),
        price,
        threshold,
        1,
        DateTime.now().toUtc().toIso8601String(),
        trackingMode.sqlValue,
      ],
    );
  }

  /// Changes catalogue details only; stock and posted financial values stay intact.
  ///
  /// Switching [trackingMode] is permitted only before the product has any
  /// `stock_movements` or `imei_units`.
  Future<void> updateProduct({
    required String id,
    required String name,
    required String code,
    required String category,
    required int price,
    required int? threshold,
    TrackingMode? trackingMode,
  }) => transaction(() async {
    _assertWritable();
    if (name.trim().isEmpty ||
        price < 0 ||
        (threshold != null && threshold < 0)) {
      throw ArgumentError('Check product details.');
    }
    final found = await customSelect(
      'SELECT id,tracking_mode FROM products WHERE id=?',
      variables: [Variable(id)],
    ).getSingleOrNull();
    if (found == null) throw StateError('Product no longer exists.');
    final currentMode = TrackingMode.fromSql(
      found.read<String>('tracking_mode'),
    );
    final nextMode = trackingMode ?? currentMode;
    if (nextMode != currentMode && await hasProductMovements(id)) {
      throw StateError(
        'Tracking mode cannot be changed after stock movements.',
      );
    }
    await customStatement(
      'UPDATE products SET name=?,normalized_name=?,code=?,category=?,default_sale_price_paisa=?,low_stock_threshold=?,tracking_mode=? WHERE id=?',
      [
        name.trim(),
        normalize(name),
        code.trim().isEmpty ? null : code.trim().toUpperCase(),
        category.trim().isEmpty ? null : category.trim(),
        price,
        threshold,
        nextMode.sqlValue,
        id,
      ],
    );
  });

  /// Makes the same product available again without creating stock or cash.
  Future<void> unarchive(String id) => transaction(() async {
    _assertWritable();
    final found = await customSelect(
      'SELECT id FROM products WHERE id=?',
      variables: [Variable(id)],
    ).getSingleOrNull();
    if (found == null) throw StateError('Product no longer exists.');
    await customStatement('UPDATE products SET active=1 WHERE id=?', [id]);
  });

  /// Hides a product from new entries while preserving its ledger and value.
  Future<void> archive(String id) async {
    _assertWritable();
    await customStatement('UPDATE products SET active=0 WHERE id=?', [id]);
  }

  /// Posts actual opening cash and stock once, atomically and idempotently.
  ///
  /// Retries keep the same operation ID. Capital includes inventory at cost;
  /// neither cash nor stock contributes income or profit at opening.
  Future<void> openShop(
    String operationId,
    String name,
    int cashPaisa,
    List<OpeningLine> lines,
  ) => transaction(() async {
    _assertWritable();
    final prior = await customSelect(
      'SELECT id FROM transactions WHERE operation_id=?',
      variables: [Variable(operationId)],
    ).get();
    if (prior.isNotEmpty) {
      return;
    }
    if (await isOpen()) {
      throw StateError('Opening setup is already saved.');
    }
    if (name.trim().isEmpty || cashPaisa < 0) {
      throw ArgumentError('Enter business name and actual cash.');
    }
    var capital = BigInt.from(cashPaisa);
    final seen = <String>{};
    for (final line in lines) {
      if (line.quantity <= 0 || line.cost < 0 || !seen.add(line.productId)) {
        throw ArgumentError('Check opening quantities and costs.');
      }
      final product = await customSelect(
        'SELECT id,tracking_mode FROM products WHERE id=? AND active=1',
        variables: [Variable(line.productId)],
      ).get();
      if (product.isEmpty) {
        throw StateError('Select an active product.');
      }
      if (product.single.read<String>('tracking_mode') ==
          TrackingMode.imei.sqlValue) {
        throw StateError(
          'Add IMEI stock via Existing stock or Purchase after opening setup.',
        );
      }
      capital += BigInt.from(line.quantity) * BigInt.from(line.cost);
    }
    final total = checked(capital);
    final id = const Uuid().v4();
    final now = DateTime.now().toUtc();
    await customStatement(
      'INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa) VALUES (?,?,1,\'OPENING\',?,?,?)',
      [
        id,
        operationId,
        now.toIso8601String(),
        now.add(const Duration(hours: 5)).toIso8601String().substring(0, 10),
        total,
      ],
    );
    if (cashPaisa > 0) {
      await customStatement('INSERT INTO cash_movements VALUES (?,?,?,?,?)', [
        const Uuid().v4(),
        id,
        cashPaisa,
        'OPENING',
        null,
      ]);
    }
    for (final line in lines) {
      final lineId = const Uuid().v4();
      final value = checked(
        BigInt.from(line.quantity) * BigInt.from(line.cost),
      );
      await customStatement(
        'INSERT INTO transaction_lines (id,transaction_id,product_id,quantity,unit_price_paisa,allocated_freight_paisa,revenue_paisa,cost_paisa) VALUES (?,?,?,?,?,0,0,?)',
        [lineId, id, line.productId, line.quantity, line.cost, value],
      );
      await customStatement(
        'INSERT INTO stock_movements VALUES (?,?,?,?,?,?)',
        [const Uuid().v4(), id, line.productId, lineId, line.quantity, value],
      );
      await customStatement('INSERT INTO product_balances VALUES (?,?,?)', [
        line.productId,
        line.quantity,
        value,
      ]);
    }
    await customStatement(
      'INSERT INTO settings VALUES (1,?,\'PKR\',\'Asia/Karachi\',1,?,NULL)',
      [name.trim(), total],
    );
    if (BigInt.from(await cash()) + BigInt.from(await stock()) != capital) {
      throw StateError('Opening reconciliation failed.');
    }
  });
}

/// Shared name normalization for duplicate warnings and search.
String normalize(String text) =>
    text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

const _productSearchIndex =
    'CREATE INDEX product_search ON products(normalized_name)';
const _oneOpeningIndex =
    "CREATE UNIQUE INDEX one_opening ON transactions(type) WHERE type='OPENING'";
const _transactionDayIndex =
    'CREATE INDEX transaction_day ON transactions(local_day,sequence)';
const _transactionLinkedIndex =
    'CREATE INDEX transaction_linked ON transactions(linked_transaction_id) WHERE linked_transaction_id IS NOT NULL';
const _transactionLinesOriginalIndex =
    'CREATE INDEX transaction_lines_original ON transaction_lines(original_line_id) WHERE original_line_id IS NOT NULL';

const _productsTableV2 =
    "CREATE TABLE products (id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL CHECK(length(trim(name))>0), normalized_name TEXT NOT NULL, code TEXT UNIQUE, category TEXT, default_sale_price_paisa INTEGER NOT NULL CHECK(default_sale_price_paisa>=0), low_stock_threshold INTEGER CHECK(low_stock_threshold>=0), active INTEGER NOT NULL CHECK(active IN (0,1)), created_at_utc TEXT NOT NULL, tracking_mode TEXT NOT NULL DEFAULT 'QUANTITY' CHECK(tracking_mode IN ('QUANTITY','IMEI')))";

const _transactionsTableV2 =
    '''CREATE TABLE transactions (id TEXT PRIMARY KEY NOT NULL, operation_id TEXT NOT NULL UNIQUE, sequence INTEGER NOT NULL UNIQUE CHECK(sequence>0), type TEXT NOT NULL CHECK(type IN ('OPENING','PURCHASE','SALE','INVESTMENT','WITHDRAWAL','EXPENSE','INCOME','STOCK_LOSS','CASH_ADJUSTMENT','REVERSAL','SALE_RETURN','PURCHASE_RETURN')), posted_at_utc TEXT NOT NULL, local_day TEXT NOT NULL, total_paisa INTEGER NOT NULL CHECK(total_paisa>=0), note TEXT, invoice_reference TEXT, reverses_id TEXT UNIQUE REFERENCES transactions(id) ON DELETE RESTRICT, linked_transaction_id TEXT REFERENCES transactions(id) ON DELETE RESTRICT, reversal_reason TEXT, sales_paisa INTEGER NOT NULL DEFAULT 0, cogs_paisa INTEGER NOT NULL DEFAULT 0, other_income_paisa INTEGER NOT NULL DEFAULT 0, expense_paisa INTEGER NOT NULL DEFAULT 0, stock_loss_paisa INTEGER NOT NULL DEFAULT 0, cash_adjustment_paisa INTEGER NOT NULL DEFAULT 0, investment_paisa INTEGER NOT NULL DEFAULT 0, withdrawal_paisa INTEGER NOT NULL DEFAULT 0, CHECK((type='REVERSAL' AND reverses_id IS NOT NULL AND linked_transaction_id IS NULL AND length(trim(reversal_reason))>0) OR (type IN ('SALE_RETURN','PURCHASE_RETURN') AND linked_transaction_id IS NOT NULL AND reverses_id IS NULL AND length(trim(reversal_reason))>0) OR (type NOT IN ('REVERSAL','SALE_RETURN','PURCHASE_RETURN') AND reverses_id IS NULL AND linked_transaction_id IS NULL AND reversal_reason IS NULL)))''';

const _transactionLinesTableV2 =
    "CREATE TABLE transaction_lines (id TEXT PRIMARY KEY NOT NULL, transaction_id TEXT NOT NULL REFERENCES transactions(id) ON DELETE RESTRICT, product_id TEXT NOT NULL REFERENCES products(id) ON DELETE RESTRICT, quantity INTEGER NOT NULL CHECK(quantity>0), unit_price_paisa INTEGER NOT NULL CHECK(unit_price_paisa>=0), allocated_freight_paisa INTEGER NOT NULL CHECK(allocated_freight_paisa>=0), revenue_paisa INTEGER NOT NULL CHECK(revenue_paisa>=0), cost_paisa INTEGER NOT NULL CHECK(cost_paisa>=0), original_line_id TEXT REFERENCES transaction_lines(id) ON DELETE RESTRICT, return_disposition TEXT CHECK(return_disposition IS NULL OR return_disposition IN ('RESTOCK','DAMAGED_LOSS')), UNIQUE(transaction_id,product_id))";

const _imeiSchemaV2 = [
  '''CREATE TABLE imei_units (id TEXT PRIMARY KEY NOT NULL, product_id TEXT NOT NULL REFERENCES products(id) ON DELETE RESTRICT, imei1 TEXT NOT NULL CHECK(length(imei1)=15 AND imei1 GLOB '[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]'), imei2 TEXT CHECK(imei2 IS NULL OR (length(imei2)=15 AND imei2 GLOB '[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]' AND imei2 != imei1)), cost_paisa INTEGER NOT NULL CHECK(cost_paisa>=0), condition TEXT NOT NULL CHECK(condition IN ('BOX_PACK','USED')), pta_status TEXT CHECK((condition='BOX_PACK' AND pta_status IS NULL) OR (condition='USED' AND (pta_status IS NULL OR pta_status IN ('PTA','NON_PTA','JV','PATCH')))), status TEXT NOT NULL CHECK(status IN ('IN_STOCK','SOLD','LOST','RETURNED')), purchase_tx_id TEXT NOT NULL REFERENCES transactions(id) ON DELETE RESTRICT, sale_tx_id TEXT REFERENCES transactions(id) ON DELETE RESTRICT, notes TEXT, created_at_utc TEXT NOT NULL)''',
  "CREATE UNIQUE INDEX imei_active_1 ON imei_units(imei1) WHERE status='IN_STOCK'",
  "CREATE UNIQUE INDEX imei_active_2 ON imei_units(imei2) WHERE status='IN_STOCK' AND imei2 IS NOT NULL",
  'CREATE INDEX imei_units_product_status ON imei_units(product_id,status)',
  'CREATE INDEX imei_units_imei1 ON imei_units(imei1)',
  'CREATE INDEX imei_units_imei2 ON imei_units(imei2) WHERE imei2 IS NOT NULL',
  "CREATE TABLE transaction_imei_links (id TEXT PRIMARY KEY NOT NULL, transaction_id TEXT NOT NULL REFERENCES transactions(id) ON DELETE RESTRICT, line_id TEXT NOT NULL REFERENCES transaction_lines(id) ON DELETE RESTRICT, imei_unit_id TEXT NOT NULL REFERENCES imei_units(id) ON DELETE RESTRICT, event TEXT NOT NULL CHECK(event IN ('IN','OUT','RETURN_RESTOCK','RETURN_DAMAGED','PURCHASE_RETURN','LOST','REVERSAL')))",
  'CREATE INDEX tx_imei_tx ON transaction_imei_links(transaction_id)',
  'CREATE INDEX tx_imei_unit ON transaction_imei_links(imei_unit_id)',
];

const _schemaV1 = [
  'CREATE TABLE products (id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL CHECK(length(trim(name))>0), normalized_name TEXT NOT NULL, code TEXT UNIQUE, category TEXT, default_sale_price_paisa INTEGER NOT NULL CHECK(default_sale_price_paisa>=0), low_stock_threshold INTEGER CHECK(low_stock_threshold>=0), active INTEGER NOT NULL CHECK(active IN (0,1)), created_at_utc TEXT NOT NULL)',
  _productSearchIndex,
  '''CREATE TABLE transactions (id TEXT PRIMARY KEY NOT NULL, operation_id TEXT NOT NULL UNIQUE, sequence INTEGER NOT NULL UNIQUE CHECK(sequence>0), type TEXT NOT NULL CHECK(type IN ('OPENING','PURCHASE','SALE','INVESTMENT','WITHDRAWAL','EXPENSE','INCOME','STOCK_LOSS','CASH_ADJUSTMENT','REVERSAL')), posted_at_utc TEXT NOT NULL, local_day TEXT NOT NULL, total_paisa INTEGER NOT NULL CHECK(total_paisa>=0), note TEXT, invoice_reference TEXT, reverses_id TEXT UNIQUE REFERENCES transactions(id) ON DELETE RESTRICT, reversal_reason TEXT, sales_paisa INTEGER NOT NULL DEFAULT 0, cogs_paisa INTEGER NOT NULL DEFAULT 0, other_income_paisa INTEGER NOT NULL DEFAULT 0, expense_paisa INTEGER NOT NULL DEFAULT 0, stock_loss_paisa INTEGER NOT NULL DEFAULT 0, cash_adjustment_paisa INTEGER NOT NULL DEFAULT 0, investment_paisa INTEGER NOT NULL DEFAULT 0, withdrawal_paisa INTEGER NOT NULL DEFAULT 0, CHECK((type='REVERSAL' AND reverses_id IS NOT NULL AND length(trim(reversal_reason))>0) OR (type!='REVERSAL' AND reverses_id IS NULL AND reversal_reason IS NULL)))''',
  _oneOpeningIndex,
  _transactionDayIndex,
  'CREATE TABLE transaction_lines (id TEXT PRIMARY KEY NOT NULL, transaction_id TEXT NOT NULL REFERENCES transactions(id) ON DELETE RESTRICT, product_id TEXT NOT NULL REFERENCES products(id) ON DELETE RESTRICT, quantity INTEGER NOT NULL CHECK(quantity>0), unit_price_paisa INTEGER NOT NULL CHECK(unit_price_paisa>=0), allocated_freight_paisa INTEGER NOT NULL CHECK(allocated_freight_paisa>=0), revenue_paisa INTEGER NOT NULL CHECK(revenue_paisa>=0), cost_paisa INTEGER NOT NULL CHECK(cost_paisa>=0), UNIQUE(transaction_id,product_id))',
  'CREATE TABLE stock_movements (id TEXT PRIMARY KEY NOT NULL, transaction_id TEXT NOT NULL REFERENCES transactions(id) ON DELETE RESTRICT, product_id TEXT NOT NULL REFERENCES products(id) ON DELETE RESTRICT, source_line_id TEXT NOT NULL REFERENCES transaction_lines(id) ON DELETE RESTRICT, quantity_delta INTEGER NOT NULL CHECK(quantity_delta!=0), value_delta_paisa INTEGER NOT NULL)',
  'CREATE INDEX stock_product ON stock_movements(product_id,transaction_id)',
  'CREATE TABLE cash_movements (id TEXT PRIMARY KEY NOT NULL, transaction_id TEXT NOT NULL REFERENCES transactions(id) ON DELETE RESTRICT, signed_amount_paisa INTEGER NOT NULL, category TEXT NOT NULL, reason TEXT)',
  'CREATE INDEX cash_transaction ON cash_movements(transaction_id)',
  'CREATE TABLE product_balances (product_id TEXT PRIMARY KEY NOT NULL REFERENCES products(id) ON DELETE RESTRICT, quantity INTEGER NOT NULL CHECK(quantity>=0), value_paisa INTEGER NOT NULL CHECK(value_paisa>=0), CHECK(quantity!=0 OR value_paisa=0))',
  "CREATE TABLE settings (id INTEGER PRIMARY KEY CHECK(id=1), business_name TEXT NOT NULL, currency TEXT NOT NULL CHECK(currency='PKR'), time_zone TEXT NOT NULL CHECK(time_zone='Asia/Karachi'), opening_completed INTEGER NOT NULL CHECK(opening_completed=1), opening_capital_paisa INTEGER NOT NULL CHECK(opening_capital_paisa>=0), last_backup_at_utc TEXT)",
];

const _transactionAccountIndex =
    'CREATE INDEX transaction_account ON transactions(account_id) WHERE account_id IS NOT NULL';
const _accountsSearchIndex =
    'CREATE INDEX accounts_search ON accounts(normalized_name)';
const _accountsPhoneIndex =
    'CREATE INDEX accounts_phone ON accounts(phone) WHERE phone IS NOT NULL';
const _accountMovAccountIndex =
    'CREATE INDEX account_mov_account ON account_movements(account_id,transaction_id)';
const _accountMovTxIndex =
    'CREATE INDEX account_mov_tx ON account_movements(transaction_id)';

const _accountsTableV3 =
    'CREATE TABLE accounts (id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL CHECK(length(trim(name))>0), normalized_name TEXT NOT NULL, phone TEXT, note TEXT, active INTEGER NOT NULL CHECK(active IN (0,1)), created_at_utc TEXT NOT NULL, updated_at_utc TEXT NOT NULL)';

const _accountMovementsTableV3 =
    'CREATE TABLE account_movements (id TEXT PRIMARY KEY NOT NULL, transaction_id TEXT NOT NULL REFERENCES transactions(id) ON DELETE RESTRICT, account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT, signed_amount_paisa INTEGER NOT NULL CHECK(signed_amount_paisa!=0), category TEXT NOT NULL, reason TEXT)';

const _transactionsTableV3 =
    '''CREATE TABLE transactions (id TEXT PRIMARY KEY NOT NULL, operation_id TEXT NOT NULL UNIQUE, sequence INTEGER NOT NULL UNIQUE CHECK(sequence>0), type TEXT NOT NULL CHECK(type IN ('OPENING','PURCHASE','SALE','INVESTMENT','WITHDRAWAL','EXPENSE','INCOME','STOCK_LOSS','CASH_ADJUSTMENT','REVERSAL','SALE_RETURN','PURCHASE_RETURN','ACCOUNT_OPENING','RECEIVE','PAY')), posted_at_utc TEXT NOT NULL, local_day TEXT NOT NULL, total_paisa INTEGER NOT NULL CHECK(total_paisa>=0), note TEXT, invoice_reference TEXT, reverses_id TEXT UNIQUE REFERENCES transactions(id) ON DELETE RESTRICT, linked_transaction_id TEXT REFERENCES transactions(id) ON DELETE RESTRICT, reversal_reason TEXT, account_id TEXT REFERENCES accounts(id) ON DELETE RESTRICT, paid_paisa INTEGER NOT NULL DEFAULT 0 CHECK(paid_paisa>=0), sales_paisa INTEGER NOT NULL DEFAULT 0, cogs_paisa INTEGER NOT NULL DEFAULT 0, other_income_paisa INTEGER NOT NULL DEFAULT 0, expense_paisa INTEGER NOT NULL DEFAULT 0, stock_loss_paisa INTEGER NOT NULL DEFAULT 0, cash_adjustment_paisa INTEGER NOT NULL DEFAULT 0, investment_paisa INTEGER NOT NULL DEFAULT 0, withdrawal_paisa INTEGER NOT NULL DEFAULT 0, account_opening_paisa INTEGER NOT NULL DEFAULT 0, CHECK((type='REVERSAL' AND reverses_id IS NOT NULL AND linked_transaction_id IS NULL AND length(trim(reversal_reason))>0) OR (type IN ('SALE_RETURN','PURCHASE_RETURN') AND linked_transaction_id IS NOT NULL AND reverses_id IS NULL AND length(trim(reversal_reason))>0) OR (type NOT IN ('REVERSAL','SALE_RETURN','PURCHASE_RETURN') AND reverses_id IS NULL AND linked_transaction_id IS NULL AND reversal_reason IS NULL)), CHECK(paid_paisa<=total_paisa), CHECK(type NOT IN ('ACCOUNT_OPENING','RECEIVE','PAY') OR (account_id IS NOT NULL AND paid_paisa=0)), CHECK(type NOT IN ('SALE','PURCHASE','SALE_RETURN','PURCHASE_RETURN') OR account_id IS NOT NULL OR paid_paisa=total_paisa))''';

const _schemaV2 = [
  _productsTableV2,
  _productSearchIndex,
  _transactionsTableV2,
  _oneOpeningIndex,
  _transactionDayIndex,
  _transactionLinkedIndex,
  _transactionLinesTableV2,
  _transactionLinesOriginalIndex,
  'CREATE TABLE stock_movements (id TEXT PRIMARY KEY NOT NULL, transaction_id TEXT NOT NULL REFERENCES transactions(id) ON DELETE RESTRICT, product_id TEXT NOT NULL REFERENCES products(id) ON DELETE RESTRICT, source_line_id TEXT NOT NULL REFERENCES transaction_lines(id) ON DELETE RESTRICT, quantity_delta INTEGER NOT NULL CHECK(quantity_delta!=0), value_delta_paisa INTEGER NOT NULL)',
  'CREATE INDEX stock_product ON stock_movements(product_id,transaction_id)',
  'CREATE TABLE cash_movements (id TEXT PRIMARY KEY NOT NULL, transaction_id TEXT NOT NULL REFERENCES transactions(id) ON DELETE RESTRICT, signed_amount_paisa INTEGER NOT NULL, category TEXT NOT NULL, reason TEXT)',
  'CREATE INDEX cash_transaction ON cash_movements(transaction_id)',
  'CREATE TABLE product_balances (product_id TEXT PRIMARY KEY NOT NULL REFERENCES products(id) ON DELETE RESTRICT, quantity INTEGER NOT NULL CHECK(quantity>=0), value_paisa INTEGER NOT NULL CHECK(value_paisa>=0), CHECK(quantity!=0 OR value_paisa=0))',
  "CREATE TABLE settings (id INTEGER PRIMARY KEY CHECK(id=1), business_name TEXT NOT NULL, currency TEXT NOT NULL CHECK(currency='PKR'), time_zone TEXT NOT NULL CHECK(time_zone='Asia/Karachi'), opening_completed INTEGER NOT NULL CHECK(opening_completed=1), opening_capital_paisa INTEGER NOT NULL CHECK(opening_capital_paisa>=0), last_backup_at_utc TEXT)",
  ..._imeiSchemaV2,
];

const _schema = [
  _productsTableV2,
  _productSearchIndex,
  _accountsTableV3,
  _accountsSearchIndex,
  _accountsPhoneIndex,
  _transactionsTableV3,
  _oneOpeningIndex,
  _transactionDayIndex,
  _transactionLinkedIndex,
  _transactionAccountIndex,
  _transactionLinesTableV2,
  _transactionLinesOriginalIndex,
  'CREATE TABLE stock_movements (id TEXT PRIMARY KEY NOT NULL, transaction_id TEXT NOT NULL REFERENCES transactions(id) ON DELETE RESTRICT, product_id TEXT NOT NULL REFERENCES products(id) ON DELETE RESTRICT, source_line_id TEXT NOT NULL REFERENCES transaction_lines(id) ON DELETE RESTRICT, quantity_delta INTEGER NOT NULL CHECK(quantity_delta!=0), value_delta_paisa INTEGER NOT NULL)',
  'CREATE INDEX stock_product ON stock_movements(product_id,transaction_id)',
  'CREATE TABLE cash_movements (id TEXT PRIMARY KEY NOT NULL, transaction_id TEXT NOT NULL REFERENCES transactions(id) ON DELETE RESTRICT, signed_amount_paisa INTEGER NOT NULL, category TEXT NOT NULL, reason TEXT)',
  'CREATE INDEX cash_transaction ON cash_movements(transaction_id)',
  _accountMovementsTableV3,
  _accountMovAccountIndex,
  _accountMovTxIndex,
  'CREATE TABLE product_balances (product_id TEXT PRIMARY KEY NOT NULL REFERENCES products(id) ON DELETE RESTRICT, quantity INTEGER NOT NULL CHECK(quantity>=0), value_paisa INTEGER NOT NULL CHECK(value_paisa>=0), CHECK(quantity!=0 OR value_paisa=0))',
  "CREATE TABLE settings (id INTEGER PRIMARY KEY CHECK(id=1), business_name TEXT NOT NULL, currency TEXT NOT NULL CHECK(currency='PKR'), time_zone TEXT NOT NULL CHECK(time_zone='Asia/Karachi'), opening_completed INTEGER NOT NULL CHECK(opening_completed=1), opening_capital_paisa INTEGER NOT NULL CHECK(opening_capital_paisa>=0), last_backup_at_utc TEXT)",
  ..._imeiSchemaV2,
];
