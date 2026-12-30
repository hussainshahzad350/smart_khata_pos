part of 'shop_database.dart';

/// Result returned by [AccountCommands.postReceive] and [AccountCommands.postPay].
class SettlementResult {
  const SettlementResult({
    required this.transactionId,
    required this.previousBalancePaisa,
    required this.newBalancePaisa,
    required this.isAdvance,
    required this.crossedIntoAdvance,
    this.replayed = false,
  });

  final String transactionId;
  final int previousBalancePaisa;
  final int newBalancePaisa;

  /// True when a `RECEIVE` leaves a customer advance (`< 0`) or a `PAY` leaves
  /// a supplier advance (`> 0`).
  final bool isAdvance;

  /// True when this posting pushed the balance across zero into advance territory.
  final bool crossedIntoAdvance;

  /// True when an existing posting was returned for a retried `operationId`.
  final bool replayed;
}

/// Result returned by [AccountCommands.archiveAccount].
class AccountArchiveResult {
  const AccountArchiveResult({
    required this.balancePaisa,
    required this.hasBalanceWarning,
  });

  final int balancePaisa;
  final bool hasBalanceWarning;
}

/// Account metadata paired with its derived immutable ledger balance.
///
/// Sign convention: positive = Receivable ("You'll get" / they owe shop),
/// negative = Payable ("You'll give" / shop owes them).
class AccountSummary {
  const AccountSummary({
    required this.id,
    required this.name,
    required this.normalizedName,
    required this.phone,
    required this.note,
    required this.active,
    required this.balancePaisa,
    required this.createdAtUtc,
    required this.updatedAtUtc,
  });

  factory AccountSummary.fromRow(QueryRow row) => AccountSummary(
    id: row.read<String>('id'),
    name: row.read<String>('name'),
    normalizedName: row.read<String>('normalized_name'),
    phone: row.readNullable<String>('phone'),
    note: row.readNullable<String>('note'),
    active: row.read<int>('active') == 1,
    balancePaisa: row.read<int>('balance_paisa'),
    createdAtUtc: row.read<String>('created_at_utc'),
    updatedAtUtc: row.read<String>('updated_at_utc'),
  );

  final String id;
  final String name;
  final String normalizedName;
  final String? phone;
  final String? note;
  final bool active;
  final int balancePaisa;
  final String createdAtUtc;
  final String updatedAtUtc;
}

/// Shop-wide account summaries and Receivables / Payables totals.
class AccountsOverview {
  const AccountsOverview({
    required this.accounts,
    required this.totalReceivablesPaisa,
    required this.totalPayablesPaisa,
    required this.netBalancePaisa,
  });

  final List<AccountSummary> accounts;

  /// Sum of positive per-account balances ("You'll get").
  final int totalReceivablesPaisa;

  /// Absolute sum of negative per-account balances ("You'll give").
  final int totalPayablesPaisa;

  /// Signed net balance (`totalReceivablesPaisa - totalPayablesPaisa`).
  final int netBalancePaisa;
}

/// One ledger entry linked to an account, enriched with line items and IMEIs.
class AccountHistoryEntry {
  const AccountHistoryEntry({
    required this.id,
    required this.sequence,
    required this.type,
    required this.postedAtUtc,
    required this.localDay,
    required this.totalPaisa,
    required this.paidPaisa,
    required this.accountDeltaPaisa,
    required this.note,
    required this.invoiceReference,
    required this.reversesId,
    required this.linkedTransactionId,
    required this.cancelled,
    required this.lines,
    required this.imeiUnits,
  });

  final String id;
  final int sequence;
  final String type;
  final String postedAtUtc;
  final String localDay;
  final int totalPaisa;
  final int paidPaisa;

  /// Signed sum of `account_movements` for this account on this transaction.
  final int accountDeltaPaisa;

  final String? note;
  final String? invoiceReference;
  final String? reversesId;
  final String? linkedTransactionId;
  final bool cancelled;
  final List<QueryRow> lines;
  final List<QueryRow> imeiUnits;
}

/// Atomic account CRUD, opening balances, settlements, and read queries.
extension AccountCommands on ShopDatabase {
  String? _optionalText(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  /// Derives one account's current balance from immutable `account_movements`.
  /// Positive = Receivable (they owe shop); negative = Payable (shop owes them).
  Future<int> accountBalance(String accountId) async => (await customSelect(
    'SELECT COALESCE(SUM(signed_amount_paisa),0) AS total '
    'FROM account_movements WHERE account_id=?',
    variables: [Variable(accountId)],
  ).getSingle()).read<int>('total');

  /// Fetches immutable `account_movements` rows for [transactionId].
  Future<List<QueryRow>> accountDetails(String transactionId) => customSelect(
    'SELECT * FROM account_movements WHERE transaction_id=?',
    variables: [Variable(transactionId)],
  ).get();

  /// Creates a unified customer/supplier account with optional auditable opening balance.
  ///
  /// When [openingBalancePaisa] is non-zero (`> 0` receivable, `< 0` payable),
  /// an immutable `ACCOUNT_OPENING` transaction is posted with a matching
  /// `account_opening_paisa` equity offset and `account_movements` row.
  /// Profit and cash remain untouched.
  Future<String> createAccount({
    required String name,
    String? phone,
    String? note,
    int openingBalancePaisa = 0,
    String? operationId,
  }) => transaction(() async {
    _assertWritable();
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('Enter an account name.');
    }
    if (openingBalancePaisa != 0) {
      if (!await isOpen()) throw StateError('Complete opening setup first.');
      if (operationId != null) {
        final priorId = await _priorOperation(operationId);
        if (priorId != null) {
          final existing = await customSelect(
            'SELECT account_id FROM transactions WHERE id=?',
            variables: [Variable(priorId)],
          ).getSingleOrNull();
          final existingAccountId = existing?.readNullable<String>(
            'account_id',
          );
          if (existingAccountId != null) return existingAccountId;
          throw StateError('Operation ID is already used by another entry.');
        }
      }
      checked(BigInt.from(openingBalancePaisa).abs());
    }

    final id = const Uuid().v4();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final cleanPhone = _optionalText(phone);
    final cleanNote = _optionalText(note);

    await customStatement(
      'INSERT INTO accounts (id,name,normalized_name,phone,note,active,created_at_utc,updated_at_utc) '
      'VALUES (?,?,?,?,?,1,?,?)',
      [
        id,
        trimmedName,
        normalize(trimmedName),
        cleanPhone,
        cleanNote,
        nowIso,
        nowIso,
      ],
    );

    if (openingBalancePaisa != 0) {
      final absAmount = checked(BigInt.from(openingBalancePaisa).abs());
      final opId = (operationId == null || operationId.trim().isEmpty)
          ? const Uuid().v4()
          : operationId.trim();
      final txId = await _header(
        opId,
        'ACCOUNT_OPENING',
        absAmount,
        cleanNote ?? '',
        accountId: id,
        paidPaisa: 0,
        contributions: {'account_opening_paisa': openingBalancePaisa},
      );
      await customStatement(
        'INSERT INTO account_movements (id,transaction_id,account_id,signed_amount_paisa,category,reason) '
        'VALUES (?,?,?,?,?,?)',
        [
          const Uuid().v4(),
          txId,
          id,
          openingBalancePaisa,
          'ACCOUNT_OPENING',
          cleanNote,
        ],
      );
      await verifyLedger();
    }
    return id;
  });

  /// Updates account contact metadata without altering ledger history or balance.
  Future<void> updateAccount({
    required String id,
    required String name,
    String? phone,
    String? note,
  }) => transaction(() async {
    _assertWritable();
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('Enter an account name.');
    }
    final found = await customSelect(
      'SELECT id FROM accounts WHERE id=?',
      variables: [Variable(id)],
    ).getSingleOrNull();
    if (found == null) throw StateError('Account no longer exists.');
    await customStatement(
      'UPDATE accounts SET name=?,normalized_name=?,phone=?,note=?,updated_at_utc=? WHERE id=?',
      [
        trimmedName,
        normalize(trimmedName),
        _optionalText(phone),
        _optionalText(note),
        DateTime.now().toUtc().toIso8601String(),
        id,
      ],
    );
  });

  /// Archives an account (hides it from pickers while preserving history & balance).
  ///
  /// Allowed even with a non-zero balance per `docs/specs/v3_accounts_udhaar.md`;
  /// callers inspect [AccountArchiveResult.hasBalanceWarning] to surface a warning.
  Future<AccountArchiveResult> archiveAccount(String id) =>
      transaction(() async {
        _assertWritable();
        final found = await customSelect(
          'SELECT id FROM accounts WHERE id=?',
          variables: [Variable(id)],
        ).getSingleOrNull();
        if (found == null) throw StateError('Account no longer exists.');
        final balance = await accountBalance(id);
        await customStatement(
          'UPDATE accounts SET active=0,updated_at_utc=? WHERE id=?',
          [DateTime.now().toUtc().toIso8601String(), id],
        );
        return AccountArchiveResult(
          balancePaisa: balance,
          hasBalanceWarning: balance != 0,
        );
      });

  /// Restores an archived account so it appears in pickers again.
  Future<void> unarchiveAccount(String id) => transaction(() async {
    _assertWritable();
    final found = await customSelect(
      'SELECT id FROM accounts WHERE id=?',
      variables: [Variable(id)],
    ).getSingleOrNull();
    if (found == null) throw StateError('Account no longer exists.');
    await customStatement(
      'UPDATE accounts SET active=1,updated_at_utc=? WHERE id=?',
      [DateTime.now().toUtc().toIso8601String(), id],
    );
  });

  /// Returns one account with its derived balance, or null if not found.
  Future<AccountSummary?> getAccount(String id) async {
    final row = await customSelect(
      'SELECT a.*, COALESCE(m.bal, 0) AS balance_paisa '
      'FROM accounts a '
      'LEFT JOIN ('
      '  SELECT account_id, SUM(signed_amount_paisa) AS bal '
      '  FROM account_movements GROUP BY account_id'
      ') m ON m.account_id = a.id '
      'WHERE a.id=?',
      variables: [Variable(id)],
    ).getSingleOrNull();
    return row == null ? null : AccountSummary.fromRow(row);
  }

  /// Lists accounts with derived balances, optionally including archived rows
  /// and filtering by normalized name or phone substring.
  Future<List<AccountSummary>> listAccounts({
    bool includeArchived = false,
    String query = '',
  }) async {
    final trimmed = query.trim();
    final normalizedQuery = trimmed.isEmpty ? null : '%${normalize(trimmed)}%';
    final phoneQuery = trimmed.isEmpty ? null : '%$trimmed%';
    final rows = await customSelect(
      'SELECT a.*, COALESCE(m.bal, 0) AS balance_paisa '
      'FROM accounts a '
      'LEFT JOIN ('
      '  SELECT account_id, SUM(signed_amount_paisa) AS bal '
      '  FROM account_movements GROUP BY account_id'
      ') m ON m.account_id = a.id '
      'WHERE (? = 1 OR a.active = 1) '
      'AND (? IS NULL OR a.normalized_name LIKE ? OR (a.phone IS NOT NULL AND a.phone LIKE ?)) '
      'ORDER BY a.normalized_name ASC, a.created_at_utc ASC',
      variables: [
        Variable.withInt(includeArchived ? 1 : 0),
        Variable<String>(normalizedQuery),
        Variable<String>(normalizedQuery),
        Variable<String>(phoneQuery),
      ],
    ).get();
    return [for (final r in rows) AccountSummary.fromRow(r)];
  }

  /// Returns accounts alongside shop-wide Receivables ("You'll get"),
  /// Payables ("You'll give"), and net balance totals.
  Future<AccountsOverview> accountsOverview({
    bool includeArchived = false,
  }) async {
    final list = await listAccounts(includeArchived: includeArchived);
    // Always compute global totals across all accounts so archiving an account
    // with an open balance never hides receivables/payables from the shop.
    final allRows = includeArchived
        ? list
        : await listAccounts(includeArchived: true);
    var receivables = BigInt.zero;
    var payables = BigInt.zero;
    for (final a in allRows) {
      if (a.balancePaisa > 0) {
        receivables += BigInt.from(a.balancePaisa);
      } else if (a.balancePaisa < 0) {
        payables += BigInt.from(a.balancePaisa).abs();
      }
    }
    return AccountsOverview(
      accounts: list,
      totalReceivablesPaisa: checked(receivables),
      totalPayablesPaisa: checked(payables),
      netBalancePaisa: checkedSigned(receivables - payables),
    );
  }

  /// Paginated ledger history for [accountId], newest first, enriched with
  /// invoice lines and IMEI audit links.
  Future<List<AccountHistoryEntry>> accountHistory(
    String accountId, {
    int limit = 50,
    int offset = 0,
  }) async {
    if (limit <= 0 || offset < 0) {
      throw ArgumentError('Use positive limit and nonnegative offset.');
    }
    final headers = await customSelect(
      'SELECT t.*, '
      'COALESCE(('
      '  SELECT SUM(m.signed_amount_paisa) FROM account_movements m '
      '  WHERE m.transaction_id = t.id AND m.account_id = ?'
      '), 0) AS account_delta_paisa, '
      'EXISTS(SELECT 1 FROM transactions r WHERE r.reverses_id = t.id) AS cancelled '
      'FROM transactions t '
      'WHERE t.account_id = ? '
      'OR EXISTS ('
      '  SELECT 1 FROM account_movements m '
      '  WHERE m.transaction_id = t.id AND m.account_id = ?'
      ') '
      'ORDER BY t.sequence DESC '
      'LIMIT ? OFFSET ?',
      variables: [
        Variable(accountId),
        Variable(accountId),
        Variable(accountId),
        Variable.withInt(limit),
        Variable.withInt(offset),
      ],
    ).get();
    if (headers.isEmpty) return const [];

    final txIds = [for (final h in headers) h.read<String>('id')];
    final linesByTx = <String, List<QueryRow>>{};
    final imeisByTx = <String, List<QueryRow>>{};
    const chunkSize = 400;
    for (var start = 0; start < txIds.length; start += chunkSize) {
      final end = start + chunkSize > txIds.length
          ? txIds.length
          : start + chunkSize;
      final chunk = txIds.sublist(start, end);
      final placeholders = List.filled(chunk.length, '?').join(',');
      final lineRows = await customSelect(
        'SELECT l.*, p.name, p.tracking_mode '
        'FROM transaction_lines l '
        'JOIN products p ON p.id = l.product_id '
        'WHERE l.transaction_id IN ($placeholders) '
        'ORDER BY l.rowid ASC',
        variables: chunk.map(Variable.new).toList(),
      ).get();
      for (final r in lineRows) {
        linesByTx
            .putIfAbsent(r.read<String>('transaction_id'), () => [])
            .add(r);
      }
      final imeiRows = await customSelect(
        'SELECT u.*, p.name AS product_name, p.default_sale_price_paisa, '
        'l.transaction_id AS link_tx_id, l.line_id AS link_line_id, l.event AS link_event '
        'FROM transaction_imei_links l '
        'JOIN imei_units u ON u.id = l.imei_unit_id '
        'JOIN products p ON p.id = u.product_id '
        'WHERE l.transaction_id IN ($placeholders) '
        'ORDER BY l.rowid ASC',
        variables: chunk.map(Variable.new).toList(),
      ).get();
      for (final r in imeiRows) {
        imeisByTx.putIfAbsent(r.read<String>('link_tx_id'), () => []).add(r);
      }
    }

    return [
      for (final h in headers)
        AccountHistoryEntry(
          id: h.read<String>('id'),
          sequence: h.read<int>('sequence'),
          type: h.read<String>('type'),
          postedAtUtc: h.read<String>('posted_at_utc'),
          localDay: h.read<String>('local_day'),
          totalPaisa: h.read<int>('total_paisa'),
          paidPaisa: h.read<int>('paid_paisa'),
          accountDeltaPaisa: h.read<int>('account_delta_paisa'),
          note: h.readNullable<String>('note'),
          invoiceReference: h.readNullable<String>('invoice_reference'),
          reversesId: h.readNullable<String>('reverses_id'),
          linkedTransactionId: h.readNullable<String>('linked_transaction_id'),
          cancelled: h.read<int>('cancelled') == 1,
          lines: linesByTx[h.read<String>('id')] ?? const [],
          imeiUnits: imeisByTx[h.read<String>('id')] ?? const [],
        ),
    ];
  }

  Future<SettlementResult> _postSettlement({
    required String operationId,
    required String type,
    required String accountId,
    required int amountPaisa,
    required String note,
  }) => transaction(() async {
    final isReceive = type == 'RECEIVE';
    final priorId = await _priorOperation(operationId);
    if (priorId != null) {
      final currentBal = await accountBalance(accountId);
      final isAdv = isReceive ? currentBal < 0 : currentBal > 0;
      return SettlementResult(
        transactionId: priorId,
        previousBalancePaisa: currentBal,
        newBalancePaisa: currentBal,
        isAdvance: isAdv,
        crossedIntoAdvance: false,
        replayed: true,
      );
    }
    if (!await isOpen()) throw StateError('Complete opening setup first.');
    if (amountPaisa <= 0) {
      throw ArgumentError('Enter a positive payment amount.');
    }
    final acct = await customSelect(
      'SELECT id, active FROM accounts WHERE id=?',
      variables: [Variable(accountId)],
    ).getSingleOrNull();
    if (acct == null || acct.read<int>('active') != 1) {
      throw StateError('Select an active account.');
    }

    final drawerCash = await cash();
    if (isReceive) {
      checked(BigInt.from(drawerCash) + BigInt.from(amountPaisa));
    } else if (amountPaisa > drawerCash) {
      throw StateError('Not enough cash. Available ${money(drawerCash)}.');
    }

    final previousBalance = await accountBalance(accountId);
    final accountDelta = isReceive ? -amountPaisa : amountPaisa;
    final newBalance = checkedSigned(
      BigInt.from(previousBalance) + BigInt.from(accountDelta),
    );
    final cleanNote = note.trim();

    final txId = await _header(
      operationId,
      type,
      amountPaisa,
      cleanNote,
      accountId: accountId,
      paidPaisa: 0,
    );
    await customStatement('INSERT INTO cash_movements VALUES (?,?,?,?,?)', [
      const Uuid().v4(),
      txId,
      isReceive ? amountPaisa : -amountPaisa,
      type,
      cleanNote.isEmpty ? null : cleanNote,
    ]);
    await customStatement(
      'INSERT INTO account_movements (id,transaction_id,account_id,signed_amount_paisa,category,reason) '
      'VALUES (?,?,?,?,?,?)',
      [
        const Uuid().v4(),
        txId,
        accountId,
        accountDelta,
        type,
        cleanNote.isEmpty ? null : cleanNote,
      ],
    );
    await verifyLedger();

    return SettlementResult(
      transactionId: txId,
      previousBalancePaisa: previousBalance,
      newBalancePaisa: newBalance,
      isAdvance: isReceive ? newBalance < 0 : newBalance > 0,
      crossedIntoAdvance: isReceive
          ? (previousBalance >= 0 && newBalance < 0)
          : (previousBalance <= 0 && newBalance > 0),
    );
  });

  /// Records cash received from an account without affecting Profit.
  ///
  /// Does not cap overpayment: paying beyond the receivable creates a negative
  /// balance (customer advance credit) flagged via [SettlementResult.isAdvance]
  /// and [SettlementResult.crossedIntoAdvance].
  Future<SettlementResult> postReceive({
    required String operationId,
    required String accountId,
    required int amountPaisa,
    String note = '',
  }) => _postSettlement(
    operationId: operationId,
    type: 'RECEIVE',
    accountId: accountId,
    amountPaisa: amountPaisa,
    note: note,
  );

  /// Records cash paid to an account without affecting Profit.
  ///
  /// Enforces drawer cash availability before posting.
  Future<SettlementResult> postPay({
    required String operationId,
    required String accountId,
    required int amountPaisa,
    String note = '',
  }) => _postSettlement(
    operationId: operationId,
    type: 'PAY',
    accountId: accountId,
    amountPaisa: amountPaisa,
    note: note,
  );
}
