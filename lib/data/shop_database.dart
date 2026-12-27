import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:uuid/uuid.dart';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'backup_service.dart';
import '../core/finance.dart';
import 'trade.dart';
part 'shop_database.g.dart';
part 'ledger_commands.dart';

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
  int get schemaVersion => 2;
  bool _maintenance = false;

  /// Frozen v1 schema fingerprint used to validate legacy backups and snapshots.
  static List<String> get schemaStatementsV1 => List.unmodifiable(_schemaV1);

  /// Current v2 schema fingerprint used to reject incompatible or altered restore files.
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
      } else {
        throw StateError('Unsupported schema migration $from -> $to.');
      }
    },
    beforeOpen: (_) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  Future<void> _migrateV1ToV2() async {
    // PRAGMA foreign_keys only takes effect outside a transaction in SQLite.
    await customStatement('PRAGMA foreign_keys = OFF');
    try {
      await transaction(() async {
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

        final fkIssues = await customSelect('PRAGMA foreign_key_check').get();
        if (fkIssues.isNotEmpty) {
          throw StateError(
            'Foreign key check failed after v1 to v2 migration.',
          );
        }
        final integrity = await customSelect('PRAGMA integrity_check').get();
        if (integrity.any((row) => row.data.values.single != 'ok')) {
          throw StateError('Integrity check failed after v1 to v2 migration.');
        }
        if (await isOpen()) {
          await verifyLedger();
        } else if (await cash() != 0 || await stock() != 0) {
          throw StateError('Unopened shop contains financial balances.');
        }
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

  /// Posts fully paid trades atomically; retries return the original posting.
  Future<String> postTrade({
    required String operationId,
    required bool sale,
    required List<TradeLine> lines,
    int freight = 0,
    String note = '',
    String reference = '',
    bool acknowledgeLowPrice = false,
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
    final merged = <String, TradeLine>{};
    for (final line in lines) {
      if (line.quantity <= 0 || line.price < 0 || (!sale && line.price == 0)) {
        throw ArgumentError('Use positive quantities and purchase costs.');
      }
      final old = merged[line.productId];
      if (old != null && old.price != line.price) {
        throw ArgumentError('Use one price for each product.');
      }
      merged[line.productId] = TradeLine(
        line.productId,
        checked(BigInt.from(old?.quantity ?? 0) + BigInt.from(line.quantity)),
        line.price,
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
    if (!sale && total > await cash()) {
      throw StateError('Not enough cash. Available ${money(await cash())}');
    }
    final catalogue = {
      for (final p in await products()) p.read<String>('id'): p,
    };
    final costs = <int>[];
    final warnings = <String>[];
    for (var i = 0; i < entries.length; i++) {
      final line = entries[i];
      final p = catalogue[line.productId];
      if (p == null || p.read<int>('active') != 1) {
        throw StateError('Select an active product.');
      }
      if (sale && line.quantity > p.read<int>('quantity')) {
        throw StateError('Not enough stock: ${p.read<String>('name')}.');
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
        warnings.add(p.read<String>('name'));
      }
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
    final type = sale ? 'SALE' : 'PURCHASE';
    await customStatement(
      'INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,note,invoice_reference,sales_paisa,cogs_paisa) VALUES (?,?,?,?,?,?,?,?,?,?,?)',
      [
        id,
        operationId,
        checked(BigInt.from(last) + BigInt.one),
        type,
        now.toIso8601String(),
        now.add(const Duration(hours: 5)).toIso8601String().substring(0, 10),
        total,
        note.trim(),
        reference.trim(),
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
    }
    if (total != 0) {
      await customStatement('INSERT INTO cash_movements VALUES (?,?,?,?,?)', [
        const Uuid().v4(),
        id,
        sale ? total : -total,
        type,
        null,
      ]);
    }
    await verifyLedger();
    return id;
  });

  /// Historical lines retain the cost calculated when the transaction posted.
  Future<List<QueryRow>> transactionLines(String id) => customSelect(
    'SELECT l.*,p.name FROM transaction_lines l JOIN products p ON p.id=l.product_id WHERE transaction_id=?',
    variables: [Variable(id)],
  ).get();

  /// Product movements in posting order, including the opening balance.
  Future<List<QueryRow>> movements(String id) => customSelect(
    'SELECT m.*,t.type,t.local_day,t.sequence FROM stock_movements m JOIN transactions t ON t.id=m.transaction_id WHERE product_id=? ORDER BY t.sequence DESC',
    variables: [Variable(id)],
  ).get();

  /// Creates a zero-stock product; catalogue edits never introduce stock or cash.
  Future<void> addProduct(
    String name,
    String code,
    String category,
    int price,
    int? threshold,
  ) async {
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
        'QUANTITY',
      ],
    );
  }

  /// Changes catalogue details only; stock and posted financial values stay intact.
  Future<void> updateProduct({
    required String id,
    required String name,
    required String code,
    required String category,
    required int price,
    required int? threshold,
  }) => transaction(() async {
    _assertWritable();
    if (name.trim().isEmpty ||
        price < 0 ||
        (threshold != null && threshold < 0)) {
      throw ArgumentError('Check product details.');
    }
    final found = await customSelect(
      'SELECT id FROM products WHERE id=?',
      variables: [Variable(id)],
    ).getSingleOrNull();
    if (found == null) throw StateError('Product no longer exists.');
    await customStatement(
      'UPDATE products SET name=?,normalized_name=?,code=?,category=?,default_sale_price_paisa=?,low_stock_threshold=? WHERE id=?',
      [
        name.trim(),
        normalize(name),
        code.trim().isEmpty ? null : code.trim().toUpperCase(),
        category.trim().isEmpty ? null : category.trim(),
        price,
        threshold,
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
        'SELECT id FROM products WHERE id=? AND active=1',
        variables: [Variable(line.productId)],
      ).get();
      if (product.isEmpty) {
        throw StateError('Select an active product.');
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

const _schema = [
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
