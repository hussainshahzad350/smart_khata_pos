import 'package:flutter/material.dart';

import '../core/contact_and_whatsapp.dart';
import '../core/finance.dart';
import '../data/shop_database.dart';
import 'account_detail_page.dart';
import 'add_account_sheet.dart';
import 'design.dart';
import 'ledger_events.dart';
import 'redesign_widgets.dart' show LoadingSkeleton;

enum AccountFilter { all, receivables, payables, archived }

class AccountsPage extends StatefulWidget {
  const AccountsPage({
    super.key,
    required this.db,
    this.shopName = 'Smart Khata',
    this.initialFilter = AccountFilter.all,
    this.contactPicker = const ContactPickerService(),
    this.whatsAppLauncher = const WhatsAppLauncher(),
  });

  final ShopDatabase db;
  final String shopName;
  final AccountFilter initialFilter;
  final ContactPickerService contactPicker;
  final WhatsAppLauncher whatsAppLauncher;

  @override
  State<AccountsPage> createState() => _AccountsPageState();
}

class _AccountsPageState extends State<AccountsPage> {
  final _searchController = TextEditingController();
  late AccountFilter _filter = widget.initialFilter;
  AccountsOverview? _overview;
  bool _loading = true;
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
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final overview = await widget.db.accountsOverview(includeArchived: true);
      if (!mounted) return;
      setState(() {
        _overview = overview;
        _loading = false;
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load accounts.';
      });
    }
  }

  List<AccountSummary> _filtered(AccountsOverview overview) {
    final query = _searchController.text.trim().toLowerCase();
    return overview.accounts.where((a) {
      final matchesTab = switch (_filter) {
        AccountFilter.all => a.active,
        AccountFilter.receivables => a.active && a.balancePaisa > 0,
        AccountFilter.payables => a.active && a.balancePaisa < 0,
        AccountFilter.archived => !a.active,
      };
      if (!matchesTab) return false;
      if (query.isEmpty) return true;
      return a.normalizedName.contains(query) ||
          (a.phone?.toLowerCase().contains(query) ?? false);
    }).toList();
  }

  Future<void> _addAccount() async {
    final id = await showAddEditAccountSheet(
      context,
      db: widget.db,
      contactPicker: widget.contactPicker,
    );
    if (id != null && mounted) {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    final overview = _overview;
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    return KhataScaffold(
      title: 'Accounts',
      footer: SizedBox(
        width: double.infinity,
        height: AppTokens.touch,
        child: FilledButton.icon(
          onPressed: _addAccount,
          style: FilledButton.styleFrom(
            backgroundColor: p.primaryButton,
            foregroundColor: VisualTokens.onHero,
            textStyle: VisualTokens.actionText,
          ),
          icon: const Icon(Icons.person_add_alt_1_outlined),
          label: const Text('Add account'),
        ),
      ),
      body: _loading
          ? const LoadingSkeleton()
          : _error != null || overview == null
          ? EmptyMessage(
              title: _error ?? 'Could not load accounts',
              message: '',
              action: TextButton(onPressed: _load, child: const Text('Retry')),
            )
          : ListView(
              padding: const EdgeInsetsDirectional.fromSTEB(
                AppTokens.gap,
                AppTokens.gap,
                AppTokens.gap,
                96,
              ),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _SummaryPill(
                        label: "You'll get",
                        amount: overview.totalReceivablesPaisa,
                        background: p.greenTint,
                        foreground: p.green,
                      ),
                    ),
                    const SizedBox(width: AppTokens.compactGap),
                    Expanded(
                      child: _SummaryPill(
                        label: "You'll give",
                        amount: overview.totalPayablesPaisa,
                        background: p.errorTint,
                        foreground: p.error,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppTokens.compactGap),
                TextField(
                  controller: _searchController,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Search name or phone',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _searchController.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            onPressed: () {
                              _searchController.clear();
                              setState(() {});
                            },
                            icon: const Icon(Icons.close),
                          ),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: AppTokens.innerGap),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      ChoiceChip(
                        label: const Text('All'),
                        selected: _filter == AccountFilter.all,
                        onSelected: (_) =>
                            setState(() => _filter = AccountFilter.all),
                      ),
                      const SizedBox(width: AppTokens.innerGap),
                      ChoiceChip(
                        label: const Text('To get'),
                        selected: _filter == AccountFilter.receivables,
                        onSelected: (_) =>
                            setState(() => _filter = AccountFilter.receivables),
                      ),
                      const SizedBox(width: AppTokens.innerGap),
                      ChoiceChip(
                        label: const Text('To give'),
                        selected: _filter == AccountFilter.payables,
                        onSelected: (_) =>
                            setState(() => _filter = AccountFilter.payables),
                      ),
                      const SizedBox(width: AppTokens.innerGap),
                      ChoiceChip(
                        label: const Text('Archived'),
                        selected: _filter == AccountFilter.archived,
                        onSelected: (_) =>
                            setState(() => _filter = AccountFilter.archived),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppTokens.compactGap),
                Builder(
                  builder: (context) {
                    final rows = _filtered(overview);
                    if (rows.isEmpty) {
                      final noAccountsYet =
                          overview.accounts.isEmpty &&
                          _searchController.text.trim().isEmpty &&
                          _filter == AccountFilter.all;
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: AppTokens.sectionGap,
                        ),
                        child: noAccountsYet
                            ? Column(
                                children: [
                                  Icon(
                                    Icons.people_outline,
                                    size: 40,
                                    color: p.grey,
                                  ),
                                  const SizedBox(height: AppTokens.innerGap),
                                  Text(
                                    'No accounts yet',
                                    textAlign: TextAlign.center,
                                    style: VisualTokens.title15.copyWith(
                                      color: p.ink,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Add a customer or supplier to track udhaar.',
                                    textAlign: TextAlign.center,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(color: p.grey),
                                  ),
                                ],
                              )
                            : Text(
                                _filter == AccountFilter.archived
                                    ? 'No archived accounts.'
                                    : 'No matching accounts.',
                                textAlign: TextAlign.center,
                                style: Theme.of(
                                  context,
                                ).textTheme.bodyMedium?.copyWith(color: p.grey),
                              ),
                      );
                    }
                    return DecoratedBox(
                      decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(AppTokens.radius),
                        border: Border.all(color: p.border),
                      ),
                      child: Column(
                        children: [
                          for (var i = 0; i < rows.length; i++) ...[
                            if (i > 0) Divider(height: 1, color: p.divider),
                            _AccountFlatRow(
                              account: rows[i],
                              isRtl: isRtl,
                              onTap: () => Navigator.push<void>(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => AccountDetailPage(
                                    db: widget.db,
                                    accountId: rows[i].id,
                                    shopName: widget.shopName,
                                    contactPicker: widget.contactPicker,
                                    whatsAppLauncher: widget.whatsAppLauncher,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),
    );
  }
}

class _SummaryPill extends StatelessWidget {
  const _SummaryPill({
    required this.label,
    required this.amount,
    required this.background,
    required this.foreground,
  });

  final String label;
  final int amount;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(AppTokens.radius),
    ),
    child: Padding(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: AppTokens.compactGap,
        vertical: 10,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: VisualTokens.micro.copyWith(color: foreground, height: 1.1),
          ),
          const SizedBox(height: 4),
          AmountText(
            amount,
            numberStyle: VisualTokens.numStat.copyWith(
              fontWeight: AppTokens.weightBold,
            ),
            color: foreground,
            textAlign: TextAlign.start,
          ),
        ],
      ),
    ),
  );
}

class _AccountFlatRow extends StatelessWidget {
  const _AccountFlatRow({
    required this.account,
    required this.isRtl,
    required this.onTap,
  });

  final AccountSummary account;
  final bool isRtl;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    final bal = account.balancePaisa;
    final balColor = bal > 0
        ? p.green
        : bal < 0
        ? p.error
        : p.grey;
    final balCaption = bal > 0
        ? "You'll get"
        : bal < 0
        ? "You'll give"
        : 'Settled';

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
                      account.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: VisualTokens.title15.copyWith(color: p.ink),
                    ),
                    if (account.phone != null && account.phone!.isNotEmpty)
                      Text(
                        account.phone!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(
                          context,
                        ).textTheme.bodySmall?.copyWith(color: p.grey),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: AppTokens.innerGap),
              if (bal == 0)
                Text(
                  'Settled',
                  style: VisualTokens.numRow.copyWith(color: balColor),
                )
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      money(bal.abs()),
                      style: VisualTokens.numRow.copyWith(color: balColor),
                    ),
                    Text(
                      balCaption,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontSize: AppTokens.caption,
                        color: balColor,
                      ),
                    ),
                  ],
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
