import 'package:flutter/material.dart';

import '../core/contact_and_whatsapp.dart';
import '../core/display_dates.dart';
import '../core/finance.dart';
import '../core/phone.dart';
import '../data/shop_database.dart';
import 'add_account_sheet.dart';
import 'design.dart';
import 'ledger_events.dart';
import 'receive_pay_sheet.dart';
import 'redesign_widgets.dart' show LoadingSkeleton;
import 'statement_card.dart';
import 'transaction_detail.dart';

class AccountDetailPage extends StatefulWidget {
  const AccountDetailPage({
    super.key,
    required this.db,
    required this.accountId,
    this.shopName = 'Smart Khata',
    this.contactPicker = const ContactPickerService(),
    this.whatsAppLauncher = const WhatsAppLauncher(),
  });

  final ShopDatabase db;
  final String accountId;
  final String shopName;
  final ContactPickerService contactPicker;
  final WhatsAppLauncher whatsAppLauncher;

  @override
  State<AccountDetailPage> createState() => _AccountDetailPageState();
}

class _AccountDetailPageState extends State<AccountDetailPage> {
  AccountSummary? _account;
  List<AccountHistoryEntry> _history = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    ledgerRevision.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    ledgerRevision.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final account = await widget.db.getAccount(widget.accountId);
      final history = account == null
          ? const <AccountHistoryEntry>[]
          : await widget.db.accountHistory(widget.accountId, limit: 100);
      if (!mounted) return;
      setState(() {
        _account = account;
        _history = history;
        _loading = false;
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load account details.';
      });
    }
  }

  Future<void> _openWhatsAppReminder(
    AccountSummary account,
    String normalizedDigits,
  ) async {
    final bal = account.balancePaisa;
    final message = bal > 0
        ? 'Assalam-o-Alaikum ${account.name}, your current balance at ${widget.shopName} is ${money(bal)}. Thank you.'
        : bal < 0
        ? 'Assalam-o-Alaikum ${account.name}, our current payable balance with ${widget.shopName} is ${money(-bal)}. Thank you.'
        : 'Assalam-o-Alaikum ${account.name}, your account balance at ${widget.shopName} is settled (PKR 0). Thank you.';
    final ok = await widget.whatsAppLauncher.openWhatsAppChat(
      normalizedDigits,
      message,
    );
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('WhatsApp is not available on this device.'),
        ),
      );
    }
  }

  Future<void> _edit(AccountSummary account) async {
    await showAddEditAccountSheet(
      context,
      db: widget.db,
      existing: account,
      contactPicker: widget.contactPicker,
    );
    await _load();
  }

  Future<void> _toggleArchive(AccountSummary account) async {
    if (_busy) return;
    if (account.active && account.balancePaisa != 0) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Archive account with balance?'),
          content: Text(
            '${account.name} still has an open balance of ${money(account.balancePaisa.abs())}. It will be hidden from pickers, and its ledger balance will be preserved.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Keep active'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Archive'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    setState(() => _busy = true);
    try {
      if (account.active) {
        final result = await widget.db.archiveAccount(account.id);
        notifyLedgerChanged();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result.hasBalanceWarning
                  ? 'Archived with open balance of ${money(result.balancePaisa.abs())}.'
                  : 'Account archived.',
            ),
          ),
        );
      } else {
        await widget.db.unarchiveAccount(account.id);
        notifyLedgerChanged();
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Account restored.')));
      }
      await _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _entryTitle(AccountHistoryEntry entry) => switch (entry.type) {
    'ACCOUNT_OPENING' => 'Opening balance',
    'RECEIVE' => 'Received payment',
    'PAY' => 'Paid cash',
    'SALE' => 'Sale',
    'PURCHASE' => 'Purchase',
    'SALE_RETURN' => 'Sale return',
    'PURCHASE_RETURN' => 'Purchase return',
    'REVERSAL' => 'Cancelled entry',
    _ => entry.type,
  };

  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    final account = _account;
    final normalizedPhone = account == null
        ? null
        : normalizePhoneForWhatsApp(account.phone);
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    return KhataScaffold(
      title: account?.name ?? 'Account',
      actions: [
        if (account != null)
          PopupMenuButton<String>(
            enabled: !_busy,
            onSelected: (value) {
              if (value == 'edit') _edit(account);
              if (value == 'archive') _toggleArchive(account);
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'edit', child: Text('Edit account')),
              PopupMenuItem(
                value: 'archive',
                child: Text(account.active ? 'Archive' : 'Unarchive'),
              ),
            ],
          ),
      ],
      body: _loading
          ? const LoadingSkeleton()
          : _error != null || account == null
          ? EmptyMessage(
              title: _error ?? 'Account not found',
              message: '',
              action: TextButton(onPressed: _load, child: const Text('Retry')),
            )
          : ListView(
              padding: const EdgeInsets.all(AppTokens.gap),
              children: [
                if (!account.active) ...[
                  const InfoBanner(
                    'Archived account. Unarchive to use it in new sales or purchases.',
                    warning: true,
                  ),
                  const SizedBox(height: AppTokens.compactGap),
                ],
                _AccountHeroCard(account: account),
                const SizedBox(height: AppTokens.compactGap),
                if (account.phone != null && account.phone!.isNotEmpty) ...[
                  Text(
                    account.phone!,
                    style: Theme.of(
                      context,
                    ).textTheme.bodyMedium?.copyWith(color: p.grey),
                  ),
                  const SizedBox(height: 4),
                ],
                if (account.note != null && account.note!.isNotEmpty) ...[
                  Text(
                    account.note!,
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: p.grey),
                  ),
                  const SizedBox(height: AppTokens.compactGap),
                ],
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: AppTokens.touch,
                        child: FilledButton.icon(
                          onPressed: !account.active
                              ? null
                              : () async {
                                  await showReceivePaySheet(
                                    context,
                                    db: widget.db,
                                    receive: true,
                                    account: account,
                                  );
                                  await _load();
                                },
                          style: FilledButton.styleFrom(
                            backgroundColor: p.green,
                            foregroundColor: VisualTokens.onHero,
                          ),
                          icon: const Icon(Icons.south_west_rounded, size: 18),
                          label: const Text('Receive'),
                        ),
                      ),
                    ),
                    const SizedBox(width: AppTokens.compactGap),
                    Expanded(
                      child: SizedBox(
                        height: AppTokens.touch,
                        child: OutlinedButton.icon(
                          onPressed: !account.active
                              ? null
                              : () async {
                                  await showReceivePaySheet(
                                    context,
                                    db: widget.db,
                                    receive: false,
                                    account: account,
                                  );
                                  await _load();
                                },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: p.error,
                            side: BorderSide(color: p.error),
                          ),
                          icon: const Icon(Icons.north_east_rounded, size: 18),
                          label: const Text('Pay'),
                        ),
                      ),
                    ),
                  ],
                ),
                if (normalizedPhone != null) ...[
                  const SizedBox(height: AppTokens.innerGap),
                  SizedBox(
                    height: AppTokens.touch,
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          _openWhatsAppReminder(account, normalizedPhone),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.violet,
                        side: BorderSide(color: p.border),
                      ),
                      icon: const Icon(Icons.chat_outlined, size: 18),
                      label: const Text('WhatsApp reminder'),
                    ),
                  ),
                ],
                const SizedBox(height: AppTokens.innerGap),
                SizedBox(
                  height: AppTokens.touch,
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => StatementPreviewScreen(
                          data: StatementData.fromAccount(
                            shopName: widget.shopName,
                            account: account,
                            history: _history,
                          ),
                        ),
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: p.violet,
                      side: BorderSide(color: p.border),
                    ),
                    icon: const Icon(Icons.image_outlined, size: 18),
                    label: const Text('Share statement'),
                  ),
                ),
                const SizedBox(height: AppTokens.sectionGap),
                Text(
                  'History',
                  style: VisualTokens.sectionTitle.copyWith(color: p.ink),
                ),
                const SizedBox(height: AppTokens.innerGap),
                if (_history.isEmpty)
                  Text(
                    'No entries for this account yet.',
                    style: Theme.of(
                      context,
                    ).textTheme.bodyMedium?.copyWith(color: p.grey),
                  )
                else
                  SurfaceCard(
                    padding: EdgeInsetsDirectional.zero,
                    child: Column(
                      children: [
                        for (var i = 0; i < _history.length; i++) ...[
                          if (i > 0) const Divider(height: 1),
                          _AccountHistoryRow(
                            entry: _history[i],
                            title: _entryTitle(_history[i]),
                            isRtl: isRtl,
                            onTap: () => Navigator.push<void>(
                              context,
                              MaterialPageRoute(
                                builder: (_) => TransactionDetailScreen(
                                  db: widget.db,
                                  id: _history[i].id,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

class _AccountHeroCard extends StatelessWidget {
  const _AccountHeroCard({required this.account});
  final AccountSummary account;

  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    final bal = account.balancePaisa;
    final label = bal > 0
        ? "You'll get"
        : bal < 0
        ? "You'll give"
        : 'Settled';
    final bg = bal > 0
        ? p.greenTint
        : bal < 0
        ? p.errorTint
        : p.info;
    final fg = bal > 0
        ? p.green
        : bal < 0
        ? p.error
        : p.ink;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppTokens.radius),
        border: Border.all(color: p.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.gap),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label.toUpperCase(),
              style: VisualTokens.micro.copyWith(color: fg),
            ),
            const SizedBox(height: 4),
            AmountText(
              bal.abs(),
              numberStyle: VisualTokens.numLarge,
              color: fg,
              textAlign: TextAlign.start,
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountHistoryRow extends StatelessWidget {
  const _AccountHistoryRow({
    required this.entry,
    required this.title,
    required this.isRtl,
    required this.onTap,
  });

  final AccountHistoryEntry entry;
  final String title;
  final bool isRtl;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    final itemsSummary = entry.lines.isEmpty
        ? null
        : entry.lines
              .map(
                (l) => '${l.read<int>('quantity')}× ${l.read<String>('name')}',
              )
              .join(', ');
    final imeiSummary = entry.imeiUnits.isEmpty
        ? null
        : 'IMEI: ${entry.imeiUnits.first.read<String>('imei1')}'
              '${entry.imeiUnits.length > 1 ? ' +${entry.imeiUnits.length - 1}' : ''}';
    final subtitleParts = [
      readableDate(entry.localDay),
      if (itemsSummary != null) itemsSummary,
      if (imeiSummary != null) imeiSummary,
      if (entry.cancelled) 'Cancelled',
    ];
    final delta = entry.accountDeltaPaisa;
    final displayAmount = delta != 0 ? delta : entry.totalPaisa;
    final color = entry.cancelled
        ? p.grey
        : delta > 0
        ? p.green
        : delta < 0
        ? p.error
        : p.ink;

    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppTokens.touch),
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(
            horizontal: AppTokens.gap,
            vertical: 10,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: VisualTokens.title15.copyWith(
                        color: entry.cancelled ? p.grey : p.ink,
                        decoration: entry.cancelled
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitleParts.join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(color: p.grey),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppTokens.innerGap),
              AmountText(
                displayAmount,
                numberStyle: VisualTokens.numRow,
                signed: delta != 0,
                color: color,
                decoration: entry.cancelled ? TextDecoration.lineThrough : null,
                rowCurrency: true,
              ),
              const SizedBox(width: 4),
              Icon(
                isRtl ? Icons.chevron_left : Icons.chevron_right,
                size: 18,
                color: p.grey,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
