import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../core/finance.dart';
import '../data/shop_database.dart';
import 'design.dart';
import 'ledger_events.dart';

/// Opens the shared `Receive` / `Pay` settlement sheet.
///
/// When [account] is provided (Account Detail), it is pre-selected.
/// When [account] is null (Home quick button), the user chooses an active account.
Future<SettlementResult?> showReceivePaySheet(
  BuildContext context, {
  required ShopDatabase db,
  required bool receive,
  AccountSummary? account,
}) => showModalBottomSheet<SettlementResult>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: context.khata.surface,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
  ),
  builder: (_) => _ReceivePaySheet(db: db, receive: receive, account: account),
);

class _ReceivePaySheet extends StatefulWidget {
  const _ReceivePaySheet({
    required this.db,
    required this.receive,
    this.account,
  });

  final ShopDatabase db;
  final bool receive;
  final AccountSummary? account;

  @override
  State<_ReceivePaySheet> createState() => _ReceivePaySheetState();
}

class _ReceivePaySheetState extends State<_ReceivePaySheet> {
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();
  final _operationId = const Uuid().v4();

  AccountSummary? _selectedAccount;
  List<AccountSummary> _accounts = const [];
  int _drawerCash = 0;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selectedAccount = widget.account;
    _amountController.addListener(() => setState(() {}));
    _load();
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final cash = await widget.db.cash();
      final accounts = widget.account == null
          ? await widget.db.listAccounts()
          : [widget.account!];
      if (!mounted) return;
      setState(() {
        _drawerCash = cash;
        _accounts = accounts;
        if (_selectedAccount == null && accounts.isNotEmpty) {
          _selectedAccount = accounts.first;
        }
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load accounts. Try again.';
      });
    }
  }

  int? _parsedAmountPaisa() {
    final text = _amountController.text.trim();
    if (text.isEmpty) return null;
    try {
      final value = parseMoney(text);
      return value > 0 ? value : null;
    } on FormatException {
      return null;
    }
  }

  String _balanceLabel(int balance) {
    if (balance > 0) return "You'll get ${money(balance)}";
    if (balance < 0) return "You'll give ${money(-balance)}";
    return 'Settled';
  }

  Future<void> _submit() async {
    if (_saving) return;
    final account = _selectedAccount;
    if (account == null) {
      setState(() => _error = 'Select an account first.');
      return;
    }
    final amount = _parsedAmountPaisa();
    if (amount == null || amount <= 0) {
      setState(() => _error = 'Enter a positive amount in PKR.');
      return;
    }
    if (!widget.receive && amount > _drawerCash) {
      setState(
        () => _error = 'Not enough cash. Available ${money(_drawerCash)}',
      );
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final result = widget.receive
          ? await widget.db.postReceive(
              operationId: _operationId,
              accountId: account.id,
              amountPaisa: amount,
              note: _noteController.text,
            )
          : await widget.db.postPay(
              operationId: _operationId,
              accountId: account.id,
              amountPaisa: amount,
              note: _noteController.text,
            );
      notifyLedgerChanged();
      if (mounted) Navigator.pop(context, result);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final amount = _parsedAmountPaisa();
    final currentBal = _selectedAccount?.balancePaisa ?? 0;
    final projectedBal = amount == null
        ? null
        : widget.receive
        ? currentBal - amount
        : currentBal + amount;
    final showOverpayWarning =
        widget.receive &&
        _selectedAccount != null &&
        projectedBal != null &&
        projectedBal < 0;
    final advanceAmount = showOverpayWarning ? -projectedBal : 0;
    final showCashError =
        !widget.receive && amount != null && amount > _drawerCash;

    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        AppTokens.gap,
        AppTokens.gap,
        AppTokens.gap,
        bottomInset + AppTokens.gap,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.receive ? 'Receive payment' : 'Pay account',
                    style: VisualTokens.sectionTitle.copyWith(color: p.ink),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  constraints: const BoxConstraints.tightFor(
                    width: AppTokens.touch,
                    height: AppTokens.touch,
                  ),
                  onPressed: _saving ? null : () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: AppTokens.sectionGap),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_accounts.isEmpty)
              const InfoBanner(
                'Add an account first under More -> Accounts.',
                warning: true,
              )
            else ...[
              const SizedBox(height: AppTokens.innerGap),
              if (widget.account == null)
                DropdownButtonFormField<String>(
                  initialValue: _selectedAccount?.id,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Account',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final a in _accounts)
                      DropdownMenuItem(
                        value: a.id,
                        child: Text(
                          '${a.name} · ${_balanceLabel(a.balancePaisa)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: _saving
                      ? null
                      : (id) {
                          setState(() {
                            _selectedAccount = _accounts.firstWhere(
                              (a) => a.id == id,
                            );
                            _error = null;
                          });
                        },
                )
              else
                Text(
                  widget.account!.name,
                  style: VisualTokens.title15.copyWith(color: p.ink),
                ),
              const SizedBox(height: AppTokens.compactGap),
              Text(
                'Current balance: ${_balanceLabel(currentBal)}',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: p.grey),
              ),
              if (!widget.receive) ...[
                const SizedBox(height: 2),
                Text(
                  'Drawer cash: ${money(_drawerCash)}',
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: p.grey),
                ),
              ],
              const SizedBox(height: AppTokens.compactGap),
              TextField(
                controller: _amountController,
                enabled: !_saving,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Amount *',
                  prefixText: 'PKR ',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: AppTokens.compactGap),
              TextField(
                controller: _noteController,
                enabled: !_saving,
                minLines: 1,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Note (optional)',
                  border: OutlineInputBorder(),
                ),
              ),
              if (projectedBal != null) ...[
                const SizedBox(height: AppTokens.compactGap),
                SurfaceCard(
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'New balance',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      Flexible(
                        child: Text(
                          projectedBal > 0
                              ? "You'll get ${money(projectedBal)}"
                              : projectedBal < 0
                              ? widget.receive
                                    ? 'Advance ${money(-projectedBal)}'
                                    : "You'll give ${money(-projectedBal)}"
                              : 'Settled',
                          textAlign: TextAlign.end,
                          style: VisualTokens.numRow.copyWith(
                            color: projectedBal > 0
                                ? p.green
                                : projectedBal < 0
                                ? (widget.receive ? p.amber : p.error)
                                : p.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (showOverpayWarning) ...[
                const SizedBox(height: AppTokens.compactGap),
                InfoBanner(
                  '${money(advanceAmount)} will be saved as customer advance.',
                  warning: true,
                ),
              ],
              if (showCashError) ...[
                const SizedBox(height: AppTokens.compactGap),
                InfoBanner(
                  'Not enough cash. Available ${money(_drawerCash)}',
                  error: true,
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: AppTokens.compactGap),
                InfoBanner(_error!, error: true),
              ],
              const SizedBox(height: AppTokens.gap),
              SizedBox(
                height: AppTokens.touch,
                child: FilledButton(
                  onPressed: _saving || showCashError ? null : _submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: widget.receive ? p.green : p.primaryButton,
                    foregroundColor: VisualTokens.onHero,
                    textStyle: VisualTokens.actionText,
                  ),
                  child: Text(
                    widget.receive ? 'Confirm receive' : 'Confirm pay',
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
