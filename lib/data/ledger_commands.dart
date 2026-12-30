part of 'shop_database.dart';

/// Permitted cash entries; owner capital stays separate from profit.
enum CashKind { investment, withdrawal, expense, income, adjustment }

/// Signed report contributions for an inclusive posting-day range.
class LedgerReport {
  LedgerReport(this.amounts, this.cashChange);
  final Map<String, int> amounts;
  final int cashChange;
  int get gross => checkedSigned(
    BigInt.from(amounts['sales_paisa']!) - BigInt.from(amounts['cogs_paisa']!),
  );
  int get profit => checkedSigned(
    BigInt.from(gross) +
        BigInt.from(amounts['other_income_paisa']!) -
        BigInt.from(amounts['expense_paisa']!) -
        BigInt.from(amounts['stock_loss_paisa']!) +
        BigInt.from(amounts['cash_adjustment_paisa']!),
  );
}

const _contributions = [
  'sales_paisa',
  'cogs_paisa',
  'other_income_paisa',
  'expense_paisa',
  'stock_loss_paisa',
  'cash_adjustment_paisa',
  'investment_paisa',
  'withdrawal_paisa',
  'account_opening_paisa',
];

/// Atomic cash, loss, correction and report services on the local ledger.
extension LedgerCommands on ShopDatabase {
  /// Warns about a device clock reporting a day before the previous posting.
  Future<String?> postingDayWarning() async {
    final last = await customSelect(
      'SELECT local_day FROM transactions ORDER BY sequence DESC LIMIT 1',
    ).getSingleOrNull();
    final day = DateTime.now()
        .toUtc()
        .add(const Duration(hours: 5))
        .toIso8601String()
        .substring(0, 10);
    if (last != null && day.compareTo(last.read<String>('local_day')) < 0) {
      return 'Check the phone clock: the posting day $day is before the previous entry. Entries remain in posting-sequence order.';
    }
    return null;
  }

  Future<String?> _priorOperation(String operation) async {
    _assertWritable();
    if (operation.trim().isEmpty) throw ArgumentError('Missing operation ID.');
    final row = await customSelect(
      'SELECT id FROM transactions WHERE operation_id=?',
      variables: [Variable(operation)],
    ).getSingleOrNull();
    return row?.read<String>('id');
  }

  Future<String> _header(
    String operation,
    String type,
    int total,
    String note, {
    Map<String, int> contributions = const {},
    String? original,
    String? linkedTransactionId,
    String? reason,
    String? accountId,
    int paidPaisa = 0,
  }) async {
    if (!await isOpen()) throw StateError('Complete opening setup first.');
    final last = (await customSelect(
      'SELECT COALESCE(MAX(sequence),0) AS n FROM transactions',
    ).getSingle()).read<int>('n');
    final now = DateTime.now().toUtc();
    final id = const Uuid().v4();
    await customStatement(
      'INSERT INTO transactions (id,operation_id,sequence,type,posted_at_utc,local_day,total_paisa,note,reverses_id,linked_transaction_id,reversal_reason,account_id,paid_paisa,${_contributions.join(',')}) VALUES (${List.filled(22, '?').join(',')})',
      [
        id,
        operation,
        checked(BigInt.from(last) + BigInt.one),
        type,
        now.toIso8601String(),
        now.add(const Duration(hours: 5)).toIso8601String().substring(0, 10),
        total,
        note.trim(),
        original,
        linkedTransactionId,
        reason,
        accountId,
        paidPaisa,
        for (final field in _contributions) contributions[field] ?? 0,
      ],
    );
    return id;
  }

  /// Count cash uses an actual count, not a manually entered difference.
  Future<String> postCash({
    required String operationId,
    required CashKind kind,
    required int amount,
    required String category,
    required String reason,
  }) => transaction(() async {
    final prior = await _priorOperation(operationId);
    if (prior != null) return prior;
    if (amount < 0 ||
        (amount == 0 && kind != CashKind.adjustment) ||
        category.trim().isEmpty ||
        reason.trim().isEmpty) {
      throw ArgumentError(
        'Enter a positive amount, category and reason. Counted cash may be zero.',
      );
    }
    final balance = await cash();
    final delta = kind == CashKind.adjustment
        ? checkedSigned(BigInt.from(amount) - BigInt.from(balance))
        : (kind == CashKind.withdrawal || kind == CashKind.expense)
        ? -amount
        : amount;
    if (delta == 0) {
      throw StateError('Count matches recorded cash. No adjustment is needed.');
    }
    if (BigInt.from(balance) + BigInt.from(delta) < BigInt.zero) {
      throw StateError('Available cash is ${money(balance)}.');
    }
    checked(BigInt.from(balance) + BigInt.from(delta));
    final type = switch (kind) {
      CashKind.investment => 'INVESTMENT',
      CashKind.withdrawal => 'WITHDRAWAL',
      CashKind.expense => 'EXPENSE',
      CashKind.income => 'INCOME',
      CashKind.adjustment => 'CASH_ADJUSTMENT',
    };
    final field = switch (kind) {
      CashKind.investment => 'investment_paisa',
      CashKind.withdrawal => 'withdrawal_paisa',
      CashKind.expense => 'expense_paisa',
      CashKind.income => 'other_income_paisa',
      CashKind.adjustment => 'cash_adjustment_paisa',
    };
    final id = await _header(
      operationId,
      type,
      checked(BigInt.from(delta).abs()),
      reason,
      contributions: {field: kind == CashKind.adjustment ? delta : amount},
    );
    await customStatement('INSERT INTO cash_movements VALUES (?,?,?,?,?)', [
      const Uuid().v4(),
      id,
      delta,
      category.trim(),
      reason.trim(),
    ]);
    await verifyLedger();
    return id;
  });

  /// Records owner-supplied inventory without a cash purchase or profit.
  /// Uses the existing investment contribution, preserving backup compatibility.
  Future<String> postExistingStock({
    required String operationId,
    required String productId,
    required int quantity,
    required int unitCost,
    String note = '',
    List<ImeiUnitInput>? imeiUnits,
  }) => transaction(() async {
    final prior = await _priorOperation(operationId);
    if (prior != null) return prior;
    if (quantity <= 0 || unitCost < 0) {
      throw ArgumentError(
        'Enter a positive whole quantity and a nonnegative cost.',
      );
    }
    final p = (await products())
        .where((p) => p.read<String>('id') == productId)
        .firstOrNull;
    if (p == null || p.read<int>('active') != 1) {
      throw StateError('Select an active product.');
    }
    final mode = TrackingMode.fromSql(p.read<String>('tracking_mode'));
    final name = p.read<String>('name');
    List<ImeiUnitInput> validatedImeis = const [];
    if (mode == TrackingMode.quantity) {
      if (imeiUnits != null && imeiUnits.isNotEmpty) {
        throw ArgumentError(
          'IMEI units are only allowed for IMEI-tracked products.',
        );
      }
    } else {
      if (imeiUnits == null || imeiUnits.length != quantity) {
        throw ArgumentError(
          'Provide $quantity IMEI ${quantity == 1 ? 'unit' : 'units'} for $name.',
        );
      }
      validatedImeis = validateImeiBatch(imeiUnits);
      await _assertImeisAvailableForInStock([
        for (final u in validatedImeis) ...[
          u.imei1,
          if (u.imei2 != null) u.imei2!,
        ],
      ]);
    }
    final value = checked(BigInt.from(quantity) * BigInt.from(unitCost));
    final nextQuantity = checked(
      BigInt.from(p.read<int>('quantity')) + BigInt.from(quantity),
    );
    final nextValue = checked(
      BigInt.from(p.read<int>('value_paisa')) + BigInt.from(value),
    );
    final id = await _header(
      operationId,
      'INVESTMENT',
      value,
      note,
      contributions: {'investment_paisa': value},
    );
    final line = const Uuid().v4();
    await customStatement(
      'INSERT INTO transaction_lines (id,transaction_id,product_id,quantity,unit_price_paisa,allocated_freight_paisa,revenue_paisa,cost_paisa) VALUES (?,?,?,?,?,0,0,?)',
      [line, id, productId, quantity, unitCost, value],
    );
    await customStatement('INSERT INTO stock_movements VALUES (?,?,?,?,?,?)', [
      const Uuid().v4(),
      id,
      productId,
      line,
      quantity,
      value,
    ]);
    await customStatement(
      'INSERT INTO product_balances VALUES (?,?,?) ON CONFLICT(product_id) DO UPDATE SET quantity=excluded.quantity,value_paisa=excluded.value_paisa',
      [productId, nextQuantity, nextValue],
    );
    if (validatedImeis.isNotEmpty) {
      final nowIso = DateTime.now().toUtc().toIso8601String();
      for (final unit in validatedImeis) {
        final unitId = const Uuid().v4();
        await customStatement(
          'INSERT INTO imei_units (id,product_id,imei1,imei2,cost_paisa,condition,pta_status,status,purchase_tx_id,sale_tx_id,notes,created_at_utc) VALUES (?,?,?,?,?,?,?,?,?,NULL,?,?)',
          [
            unitId,
            productId,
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
          [const Uuid().v4(), id, line, unitId, 'IN'],
        );
      }
    }
    await verifyLedger();
    return id;
  });

  /// Removes damaged or missing pieces at their current weighted cost, or exact
  /// per-unit cost for IMEI-tracked products.
  Future<String> postStockLoss({
    required String operationId,
    required String productId,
    required int quantity,
    required String reason,
    List<String>? imeiUnitIds,
  }) => transaction(() async {
    final prior = await _priorOperation(operationId);
    if (prior != null) return prior;
    if (quantity <= 0 || reason.trim().isEmpty) {
      throw ArgumentError('Enter a positive quantity and reason.');
    }
    final p = (await products())
        .where((p) => p.read<String>('id') == productId)
        .firstOrNull;
    if (p == null || p.read<int>('active') != 1) {
      throw StateError('Select an active product.');
    }
    final available = p.read<int>('quantity');
    if (quantity > available) {
      throw StateError('Only $available pieces available.');
    }
    final mode = TrackingMode.fromSql(p.read<String>('tracking_mode'));
    final name = p.read<String>('name');
    final int cost;
    List<String> lostUnitIds = const [];
    if (mode == TrackingMode.quantity) {
      if (imeiUnitIds != null && imeiUnitIds.isNotEmpty) {
        throw ArgumentError(
          'IMEI unit IDs are only allowed for IMEI-tracked products.',
        );
      }
      cost = stockCost(p.read<int>('value_paisa'), available, quantity);
    } else {
      if (imeiUnitIds == null || imeiUnitIds.length != quantity) {
        throw ArgumentError(
          'Select $quantity IMEI ${quantity == 1 ? 'unit' : 'units'} for $name.',
        );
      }
      if (imeiUnitIds.toSet().length != imeiUnitIds.length) {
        throw ArgumentError('Each selected IMEI unit must be unique.');
      }
      final units = await _loadImeiUnitsByIds(imeiUnitIds);
      if (units.length != imeiUnitIds.length) {
        throw StateError('Selected IMEI unit is not available for $name.');
      }
      var costBig = BigInt.zero;
      for (final unitId in imeiUnitIds) {
        final row = units[unitId]!;
        if (row.read<String>('product_id') != productId) {
          throw StateError('Selected IMEI unit does not belong to $name.');
        }
        if (row.read<String>('status') != ImeiUnitStatus.inStock.sqlValue) {
          throw StateError('Selected IMEI unit is no longer in stock.');
        }
        costBig += BigInt.from(row.read<int>('cost_paisa'));
      }
      cost = checked(costBig);
      lostUnitIds = imeiUnitIds;
    }
    final id = await _header(
      operationId,
      'STOCK_LOSS',
      cost,
      reason,
      contributions: {'stock_loss_paisa': cost},
    );
    final line = const Uuid().v4();
    await customStatement(
      'INSERT INTO transaction_lines (id,transaction_id,product_id,quantity,unit_price_paisa,allocated_freight_paisa,revenue_paisa,cost_paisa) VALUES (?,?,?,?,0,0,0,?)',
      [line, id, productId, quantity, cost],
    );
    await customStatement('INSERT INTO stock_movements VALUES (?,?,?,?,?,?)', [
      const Uuid().v4(),
      id,
      productId,
      line,
      -quantity,
      -cost,
    ]);
    await customStatement(
      'UPDATE product_balances SET quantity=?,value_paisa=? WHERE product_id=?',
      [available - quantity, p.read<int>('value_paisa') - cost, productId],
    );
    for (final unitId in lostUnitIds) {
      await customStatement("UPDATE imei_units SET status='LOST' WHERE id=?", [
        unitId,
      ]);
      await customStatement(
        'INSERT INTO transaction_imei_links (id,transaction_id,line_id,imei_unit_id,event) VALUES (?,?,?,?,?)',
        [const Uuid().v4(), id, line, unitId, 'LOST'],
      );
    }
    await verifyLedger();
    return id;
  });

  /// Finds the latest original still effective, excluding opening, reversals,
  /// and entries that still have unreversed linked returns.
  Future<String?> cancellableId() async => (await customSelect(
    "SELECT t.id FROM transactions t "
    "WHERE t.type NOT IN ('OPENING','REVERSAL') "
    "AND NOT EXISTS (SELECT 1 FROM transactions r WHERE r.reverses_id=t.id) "
    "AND NOT EXISTS ("
    "  SELECT 1 FROM transactions lr "
    "  WHERE lr.linked_transaction_id=t.id "
    "  AND NOT EXISTS (SELECT 1 FROM transactions r2 WHERE r2.reverses_id=lr.id)"
    ") "
    "ORDER BY t.sequence DESC LIMIT 1",
  ).getSingleOrNull())?.read<String>('id');

  /// Appends exact inverses using original source lines and stored costs.
  Future<String> cancelLatest({
    required String operationId,
    required String originalId,
    required String reason,
  }) => transaction(() async {
    final prior = await _priorOperation(operationId);
    if (prior != null) return prior;
    if (reason.trim().isEmpty) {
      throw ArgumentError('Enter a cancellation reason.');
    }
    final activeLinked = await customSelect(
      'SELECT lr.id FROM transactions lr '
      'WHERE lr.linked_transaction_id=? '
      'AND NOT EXISTS (SELECT 1 FROM transactions r WHERE r.reverses_id=lr.id) '
      'LIMIT 1',
      variables: [Variable(originalId)],
    ).get();
    if (activeLinked.isNotEmpty) {
      throw StateError('Cancel linked returns before cancelling this entry.');
    }
    if (await cancellableId() != originalId) {
      throw StateError(
        'Only the latest effective original entry can be cancelled. Undo later entries first.',
      );
    }
    final original = await transactionHeader(originalId);
    final cashRows = await cashDetails(originalId);
    final accountRows = await accountDetails(originalId);
    final stockRows = await customSelect(
      'SELECT * FROM stock_movements WHERE transaction_id=?',
      variables: [Variable(originalId)],
    ).get();
    final imeiLinks = await transactionImeiUnits(originalId);
    final linkedOrigTxId = original.readNullable<String>(
      'linked_transaction_id',
    );

    final imeiReversals =
        <
          ({
            String unitId,
            String lineId,
            String nextStatus,
            String? nextSaleTxId,
          })
        >[];
    final reenteringImeis = <String>[];
    for (final row in imeiLinks) {
      final unitId = row.read<String>('id');
      final lineId = row.read<String>('link_line_id');
      final event = row.read<String>('link_event');
      final curStatus = row.read<String>('status');
      final curSaleTxId = row.readNullable<String>('sale_tx_id');
      final i1 = row.read<String>('imei1');
      final i2 = row.readNullable<String>('imei2');

      switch (event) {
        case 'IN':
          if (curStatus != ImeiUnitStatus.inStock.sqlValue) {
            throw StateError(
              'Cannot cancel entry: one or more IMEI units are no longer in stock.',
            );
          }
          imeiReversals.add((
            unitId: unitId,
            lineId: lineId,
            nextStatus: ImeiUnitStatus.returned.sqlValue,
            nextSaleTxId: null,
          ));
        case 'OUT':
          if (curStatus != ImeiUnitStatus.sold.sqlValue ||
              curSaleTxId != originalId) {
            throw StateError(
              'Cannot cancel sale: one or more IMEI units have changed status.',
            );
          }
          reenteringImeis.add(i1);
          if (i2 != null) reenteringImeis.add(i2);
          imeiReversals.add((
            unitId: unitId,
            lineId: lineId,
            nextStatus: ImeiUnitStatus.inStock.sqlValue,
            nextSaleTxId: null,
          ));
        case 'LOST':
          if (curStatus != ImeiUnitStatus.lost.sqlValue) {
            throw StateError(
              'Cannot cancel stock loss: one or more IMEI units have changed status.',
            );
          }
          reenteringImeis.add(i1);
          if (i2 != null) reenteringImeis.add(i2);
          imeiReversals.add((
            unitId: unitId,
            lineId: lineId,
            nextStatus: ImeiUnitStatus.inStock.sqlValue,
            nextSaleTxId: null,
          ));
        case 'RETURN_RESTOCK':
          if (curStatus != ImeiUnitStatus.inStock.sqlValue) {
            throw StateError(
              'Cannot cancel sale return: one or more IMEI units are no longer in stock.',
            );
          }
          if (linkedOrigTxId == null) {
            throw StateError('Missing original sale reference.');
          }
          imeiReversals.add((
            unitId: unitId,
            lineId: lineId,
            nextStatus: ImeiUnitStatus.sold.sqlValue,
            nextSaleTxId: linkedOrigTxId,
          ));
        case 'RETURN_DAMAGED':
          if (curStatus != ImeiUnitStatus.lost.sqlValue) {
            throw StateError(
              'Cannot cancel sale return: one or more IMEI units have changed status.',
            );
          }
          if (linkedOrigTxId == null) {
            throw StateError('Missing original sale reference.');
          }
          imeiReversals.add((
            unitId: unitId,
            lineId: lineId,
            nextStatus: ImeiUnitStatus.sold.sqlValue,
            nextSaleTxId: linkedOrigTxId,
          ));
        case 'PURCHASE_RETURN':
          if (curStatus != ImeiUnitStatus.returned.sqlValue) {
            throw StateError(
              'Cannot cancel purchase return: one or more IMEI units have changed status.',
            );
          }
          reenteringImeis.add(i1);
          if (i2 != null) reenteringImeis.add(i2);
          imeiReversals.add((
            unitId: unitId,
            lineId: lineId,
            nextStatus: ImeiUnitStatus.inStock.sqlValue,
            nextSaleTxId: null,
          ));
        default:
          throw StateError('Unsupported IMEI link event for reversal: $event.');
      }
    }
    if (reenteringImeis.isNotEmpty) {
      await _assertImeisAvailableForInStock(reenteringImeis);
    }

    final inverseCash = -cashRows.fold(
      BigInt.zero,
      (a, r) => a + BigInt.from(r.read<int>('signed_amount_paisa')),
    );
    final balance = await cash();
    if (BigInt.from(balance) + inverseCash < BigInt.zero) {
      throw StateError('Not enough cash. Available ${money(balance)}.');
    }
    checked(BigInt.from(balance) + inverseCash);
    final id = await _header(
      operationId,
      'REVERSAL',
      original.read<int>('total_paisa'),
      reason,
      original: originalId,
      reason: reason.trim(),
      accountId: original.readNullable<String>('account_id'),
      contributions: {
        for (final f in _contributions)
          f: checkedSigned(-BigInt.from(original.read<int>(f))),
      },
    );
    for (final row in cashRows) {
      await customStatement('INSERT INTO cash_movements VALUES (?,?,?,?,?)', [
        const Uuid().v4(),
        id,
        checkedSigned(-BigInt.from(row.read<int>('signed_amount_paisa'))),
        row.read<String>('category'),
        reason.trim(),
      ]);
    }
    for (final row in accountRows) {
      await customStatement(
        'INSERT INTO account_movements (id,transaction_id,account_id,signed_amount_paisa,category,reason) '
        'VALUES (?,?,?,?,?,?)',
        [
          const Uuid().v4(),
          id,
          row.read<String>('account_id'),
          checkedSigned(-BigInt.from(row.read<int>('signed_amount_paisa'))),
          row.read<String>('category'),
          reason.trim(),
        ],
      );
    }
    for (final row in stockRows) {
      final productId = row.read<String>('product_id');
      final p = await customSelect(
        'SELECT * FROM product_balances WHERE product_id=?',
        variables: [Variable(productId)],
      ).getSingle();
      final q = checked(
        BigInt.from(p.read<int>('quantity')) -
            BigInt.from(row.read<int>('quantity_delta')),
      );
      final v = checked(
        BigInt.from(p.read<int>('value_paisa')) -
            BigInt.from(row.read<int>('value_delta_paisa')),
      );
      await customStatement(
        'INSERT INTO stock_movements VALUES (?,?,?,?,?,?)',
        [
          const Uuid().v4(),
          id,
          productId,
          row.read<String>('source_line_id'),
          -row.read<int>('quantity_delta'),
          checkedSigned(-BigInt.from(row.read<int>('value_delta_paisa'))),
        ],
      );
      await customStatement(
        'UPDATE product_balances SET quantity=?,value_paisa=? WHERE product_id=?',
        [q, v, productId],
      );
    }
    for (final rev in imeiReversals) {
      await customStatement(
        'UPDATE imei_units SET status=?,sale_tx_id=? WHERE id=?',
        [rev.nextStatus, rev.nextSaleTxId, rev.unitId],
      );
      await customStatement(
        'INSERT INTO transaction_imei_links (id,transaction_id,line_id,imei_unit_id,event) VALUES (?,?,?,?,?)',
        [const Uuid().v4(), id, rev.lineId, rev.unitId, 'REVERSAL'],
      );
    }
    await verifyLedger();
    return id;
  });

  /// Reverses an older (or latest) eligible cash op or existing-stock investment.
  Future<String> reverseEntry({
    required String operationId,
    required String originalId,
    required String reason,
  }) => transaction(() async {
    final prior = await _priorOperation(operationId);
    if (prior != null) return prior;
    if (!await isOpen()) throw StateError('Complete opening setup first.');
    if (reason.trim().isEmpty) {
      throw ArgumentError('Enter a reversal reason.');
    }
    final original = await customSelect(
      'SELECT * FROM transactions WHERE id=?',
      variables: [Variable(originalId)],
    ).getSingleOrNull();
    if (original == null) {
      throw StateError('Entry not found.');
    }
    final alreadyReversed = await customSelect(
      'SELECT id FROM transactions WHERE reverses_id=?',
      variables: [Variable(originalId)],
    ).get();
    if (alreadyReversed.isNotEmpty) {
      throw StateError('Entry is already reversed.');
    }
    final type = original.read<String>('type');
    if (!const {
      'EXPENSE',
      'WITHDRAWAL',
      'INCOME',
      'INVESTMENT',
      'ACCOUNT_OPENING',
      'RECEIVE',
      'PAY',
    }.contains(type)) {
      throw StateError('This entry type cannot be reversed directly.');
    }
    final cashRows = await cashDetails(originalId);
    final accountRows = await accountDetails(originalId);
    final stockRows = await customSelect(
      'SELECT m.*, p.name, p.tracking_mode FROM stock_movements m '
      'JOIN products p ON p.id=m.product_id '
      'WHERE m.transaction_id=?',
      variables: [Variable(originalId)],
    ).get();

    // Cash-op / account-op reversal (EXPENSE, WITHDRAWAL, INCOME, cash-only INVESTMENT, ACCOUNT_OPENING, RECEIVE, PAY).
    if (stockRows.isEmpty) {
      final inverseCash = -cashRows.fold(
        BigInt.zero,
        (a, r) => a + BigInt.from(r.read<int>('signed_amount_paisa')),
      );
      final balance = await cash();
      if (BigInt.from(balance) + inverseCash < BigInt.zero) {
        throw StateError('Not enough cash. Available ${money(balance)}.');
      }
      checked(BigInt.from(balance) + inverseCash);
      final id = await _header(
        operationId,
        'REVERSAL',
        original.read<int>('total_paisa'),
        reason,
        original: originalId,
        reason: reason.trim(),
        accountId: original.readNullable<String>('account_id'),
        contributions: {
          for (final f in _contributions)
            f: checkedSigned(-BigInt.from(original.read<int>(f))),
        },
      );
      for (final row in cashRows) {
        await customStatement('INSERT INTO cash_movements VALUES (?,?,?,?,?)', [
          const Uuid().v4(),
          id,
          checkedSigned(-BigInt.from(row.read<int>('signed_amount_paisa'))),
          row.read<String>('category'),
          reason.trim(),
        ]);
      }
      for (final row in accountRows) {
        await customStatement(
          'INSERT INTO account_movements (id,transaction_id,account_id,signed_amount_paisa,category,reason) '
          'VALUES (?,?,?,?,?,?)',
          [
            const Uuid().v4(),
            id,
            row.read<String>('account_id'),
            checkedSigned(-BigInt.from(row.read<int>('signed_amount_paisa'))),
            row.read<String>('category'),
            reason.trim(),
          ],
        );
      }
      await verifyLedger();
      return id;
    }

    // Stock-only INVESTMENT (Existing stock added).
    if (type != 'INVESTMENT' || cashRows.isNotEmpty) {
      throw StateError('This entry type cannot be reversed directly.');
    }
    final imeiLinksByLine = <String, List<QueryRow>>{};
    for (final link in await transactionImeiUnits(originalId, event: 'IN')) {
      imeiLinksByLine
          .putIfAbsent(link.read<String>('link_line_id'), () => [])
          .add(link);
    }
    final updates =
        <
          ({
            String productId,
            String sourceLineId,
            int origQty,
            int removedValue,
            int nextQty,
            int nextValue,
            List<String> imeiUnitIds,
          })
        >[];
    var totalVariance = BigInt.zero;
    for (final row in stockRows) {
      final productId = row.read<String>('product_id');
      final sourceLineId = row.read<String>('source_line_id');
      final name = row.read<String>('name');
      final mode = TrackingMode.fromSql(row.read<String>('tracking_mode'));
      final origQty = row.read<int>('quantity_delta');
      final origValue = row.read<int>('value_delta_paisa');
      final bal = await customSelect(
        'SELECT quantity, value_paisa FROM product_balances WHERE product_id=?',
        variables: [Variable(productId)],
      ).getSingleOrNull();
      final currentQty = bal?.read<int>('quantity') ?? 0;
      final currentValue = bal?.read<int>('value_paisa') ?? 0;

      final int removedValue;
      var lineUnitIds = const <String>[];
      if (mode == TrackingMode.imei) {
        final units = imeiLinksByLine[sourceLineId] ?? const <QueryRow>[];
        final inStockUnits = units
            .where(
              (u) =>
                  u.read<String>('status') == ImeiUnitStatus.inStock.sqlValue,
            )
            .toList();
        if (units.length != origQty || inStockUnits.length != origQty) {
          final k = inStockUnits.length;
          throw StateError(
            'Only $k ${k == 1 ? 'unit' : 'units'} of $name from this entry currently in stock.',
          );
        }
        removedValue = checked(
          units.fold(
            BigInt.zero,
            (sum, u) => sum + BigInt.from(u.read<int>('cost_paisa')),
          ),
        );
        lineUnitIds = [for (final u in units) u.read<String>('id')];
      } else {
        if (currentQty < origQty) {
          throw StateError(
            'Only $currentQty ${currentQty == 1 ? 'piece' : 'pieces'} of $name currently in stock.',
          );
        }
        final useWeighted =
            (currentQty == origQty && currentValue != origValue) ||
            currentValue < origValue;
        removedValue = useWeighted
            ? stockCost(currentValue, currentQty, origQty)
            : origValue;
      }

      final nextQty = checked(BigInt.from(currentQty) - BigInt.from(origQty));
      final nextValue = checked(
        BigInt.from(currentValue) - BigInt.from(removedValue),
      );
      totalVariance += BigInt.from(removedValue) - BigInt.from(origValue);
      updates.add((
        productId: productId,
        sourceLineId: sourceLineId,
        origQty: origQty,
        removedValue: removedValue,
        nextQty: nextQty,
        nextValue: nextValue,
        imeiUnitIds: lineUnitIds,
      ));
    }

    final contributions = {
      for (final f in _contributions)
        f: checkedSigned(-BigInt.from(original.read<int>(f))),
    };
    contributions['cogs_paisa'] = checkedSigned(
      BigInt.from(contributions['cogs_paisa']!) + totalVariance,
    );
    final id = await _header(
      operationId,
      'REVERSAL',
      original.read<int>('total_paisa'),
      reason,
      original: originalId,
      reason: reason.trim(),
      contributions: contributions,
    );
    for (final u in updates) {
      await customStatement(
        'INSERT INTO stock_movements VALUES (?,?,?,?,?,?)',
        [
          const Uuid().v4(),
          id,
          u.productId,
          u.sourceLineId,
          -u.origQty,
          checkedSigned(-BigInt.from(u.removedValue)),
        ],
      );
      await customStatement(
        'UPDATE product_balances SET quantity=?,value_paisa=? WHERE product_id=?',
        [u.nextQty, u.nextValue, u.productId],
      );
      for (final unitId in u.imeiUnitIds) {
        await customStatement(
          "UPDATE imei_units SET status='RETURNED',sale_tx_id=NULL WHERE id=?",
          [unitId],
        );
        await customStatement(
          'INSERT INTO transaction_imei_links (id,transaction_id,line_id,imei_unit_id,event) VALUES (?,?,?,?,?)',
          [const Uuid().v4(), id, u.sourceLineId, unitId, 'REVERSAL'],
        );
      }
    }
    await verifyLedger();
    return id;
  });

  /// Posts a full or partial customer return against a prior unreversed sale.
  ///
  /// Walk-in sales always refund cash. Account-linked sales require an explicit
  /// [settlement] choice: [ReturnSettlement.adjustAccount] reduces the account
  /// balance without moving cash; [ReturnSettlement.refundCash] refunds cash
  /// from the drawer without changing the account balance.
  Future<String> postSaleReturn({
    required String operationId,
    required String originalSaleId,
    required List<SaleReturnLineInput> lines,
    required String reason,
    ReturnSettlement? settlement,
  }) => transaction(() async {
    final prior = await _priorOperation(operationId);
    if (prior != null) return prior;
    if (!await isOpen()) throw StateError('Complete opening setup first.');
    if (lines.isEmpty || reason.trim().isEmpty) {
      throw ArgumentError('Select items and enter a return reason.');
    }
    final original = await customSelect(
      'SELECT * FROM transactions WHERE id=?',
      variables: [Variable(originalSaleId)],
    ).getSingleOrNull();
    if (original == null) {
      throw StateError('Original sale not found.');
    }
    if (original.read<String>('type') != 'SALE') {
      throw StateError('Sale returns can only be posted against a sale.');
    }
    final reversed = await customSelect(
      'SELECT id FROM transactions WHERE reverses_id=?',
      variables: [Variable(originalSaleId)],
    ).get();
    if (reversed.isNotEmpty) {
      throw StateError('Cannot return a cancelled sale.');
    }

    final origLines = await transactionLines(originalSaleId);
    final origById = {for (final l in origLines) l.read<String>('id'): l};
    final alreadyReturned = await returnedLineTotals(
      originalSaleId,
      returnType: 'SALE_RETURN',
    );
    final soldImeiByLine = <String, Map<String, QueryRow>>{};
    for (final row in await transactionImeiUnits(
      originalSaleId,
      event: 'OUT',
    )) {
      soldImeiByLine.putIfAbsent(
        row.read<String>('link_line_id'),
        () => {},
      )[row.read<String>('id')] = row;
    }

    final seen = <String>{};
    final allReturnedUnitIds = <String>{};
    final restockImeis = <String>[];
    final prepared =
        <
          ({
            String originalLineId,
            String productId,
            int quantity,
            int unitPrice,
            int refund,
            int restoredCost,
            ReturnDisposition disposition,
            List<String> imeiUnitIds,
          })
        >[];
    var totalRefundBig = BigInt.zero;
    var totalCogsBig = BigInt.zero;
    var totalStockLossBig = BigInt.zero;

    for (final line in lines) {
      if (line.quantity <= 0) {
        throw ArgumentError('Return quantity must be positive.');
      }
      if (!seen.add(line.originalLineId)) {
        throw ArgumentError('Duplicate return line.');
      }
      final orig = origById[line.originalLineId];
      if (orig == null) {
        throw ArgumentError('Line does not belong to this sale.');
      }
      final origQty = orig.read<int>('quantity');
      final origCost = orig.read<int>('cost_paisa');
      final origUnitPrice = orig.read<int>('unit_price_paisa');
      final name = orig.read<String>('name');
      final mode = TrackingMode.fromSql(orig.read<String>('tracking_mode'));
      final priorRet = alreadyReturned[line.originalLineId];
      final remainingQty = origQty - (priorRet?.qty ?? 0);
      final remainingCost = origCost - (priorRet?.cost ?? 0);
      if (line.quantity > remainingQty) {
        throw StateError(
          'Only $remainingQty ${remainingQty == 1 ? 'piece' : 'pieces'} of $name remain returnable.',
        );
      }
      final refund = checked(
        BigInt.from(line.quantity) * BigInt.from(origUnitPrice),
      );
      final int restoredCost;
      var lineUnitIds = const <String>[];
      if (mode == TrackingMode.quantity) {
        if (line.imeiUnitIds != null && line.imeiUnitIds!.isNotEmpty) {
          throw ArgumentError(
            'IMEI unit IDs are only allowed for IMEI-tracked products.',
          );
        }
        restoredCost = remainingCost == 0
            ? 0
            : line.quantity == remainingQty
            ? remainingCost
            : stockCost(remainingCost, remainingQty, line.quantity);
      } else {
        final unitIds = line.imeiUnitIds;
        if (unitIds == null || unitIds.length != line.quantity) {
          throw ArgumentError(
            'Select ${line.quantity} IMEI ${line.quantity == 1 ? 'unit' : 'units'} for $name.',
          );
        }
        final soldUnits = soldImeiByLine[line.originalLineId] ?? const {};
        var costBig = BigInt.zero;
        for (final unitId in unitIds) {
          if (!allReturnedUnitIds.add(unitId)) {
            throw ArgumentError('Each returned IMEI unit must be unique.');
          }
          final unit = soldUnits[unitId];
          if (unit == null) {
            throw ArgumentError(
              'Selected IMEI unit does not belong to this sale line.',
            );
          }
          if (unit.read<String>('status') != ImeiUnitStatus.sold.sqlValue ||
              unit.readNullable<String>('sale_tx_id') != originalSaleId) {
            throw StateError(
              'Selected IMEI unit is not returnable on this sale.',
            );
          }
          costBig += BigInt.from(unit.read<int>('cost_paisa'));
          if (line.disposition == ReturnDisposition.restock) {
            restockImeis.add(unit.read<String>('imei1'));
            final i2 = unit.readNullable<String>('imei2');
            if (i2 != null) restockImeis.add(i2);
          }
        }
        restoredCost = checked(costBig);
        lineUnitIds = unitIds;
      }

      totalRefundBig += BigInt.from(refund);
      totalCogsBig += BigInt.from(restoredCost);
      if (line.damagedLoss) {
        totalStockLossBig += BigInt.from(restoredCost);
      }
      prepared.add((
        originalLineId: line.originalLineId,
        productId: orig.read<String>('product_id'),
        quantity: line.quantity,
        unitPrice: origUnitPrice,
        refund: refund,
        restoredCost: restoredCost,
        disposition: line.disposition,
        imeiUnitIds: lineUnitIds,
      ));
    }

    if (restockImeis.isNotEmpty) {
      await _assertImeisAvailableForInStock(restockImeis);
    }

    final totalRefund = checked(totalRefundBig);
    final totalCogs = checked(totalCogsBig);
    final totalStockLoss = checked(totalStockLossBig);
    final origAccountId = original.readNullable<String>('account_id');
    final int cashRefund;
    final int creditAdjustment;
    if (origAccountId == null) {
      if (settlement == ReturnSettlement.adjustAccount) {
        throw ArgumentError(
          'Account settlement is only available for account-linked sales.',
        );
      }
      cashRefund = totalRefund;
      creditAdjustment = 0;
    } else {
      if (settlement == null) {
        throw ArgumentError('Choose how to settle this account sale return.');
      }
      if (settlement == ReturnSettlement.adjustAccount) {
        cashRefund = 0;
        creditAdjustment = totalRefund;
      } else {
        cashRefund = totalRefund;
        creditAdjustment = 0;
      }
    }
    if (cashRefund > 0) {
      final balance = await cash();
      if (cashRefund > balance) {
        throw StateError('Not enough cash. Available ${money(balance)}.');
      }
    }

    final txId = await _header(
      operationId,
      'SALE_RETURN',
      totalRefund,
      reason,
      linkedTransactionId: originalSaleId,
      reason: reason.trim(),
      accountId: origAccountId,
      paidPaisa: cashRefund,
      contributions: {
        'sales_paisa': checkedSigned(-BigInt.from(totalRefund)),
        'cogs_paisa': checkedSigned(-BigInt.from(totalCogs)),
        'stock_loss_paisa': totalStockLoss,
      },
    );

    for (final item in prepared) {
      final lineId = const Uuid().v4();
      await customStatement(
        'INSERT INTO transaction_lines (id,transaction_id,product_id,quantity,unit_price_paisa,allocated_freight_paisa,revenue_paisa,cost_paisa,original_line_id,return_disposition) VALUES (?,?,?,?,?,0,?,?,?,?)',
        [
          lineId,
          txId,
          item.productId,
          item.quantity,
          item.unitPrice,
          item.refund,
          item.restoredCost,
          item.originalLineId,
          item.disposition.sqlValue,
        ],
      );
      if (item.disposition == ReturnDisposition.restock) {
        final bal = await customSelect(
          'SELECT quantity, value_paisa FROM product_balances WHERE product_id=?',
          variables: [Variable(item.productId)],
        ).getSingleOrNull();
        final nextQty = checked(
          BigInt.from(bal?.read<int>('quantity') ?? 0) +
              BigInt.from(item.quantity),
        );
        final nextValue = checked(
          BigInt.from(bal?.read<int>('value_paisa') ?? 0) +
              BigInt.from(item.restoredCost),
        );
        await customStatement(
          'INSERT INTO stock_movements VALUES (?,?,?,?,?,?)',
          [
            const Uuid().v4(),
            txId,
            item.productId,
            lineId,
            item.quantity,
            item.restoredCost,
          ],
        );
        await customStatement(
          'INSERT INTO product_balances VALUES (?,?,?) ON CONFLICT(product_id) DO UPDATE SET quantity=excluded.quantity,value_paisa=excluded.value_paisa',
          [item.productId, nextQty, nextValue],
        );
        for (final unitId in item.imeiUnitIds) {
          await customStatement(
            "UPDATE imei_units SET status='IN_STOCK',sale_tx_id=NULL WHERE id=?",
            [unitId],
          );
          await customStatement(
            'INSERT INTO transaction_imei_links (id,transaction_id,line_id,imei_unit_id,event) VALUES (?,?,?,?,?)',
            [const Uuid().v4(), txId, lineId, unitId, 'RETURN_RESTOCK'],
          );
        }
      } else {
        for (final unitId in item.imeiUnitIds) {
          await customStatement(
            "UPDATE imei_units SET status='LOST',sale_tx_id=NULL WHERE id=?",
            [unitId],
          );
          await customStatement(
            'INSERT INTO transaction_imei_links (id,transaction_id,line_id,imei_unit_id,event) VALUES (?,?,?,?,?)',
            [const Uuid().v4(), txId, lineId, unitId, 'RETURN_DAMAGED'],
          );
        }
      }
    }

    if (cashRefund != 0) {
      await customStatement('INSERT INTO cash_movements VALUES (?,?,?,?,?)', [
        const Uuid().v4(),
        txId,
        checkedSigned(-BigInt.from(cashRefund)),
        'SALE_RETURN',
        reason.trim(),
      ]);
    }
    if (origAccountId != null && creditAdjustment != 0) {
      await customStatement(
        'INSERT INTO account_movements (id,transaction_id,account_id,signed_amount_paisa,category,reason) '
        'VALUES (?,?,?,?,?,?)',
        [
          const Uuid().v4(),
          txId,
          origAccountId,
          checkedSigned(-BigInt.from(creditAdjustment)),
          'SALE_RETURN',
          reason.trim(),
        ],
      );
    }
    await verifyLedger();
    return txId;
  });

  /// Posts a full or partial supplier return of unsold stock against a prior purchase.
  ///
  /// Walk-in purchases always refund cash. Account-linked purchases require an
  /// explicit [settlement] choice: [ReturnSettlement.adjustAccount] reduces the
  /// payable balance without moving cash; [ReturnSettlement.refundCash] receives
  /// cash into the drawer without changing the account balance.
  Future<String> postPurchaseReturn({
    required String operationId,
    required String originalPurchaseId,
    required List<PurchaseReturnLineInput> lines,
    required String reason,
    ReturnSettlement? settlement,
  }) => transaction(() async {
    final prior = await _priorOperation(operationId);
    if (prior != null) return prior;
    if (!await isOpen()) throw StateError('Complete opening setup first.');
    if (lines.isEmpty || reason.trim().isEmpty) {
      throw ArgumentError('Select items and enter a return reason.');
    }
    final original = await customSelect(
      'SELECT * FROM transactions WHERE id=?',
      variables: [Variable(originalPurchaseId)],
    ).getSingleOrNull();
    if (original == null) {
      throw StateError('Original purchase not found.');
    }
    if (original.read<String>('type') != 'PURCHASE') {
      throw StateError(
        'Purchase returns can only be posted against a purchase.',
      );
    }
    final reversed = await customSelect(
      'SELECT id FROM transactions WHERE reverses_id=?',
      variables: [Variable(originalPurchaseId)],
    ).get();
    if (reversed.isNotEmpty) {
      throw StateError('Cannot return a cancelled purchase.');
    }

    final origLines = await transactionLines(originalPurchaseId);
    final origById = {for (final l in origLines) l.read<String>('id'): l};
    final alreadyReturned = await returnedLineTotals(
      originalPurchaseId,
      returnType: 'PURCHASE_RETURN',
    );
    final purchasedImeiByLine = <String, Map<String, QueryRow>>{};
    for (final row in await transactionImeiUnits(
      originalPurchaseId,
      event: 'IN',
    )) {
      purchasedImeiByLine.putIfAbsent(
        row.read<String>('link_line_id'),
        () => {},
      )[row.read<String>('id')] = row;
    }

    final seen = <String>{};
    final allReturnedUnitIds = <String>{};
    final prepared =
        <
          ({
            String originalLineId,
            String productId,
            int quantity,
            int unitPrice,
            int refund,
            int removedCost,
            int nextQty,
            int nextValue,
            List<String> imeiUnitIds,
          })
        >[];
    var totalRefundBig = BigInt.zero;
    var totalVarianceBig = BigInt.zero;

    for (final line in lines) {
      if (line.quantity <= 0) {
        throw ArgumentError('Return quantity must be positive.');
      }
      if (!seen.add(line.originalLineId)) {
        throw ArgumentError('Duplicate return line.');
      }
      final orig = origById[line.originalLineId];
      if (orig == null) {
        throw ArgumentError('Line does not belong to this purchase.');
      }
      final productId = orig.read<String>('product_id');
      final origQty = orig.read<int>('quantity');
      final origUnitPrice = orig.read<int>('unit_price_paisa');
      final name = orig.read<String>('name');
      final mode = TrackingMode.fromSql(orig.read<String>('tracking_mode'));
      final remainingOnPurchase =
          origQty - (alreadyReturned[line.originalLineId]?.qty ?? 0);
      if (line.quantity > remainingOnPurchase) {
        throw StateError(
          'Only $remainingOnPurchase ${remainingOnPurchase == 1 ? 'piece' : 'pieces'} of $name remain returnable on this purchase.',
        );
      }
      final bal = await customSelect(
        'SELECT quantity, value_paisa FROM product_balances WHERE product_id=?',
        variables: [Variable(productId)],
      ).getSingleOrNull();
      final available = bal?.read<int>('quantity') ?? 0;
      final currentValue = bal?.read<int>('value_paisa') ?? 0;
      final refund = checked(
        BigInt.from(line.quantity) * BigInt.from(origUnitPrice),
      );
      final int removedCost;
      var lineUnitIds = const <String>[];

      if (mode == TrackingMode.quantity) {
        if (line.imeiUnitIds != null && line.imeiUnitIds!.isNotEmpty) {
          throw ArgumentError(
            'IMEI unit IDs are only allowed for IMEI-tracked products.',
          );
        }
        if (line.quantity > available) {
          throw StateError(
            'Only $available ${available == 1 ? 'piece' : 'pieces'} of $name currently in stock.',
          );
        }
        removedCost = stockCost(currentValue, available, line.quantity);
      } else {
        final unitIds = line.imeiUnitIds;
        if (unitIds == null || unitIds.length != line.quantity) {
          throw ArgumentError(
            'Select ${line.quantity} IMEI ${line.quantity == 1 ? 'unit' : 'units'} for $name.',
          );
        }
        final purchasedUnits =
            purchasedImeiByLine[line.originalLineId] ?? const {};
        final inStockFromPurchase = purchasedUnits.values
            .where(
              (u) =>
                  u.read<String>('status') == ImeiUnitStatus.inStock.sqlValue,
            )
            .length;
        var costBig = BigInt.zero;
        for (final unitId in unitIds) {
          if (!allReturnedUnitIds.add(unitId)) {
            throw ArgumentError('Each returned IMEI unit must be unique.');
          }
          final unit = purchasedUnits[unitId];
          if (unit == null) {
            throw ArgumentError(
              'Selected IMEI unit does not belong to this purchase.',
            );
          }
          if (unit.read<String>('status') != ImeiUnitStatus.inStock.sqlValue) {
            throw StateError(
              'Only $inStockFromPurchase ${inStockFromPurchase == 1 ? 'unit' : 'units'} of $name from this purchase currently in stock.',
            );
          }
          costBig += BigInt.from(unit.read<int>('cost_paisa'));
        }
        removedCost = checked(costBig);
        lineUnitIds = unitIds;
      }

      final nextQty = checked(
        BigInt.from(available) - BigInt.from(line.quantity),
      );
      final nextValue = checked(
        BigInt.from(currentValue) - BigInt.from(removedCost),
      );
      totalRefundBig += BigInt.from(refund);
      totalVarianceBig += BigInt.from(removedCost) - BigInt.from(refund);
      prepared.add((
        originalLineId: line.originalLineId,
        productId: productId,
        quantity: line.quantity,
        unitPrice: origUnitPrice,
        refund: refund,
        removedCost: removedCost,
        nextQty: nextQty,
        nextValue: nextValue,
        imeiUnitIds: lineUnitIds,
      ));
    }

    final totalRefund = checked(totalRefundBig);
    final totalVariance = checkedSigned(totalVarianceBig);
    final origAccountId = original.readNullable<String>('account_id');
    final int cashRefund;
    final int creditAdjustment;
    if (origAccountId == null) {
      if (settlement == ReturnSettlement.adjustAccount) {
        throw ArgumentError(
          'Account settlement is only available for account-linked purchases.',
        );
      }
      cashRefund = totalRefund;
      creditAdjustment = 0;
    } else {
      if (settlement == null) {
        throw ArgumentError(
          'Choose how to settle this account purchase return.',
        );
      }
      if (settlement == ReturnSettlement.adjustAccount) {
        cashRefund = 0;
        creditAdjustment = totalRefund;
      } else {
        cashRefund = totalRefund;
        creditAdjustment = 0;
      }
    }
    if (cashRefund > 0) {
      checked(BigInt.from(await cash()) + BigInt.from(cashRefund));
    }

    final txId = await _header(
      operationId,
      'PURCHASE_RETURN',
      totalRefund,
      reason,
      linkedTransactionId: originalPurchaseId,
      reason: reason.trim(),
      accountId: origAccountId,
      paidPaisa: cashRefund,
      contributions: {'cogs_paisa': totalVariance},
    );

    for (final item in prepared) {
      final lineId = const Uuid().v4();
      await customStatement(
        'INSERT INTO transaction_lines (id,transaction_id,product_id,quantity,unit_price_paisa,allocated_freight_paisa,revenue_paisa,cost_paisa,original_line_id,return_disposition) VALUES (?,?,?,?,?,0,0,?,?,NULL)',
        [
          lineId,
          txId,
          item.productId,
          item.quantity,
          item.unitPrice,
          item.removedCost,
          item.originalLineId,
        ],
      );
      await customStatement(
        'INSERT INTO stock_movements VALUES (?,?,?,?,?,?)',
        [
          const Uuid().v4(),
          txId,
          item.productId,
          lineId,
          -item.quantity,
          checkedSigned(-BigInt.from(item.removedCost)),
        ],
      );
      await customStatement(
        'UPDATE product_balances SET quantity=?,value_paisa=? WHERE product_id=?',
        [item.nextQty, item.nextValue, item.productId],
      );
      for (final unitId in item.imeiUnitIds) {
        await customStatement(
          "UPDATE imei_units SET status='RETURNED' WHERE id=?",
          [unitId],
        );
        await customStatement(
          'INSERT INTO transaction_imei_links (id,transaction_id,line_id,imei_unit_id,event) VALUES (?,?,?,?,?)',
          [const Uuid().v4(), txId, lineId, unitId, 'PURCHASE_RETURN'],
        );
      }
    }

    if (cashRefund != 0) {
      await customStatement('INSERT INTO cash_movements VALUES (?,?,?,?,?)', [
        const Uuid().v4(),
        txId,
        cashRefund,
        'PURCHASE_RETURN',
        reason.trim(),
      ]);
    }
    if (origAccountId != null && creditAdjustment != 0) {
      await customStatement(
        'INSERT INTO account_movements (id,transaction_id,account_id,signed_amount_paisa,category,reason) '
        'VALUES (?,?,?,?,?,?)',
        [
          const Uuid().v4(),
          txId,
          origAccountId,
          creditAdjustment,
          'PURCHASE_RETURN',
          reason.trim(),
        ],
      );
    }
    await verifyLedger();
    return txId;
  });

  /// Returns linked return headers for [originalId], newest first.
  Future<List<QueryRow>> linkedReturns(String originalId) => customSelect(
    'SELECT t.*, '
    'EXISTS(SELECT 1 FROM transactions r WHERE r.reverses_id=t.id) AS cancelled '
    'FROM transactions t '
    'WHERE t.linked_transaction_id=? '
    'ORDER BY t.sequence DESC',
    variables: [Variable(originalId)],
  ).get();

  /// Aggregates unreversed return quantities and costs per original line ID.
  Future<Map<String, ({int qty, int cost})>> returnedLineTotals(
    String originalId, {
    required String returnType,
  }) async {
    final rows = await customSelect(
      'SELECT rl.original_line_id, '
      'COALESCE(SUM(rl.quantity), 0) AS returned_qty, '
      'COALESCE(SUM(rl.cost_paisa), 0) AS returned_cost '
      'FROM transaction_lines rl '
      'JOIN transactions rt ON rt.id=rl.transaction_id '
      'WHERE rt.type=? '
      'AND rt.linked_transaction_id=? '
      'AND NOT EXISTS (SELECT 1 FROM transactions r WHERE r.reverses_id=rt.id) '
      'GROUP BY rl.original_line_id',
      variables: [Variable(returnType), Variable(originalId)],
    ).get();
    return {
      for (final row in rows)
        row.read<String>('original_line_id'): (
          qty: row.read<int>('returned_qty'),
          cost: row.read<int>('returned_cost'),
        ),
    };
  }

  /// Full header including reversal linkage and signed report contributions.
  Future<QueryRow> transactionHeader(String id) => customSelect(
    'SELECT * FROM transactions WHERE id=?',
    variables: [Variable(id)],
  ).getSingle();

  /// Cash effects retain their entered categories and reasons.
  Future<List<QueryRow>> cashDetails(String id) => customSelect(
    'SELECT * FROM cash_movements WHERE transaction_id=?',
    variables: [Variable(id)],
  ).get();

  /// Inclusive local-day filters preserve posting order, even for reversals.
  Future<List<QueryRow>> filteredHistory({
    String? from,
    String? to,
    String? type,
    String? product,
  }) => customSelect(
    'SELECT t.* FROM transactions t WHERE (? IS NULL OR local_day>=?) AND (? IS NULL OR local_day<=?) AND (? IS NULL OR type=?) AND (? IS NULL OR EXISTS (SELECT 1 FROM stock_movements m WHERE m.transaction_id=t.id AND m.product_id=?)) ORDER BY sequence DESC',
    variables: [
      Variable<String>(from),
      Variable<String>(from),
      Variable<String>(to),
      Variable<String>(to),
      Variable<String>(type),
      Variable<String>(type),
      Variable<String>(product),
      Variable<String>(product),
    ],
  ).get();

  /// Existing-stock contributions, including reversals on their posting date.
  Future<int> contributedStock({String? from, String? to}) async {
    final rows = await customSelect(
      'SELECT t.investment_paisa FROM transactions t '
      'WHERE t.investment_paisa != 0 '
      'AND (? IS NULL OR t.local_day>=?) AND (? IS NULL OR t.local_day<=?) '
      'AND EXISTS (SELECT 1 FROM transaction_lines l WHERE l.transaction_id=COALESCE(t.reverses_id,t.id))',
      variables: [
        Variable<String>(from),
        Variable<String>(from),
        Variable<String>(to),
        Variable<String>(to),
      ],
    ).get();
    return checkedSigned(
      rows.fold(
        BigInt.zero,
        (sum, row) => sum + BigInt.from(row.read<int>('investment_paisa')),
      ),
    );
  }

  /// Sums signed contributions; cancellation is reported on its own posting day.
  Future<LedgerReport> report({String? from, String? to}) async {
    final rows = await filteredHistory(from: from, to: to);
    final values = {for (final f in _contributions) f: BigInt.zero};
    var cashTotal = BigInt.zero;
    for (final r in rows) {
      for (final f in _contributions) {
        values[f] = values[f]! + BigInt.from(r.read<int>(f));
      }
    }
    final movements = await customSelect(
      'SELECT m.signed_amount_paisa FROM cash_movements m JOIN transactions t ON t.id=m.transaction_id WHERE (? IS NULL OR t.local_day>=?) AND (? IS NULL OR t.local_day<=?)',
      variables: [
        Variable<String>(from),
        Variable<String>(from),
        Variable<String>(to),
        Variable<String>(to),
      ],
    ).get();
    for (final m in movements) {
      cashTotal += BigInt.from(m.read<int>('signed_amount_paisa'));
    }
    return LedgerReport({
      for (final f in _contributions) f: checkedSigned(values[f]!),
    }, checkedSigned(cashTotal));
  }

  /// Checks nonnegative balances, cached stock, IMEI units and the business equation.
  Future<void> verifyLedger() async {
    final balance = await cash();
    final inventory = await stock();
    if (balance < 0 || inventory < 0) {
      throw StateError('Negative ledger balance.');
    }
    final mismatches = await customSelect(
      'SELECT p.id FROM products p LEFT JOIN product_balances b ON b.product_id=p.id LEFT JOIN (SELECT product_id,SUM(quantity_delta) q,SUM(value_delta_paisa) v FROM stock_movements GROUP BY product_id) m ON m.product_id=p.id WHERE COALESCE(b.quantity,0)!=COALESCE(m.q,0) OR COALESCE(b.value_paisa,0)!=COALESCE(m.v,0)',
    ).get();
    if (mismatches.isNotEmpty) {
      throw StateError('Stock ledger does not match saved balances.');
    }
    final imeiMismatches = await customSelect(
      "SELECT p.id FROM products p "
      "LEFT JOIN product_balances b ON b.product_id=p.id "
      "LEFT JOIN (SELECT product_id, COUNT(*) AS q, COALESCE(SUM(cost_paisa),0) AS v FROM imei_units WHERE status='IN_STOCK' GROUP BY product_id) u "
      "ON u.product_id=p.id "
      "WHERE p.tracking_mode='IMEI' "
      "AND (COALESCE(b.quantity,0)!=COALESCE(u.q,0) OR COALESCE(b.value_paisa,0)!=COALESCE(u.v,0))",
    ).get();
    if (imeiMismatches.isNotEmpty) {
      throw StateError('IMEI unit inventory does not match product balances.');
    }
    final strayImeiUnits = await customSelect(
      "SELECT u.id FROM imei_units u "
      "JOIN products p ON p.id=u.product_id "
      "WHERE p.tracking_mode!='IMEI' LIMIT 1",
    ).get();
    if (strayImeiUnits.isNotEmpty) {
      throw StateError('IMEI units found for non-IMEI product.');
    }
    final crossColumnCollision = await customSelect(
      "SELECT a.id FROM imei_units a "
      "JOIN imei_units b ON a.id != b.id "
      "WHERE a.status='IN_STOCK' AND b.status='IN_STOCK' "
      "AND (a.imei1 = b.imei2 OR (a.imei2 IS NOT NULL AND a.imei2 = b.imei1)) "
      "LIMIT 1",
    ).get();
    if (crossColumnCollision.isNotEmpty) {
      throw StateError('Active IMEI duplicate detected across SIM slots.');
    }
    final accountsNet = await netAccountBalance();
    final unbalancedAccountReversals = await customSelect(
      "SELECT r.id FROM transactions r "
      "JOIN account_movements m ON m.transaction_id IN (r.id, r.reverses_id) "
      "WHERE r.type='REVERSAL' "
      "GROUP BY r.id, m.account_id "
      "HAVING SUM(m.signed_amount_paisa) != 0 "
      "LIMIT 1",
    ).get();
    if (unbalancedAccountReversals.isNotEmpty) {
      throw StateError('Cancellation account movements do not match.');
    }
    final opening = (await customSelect(
      'SELECT opening_capital_paisa AS n FROM settings',
    ).getSingle()).read<int>('n');
    final totals = await report();
    final expected =
        BigInt.from(opening) +
        BigInt.from(totals.amounts['account_opening_paisa']!) +
        BigInt.from(totals.amounts['investment_paisa']!) -
        BigInt.from(totals.amounts['withdrawal_paisa']!) +
        BigInt.from(totals.profit);
    if (BigInt.from(balance) +
            BigInt.from(inventory) +
            BigInt.from(accountsNet) !=
        expected) {
      throw StateError('Ledger reconciliation failed.');
    }
  }
}
