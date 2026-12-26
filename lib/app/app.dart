import '../l10n/redesign_strings.dart';
import 'dart:async';
import 'home_redesign.dart';
import 'history_redesign.dart';
import 'transaction_detail.dart';
import 'redesign_models.dart';
import 'redesign_providers.dart';
import 'redesign_widgets.dart';
import 'package:drift/drift.dart' show QueryRow;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../core/display_dates.dart';
import '../core/finance.dart';
import '../core/app_info.dart';
import '../data/shop_database.dart';
import 'trade_page.dart';
import 'cash_page.dart';
import 'reports_page.dart';
import 'backup_page.dart';
import 'design.dart';
import 'appearance.dart';
import 'entry_card.dart';
import 'welcome_page.dart';
import 'ledger_events.dart';
import 'feedback_navigation.dart';
import 'existing_stock_page.dart';
import 'package:flutter/services.dart';

final databaseProvider = Provider<ShopDatabase>((ref) {
  final db = ShopDatabase();
  ref.onDispose(db.close);
  return db;
});
final snapshotProvider = FutureProvider((ref) async {
  final db = ref.watch(databaseProvider);
  final settings = await db
      .customSelect('SELECT business_name FROM settings')
      .getSingleOrNull();
  return (
    home: await RedesignQueries(db).home(DateTime.now()),
    open: await db.isOpen(),
    products: await db.products(),
    cash: await db.cash(),
    stock: await db.stock(),
    clockWarning: await db.postingDayWarning(),
    lastBackup: await db.lastBackupAt(),
    business: settings?.read<String>('business_name'),
  );
});

/// V4 light presentation; all financial writes remain in the original ledger.
class SmartKhataApp extends ConsumerWidget {
  const SmartKhataApp({super.key, this.builder});
  final TransitionBuilder? builder;
  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp(
    title: 'Smart Khata',
    debugShowCheckedModeBanner: false,
    theme: khataLightTheme(),
    darkTheme: khataDarkTheme(),
    themeMode: ref.watch(appearanceProvider),
    navigatorObservers: [FeedbackNavigationObserver()],
    builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: context.khata.dark
            ? Brightness.light
            : Brightness.dark,
        systemNavigationBarColor: context.khata.surface,
        systemNavigationBarIconBrightness: context.khata.dark
            ? Brightness.light
            : Brightness.dark,
      ),
      child: builder?.call(context, child) ?? child!,
    ),
    home: const ShopHome(),
  );
}

class ShopHome extends ConsumerStatefulWidget {
  const ShopHome({super.key});
  @override
  ConsumerState<ShopHome> createState() => _ShopHomeState();
}

class _ShopHomeState extends ConsumerState<ShopHome>
    with WidgetsBindingObserver {
  Timer? rollover;
  bool _initialLoadFinished = false;
  void scheduleRollover() {
    rollover?.cancel();
    final now = DateTime.now().toUtc();
    final local = now.add(const Duration(hours: 5));
    final next = DateTime.utc(
      local.year,
      local.month,
      local.day + 1,
    ).subtract(const Duration(hours: 5));
    rollover = Timer(next.difference(now), () {
      if (mounted) {
        ref.invalidate(snapshotProvider);
        scheduleRollover();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(snapshotProvider);
      scheduleRollover();
    }
  }

  @override
  void initState() {
    super.initState();
    ledgerRevision.addListener(ledgerChanged);
    WidgetsBinding.instance.addObserver(this);
    scheduleRollover();
  }

  void ledgerChanged() {
    if (mounted) ref.invalidate(snapshotProvider);
  }

  @override
  void dispose() {
    rollover?.cancel();
    searchController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    ledgerRevision.removeListener(ledgerChanged);
    super.dispose();
  }

  final historyKey = GlobalKey<HistoryRedesignState>();
  final searchController = TextEditingController();
  int historyLimit = 50;
  int tab = 0;
  String search = '';
  int stockFilter = 0;
  String welcomeName = '';
  String? historyType;
  DateTimeRange? range;
  Future<void> _push(Widget page) async {
    ScaffoldMessenger.of(context).clearSnackBars();
    FocusManager.instance.primaryFocus?.unfocus();
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => page),
    );
    ref.invalidate(snapshotProvider);
  }

  void selectTab(int value) {
    ScaffoldMessenger.of(context).clearSnackBars();
    setState(() => tab = value);
  }

  void _backup() => _push(
    BackupPage(
      db: ref.read(databaseProvider),
      onReopen: () {
        ref.invalidate(databaseProvider);
        ref.invalidate(snapshotProvider);
      },
    ),
  );
  Widget heading(String title, {Widget? action}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Row(
      children: [
        Expanded(
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
        ?action,
      ],
    ),
  );
  Widget tabs(List<String> labels, int selected, ValueChanged<int> change) =>
      KhataHeaderTabs(labels: labels, selected: selected, onChanged: change);
  Widget historyChips(
    List<String> labels,
    int selected,
    ValueChanged<int> change,
  ) => Wrap(
    spacing: AppTokens.innerGap,
    runSpacing: AppTokens.innerGap,
    children: [
      for (var i = 0; i < labels.length; i++)
        ChoiceChip(
          label: Text(labels[i]),
          selected: selected == i,
          onSelected: (_) => change(i),
        ),
    ],
  );
  Widget metric(String title, int amount, {IconData? icon, Color? color}) =>
      SurfaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (icon != null) Icon(icon),
                Text(title, style: TextStyle(color: context.khata.grey)),
              ],
            ),
            const SizedBox(height: 12),
            MoneyText(amount, size: 24, color: color ?? context.khata.ink),
          ],
        ),
      );
  Widget cashCard(
    int cash,
    int stock, {
    bool includeStock = true,
    int? todayProfit,
  }) => SectionCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Cash available', style: TextStyle(color: context.khata.grey)),
        const SizedBox(height: AppTokens.innerGap),
        AmountText(cash, size: AppTokens.heroAmount),
        if (includeStock) ...[
          const Divider(),
          MoneyRow(label: AppStrings.stockValue, amount: stock),
          if (todayProfit != null)
            MoneyRow(label: "Today's profit", amount: todayProfit),
        ],
      ],
    ),
  );
  Future<void> filter() async {
    var selected = historyType;
    var dates = range;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(
        builder: (c, update) => SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              16 + MediaQuery.viewInsetsOf(c).bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Filter history', style: Theme.of(c).textTheme.titleLarge),
                const SizedBox(height: 16),
                OutlinedButton(
                  onPressed: () async {
                    final picked = await showDateRangePicker(
                      context: c,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100),
                      initialDateRange: dates,
                    );
                    if (picked != null) update(() => dates = picked);
                  },
                  child: Text(
                    dates == null
                        ? 'From / To · All dates'
                        : '${dates!.start.toIso8601String().substring(0, 10)} to ${dates!.end.toIso8601String().substring(0, 10)}',
                  ),
                ),
                const SizedBox(height: 16),
                const Text('Transaction type'),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final t in <String?>[
                      null,
                      'SALE',
                      'PURCHASE',
                      'EXPENSE',
                      'INCOME',
                      'INVESTMENT',
                      'WITHDRAWAL',
                      'STOCK_LOSS',
                      'CASH_ADJUSTMENT',
                      'OPENING',
                    ])
                      ChoiceChip(
                        label: Text(t == null ? 'All' : entryLabel(t)),
                        selected: selected == t,
                        onSelected: (_) => update(() => selected = t),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                PrimaryButton(
                  onPressed: () {
                    setState(() {
                      historyType = selected;
                      range = dates;
                    });
                    Navigator.pop(c);
                  },
                  child: const Text('Apply filters'),
                ),
                TextButton(
                  onPressed: () {
                    setState(() {
                      historyType = null;
                      range = null;
                    });
                    Navigator.pop(c);
                  },
                  child: const Text('Clear filters'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(homeNavigationProvider, (_, _) {
      if (mounted && tab != 0) setState(() => tab = 0);
    });
    final state = ref.watch(snapshotProvider);
    if (!state.isLoading) _initialLoadFinished = true;
    final loaded = state.asData?.value;
    final backupDue =
        loaded != null && loaded.open && isBackupDue(loaded.lastBackup);
    final nav = NavigationBar(
      selectedIndex: tab,
      onDestinationSelected: selectTab,
      destinations: [
        const NavigationDestination(
          icon: Icon(Icons.home_outlined),
          label: 'Home',
        ),
        const NavigationDestination(
          icon: Icon(Icons.inventory_2_outlined),
          label: 'Stock',
        ),
        const NavigationDestination(
          icon: Icon(Icons.account_balance_wallet_outlined),
          label: 'Cash',
        ),
        const NavigationDestination(
          icon: Icon(Icons.history),
          label: 'History',
        ),
        NavigationDestination(
          icon: Badge(
            isLabelVisible: backupDue,
            backgroundColor: context.khata.amber,
            child: const Icon(Icons.more_horiz),
          ),
          label: 'More',
        ),
      ],
    );
    return state.when(
      loading: () => _initialLoadFinished
          ? const KhataScaffold(title: 'Smart Khata', body: LoadingSkeleton())
          : const BrandSplash(),
      error: (e, _) => KhataScaffold(
        title: 'Smart Khata',
        tab: true,
        navigation: nav,
        body: EmptyMessage(
          title: R.homeError,
          message: '',
          icon: Icons.error_outline,
          action: TextButton(
            onPressed: () => ref.invalidate(snapshotProvider),
            child: const Text('Retry'),
          ),
        ),
      ),
      data: (s) {
        final db = ref.read(databaseProvider);
        if (!s.open) {
          return WelcomePage(
            initialName: welcomeName,
            onNameChanged: (value) => welcomeName = value,
            onSetup: () {
              _push(
                OpeningPage(products: s.products, initialName: welcomeName),
              );
            },
            onRestore: _backup,
          );
        }
        final filteredProducts = s.products
            .where((p) => p.read<int>('active') == (stockFilter == 2 ? 0 : 1))
            .where(
              (p) =>
                  '${p.read<String>('name')} ${p.readNullable<String>('code') ?? ''}'
                      .toLowerCase()
                      .contains(search.toLowerCase()),
            )
            .where(
              (p) =>
                  stockFilter != 1 ||
                  (p.readNullable<int>('low_stock_threshold') != null &&
                      p.read<int>('quantity') <=
                          p.read<int>('low_stock_threshold')),
            )
            .toList();
        if (stockFilter != 2) {
          filteredProducts.sort((a, b) {
            final aInStock = a.read<int>('quantity') > 0 ? 0 : 1;
            final bInStock = b.read<int>('quantity') > 0 ? 0 : 1;
            if (aInStock != bInStock) return aInStock.compareTo(bInStock);
            return a
                .read<String>('normalized_name')
                .compareTo(b.read<String>('normalized_name'));
          });
        }
        final children = <Widget>[];
        if (s.clockWarning != null) {
          children.add(InfoBanner(s.clockWarning!, warning: true));
        }
        if (tab == 1) {
          children.addAll([
            SurfaceCard(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  MoneyRow(
                    label: AppStrings.stockValue,
                    amount: s.stock,
                    size: 24,
                    color: context.khata.violet,
                  ),
                  Text(
                    R.productsCount(filteredProducts.length),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: searchController,
              decoration: InputDecoration(
                labelText: 'Search name or code',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: search.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          searchController.clear();
                          setState(() => search = '');
                        },
                      ),
              ),
              onChanged: (v) => setState(() => search = v),
            ),
            const SizedBox(height: 16),
          ]);
          if (filteredProducts.isEmpty) {
            children.add(
              EmptyMessage(
                title: stockFilter == 2 && search.trim().isEmpty
                    ? 'No archived products'
                    : 'No matching products',
                message: stockFilter == 2
                    ? 'Products you archive appear here. Search by name or code to find one.'
                    : 'Add an accessory or change your search.',
                icon: Icons.inventory_2_outlined,
                action: stockFilter == 2
                    ? null
                    : TextButton(
                        onPressed: () =>
                            _push(ProductPage(existing: s.products)),
                        child: const Text('Add product'),
                      ),
              ),
            );
          }
          for (final p in filteredProducts) {
            children.addAll([
              ProductCard(
                product: p,
                onTap: () => _push(
                  ProductDetailPage(db: db, product: p, products: s.products),
                ),
              ),
              const SizedBox(height: AppTokens.innerGap),
            ]);
          }
        }
        if (tab == 2) {
          children.add(cashCard(s.cash, s.stock, includeStock: false));
          void group(String title, List<CashKind> kinds) {
            children.add(heading(title));
            children.add(
              SectionCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (final kind in kinds)
                      ActionRow(
                        icon: switch (kind) {
                          CashKind.investment => Icons.south_west_rounded,
                          CashKind.income => Icons.add_circle_outline,
                          CashKind.withdrawal => Icons.north_east_rounded,
                          _ => Icons.receipt_long_outlined,
                        },
                        title: cashLabel(kind),
                        onTap: () => _push(CashPage(db: db, kind: kind)),
                      ),
                  ],
                ),
              ),
            );
          }

          group('Money in', [CashKind.investment, CashKind.income]);
          group('Money out', [CashKind.expense, CashKind.withdrawal]);
          children.add(const SizedBox(height: AppTokens.sectionGap));
          children.add(
            ActionRow(
              icon: Icons.calculate_outlined,
              title: 'Count cash',
              subtitle: 'Compare counted cash with your records',
              onTap: () => _push(CashPage(db: db, kind: CashKind.adjustment)),
            ),
          );
        }
        if (tab == 4) {
          final due = isBackupDue(s.lastBackup);
          children.addAll([
            SurfaceCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.save_alt),
                    title: Wrap(
                      spacing: AppTokens.innerGap,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Backup${s.lastBackup == null ? ' · Not yet' : ''}',
                          style: const TextStyle(
                            fontWeight: AppTokens.weightMedium,
                          ),
                        ),
                        if (due)
                          const StatusChip(
                            label: 'Backup due',
                            icon: Icons.warning_amber_rounded,
                            tone: StatusTone.caution,
                          ),
                      ],
                    ),
                    subtitle: Text(
                      s.lastBackup == null
                          ? 'No saved backup'
                          : 'Last saved ${readableTimestamp(s.lastBackup!)}',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _backup,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            SurfaceCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  ActionRow(
                    icon: Icons.bar_chart_rounded,
                    title: 'Reports',
                    subtitle: 'Sales, costs and profit',
                    onTap: () => _push(ReportsPage(db: db)),
                  ),
                  const Padding(
                    padding: EdgeInsetsDirectional.only(start: 56),
                    child: Divider(height: 1),
                  ),
                  ActionRow(
                    icon: Icons.tune,
                    title: 'Settings',
                    subtitle: 'Appearance and shop info',
                    onTap: () => _push(
                      SettingsPage(business: s.business ?? 'Not set up'),
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsetsDirectional.only(start: 56),
                    child: Divider(height: 1),
                  ),
                  ActionRow(
                    icon: Icons.info_outline,
                    title: 'About Smart Khata',
                    subtitle: 'Version and app information',
                    onTap: () => _push(
                      const InfoPage(
                        title: 'About Smart Khata',
                        rows: {
                          'Version': AppInfo.fullVersion,
                          'Records': 'Offline shop ledger on this device',
                          'Backup': 'Manual verified ZIP export',
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.lock_outline, size: 16),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Your records stay on this device.',
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: context.khata.grey),
                  ),
                ),
              ],
            ),
          ]);
        }
        return KhataScaffold(
          title: tab == 0
              ? (s.business ?? 'Smart Khata')
              : ['Smart Khata', 'Stock', 'Cash', 'History', 'More'][tab],
          titleWidget: tab == 0 ? const BrandWordmark() : null,
          tab: true,
          navigation: tab == 1 && stockFilter != 2
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: context.khata.surface,
                        border: Border(
                          top: BorderSide(color: context.khata.border),
                        ),
                      ),
                      child: SafeArea(
                        top: false,
                        bottom: false,
                        child: Padding(
                          padding: const EdgeInsetsDirectional.fromSTEB(
                            16,
                            12,
                            16,
                            12,
                          ),
                          child: PrimaryButton.icon(
                            onPressed: () =>
                                _push(ProductPage(existing: s.products)),
                            icon: const Icon(Icons.add),
                            label: const Text('Add product'),
                          ),
                        ),
                      ),
                    ),
                    nav,
                  ],
                )
              : nav,
          actions: tab == 1
              ? [
                  PopupMenuButton<String>(
                    tooltip: 'Stock options',
                    onSelected: (_) =>
                        _push(ExistingStockPage(db: db, products: s.products)),
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'existing',
                        child: Text('Add existing stock'),
                      ),
                    ],
                  ),
                ]
              : tab == 3
              ? [
                  IconButton(
                    onPressed: () => historyKey.currentState?.chooseDates(),
                    icon: Icon(
                      Icons.calendar_month_outlined,
                      color: context.khata.violet,
                    ),
                    tooltip: R.dateRange,
                  ),
                ]
              : null,
          headerTabs: tab == 1
              ? tabs(
                  ['All items', 'Low stock', 'Archived'],
                  stockFilter,
                  (v) => setState(() => stockFilter = v),
                )
              : null,
          body: tab == 0
              ? HomeRedesign(
                  snapshot: s.home,
                  business: s.business ?? 'Smart Khata',
                  onSell: () => _push(
                    TradePage(db: db, sale: true, products: s.products),
                  ),
                  onBuy: () => _push(
                    TradePage(db: db, sale: false, products: s.products),
                  ),
                  onReports: () => _push(ReportsPage(db: db)),
                  onHistory: () => selectTab(3),
                  onEntry: (id) =>
                      _push(TransactionDetailScreen(db: db, id: id)),
                  info: isBackupDue(s.lastBackup)
                      ? s.lastBackup == null
                            ? R.noBackup
                            : R.backupOverdue(
                                DateTime.now()
                                    .toUtc()
                                    .difference(s.lastBackup!)
                                    .inDays,
                              )
                      : s.products.any(
                          (p) =>
                              p.read<int>('active') == 1 &&
                              p.readNullable<int>('low_stock_threshold') !=
                                  null &&
                              p.read<int>('quantity') <=
                                  p.read<int>('low_stock_threshold'),
                        )
                      ? R.lowStockCount(
                          s.products
                              .where(
                                (p) =>
                                    p.read<int>('active') == 1 &&
                                    p.readNullable<int>(
                                          'low_stock_threshold',
                                        ) !=
                                        null &&
                                    p.read<int>('quantity') <=
                                        p.read<int>('low_stock_threshold'),
                              )
                              .length,
                        )
                      : null,
                  onInfo: () {
                    if (isBackupDue(s.lastBackup)) {
                      _backup();
                    } else {
                      setState(() {
                        stockFilter = 1;
                        tab = 1;
                      });
                    }
                  },
                )
              : tab == 3
              ? HistoryRedesign(
                  key: historyKey,
                  db: db,
                  onEntry: (id) =>
                      _push(TransactionDetailScreen(db: db, id: id)),
                )
              : ListView(
                  padding: EdgeInsets.fromLTRB(16, 16, 16, tab == 1 ? 16 : 88),
                  children: children,
                ),
        );
      },
    );
  }
}

class ProductCard extends StatelessWidget {
  const ProductCard({super.key, required this.product, this.onTap});
  final QueryRow product;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final q = product.read<int>('quantity'),
        threshold = product.readNullable<int>('low_stock_threshold');
    final low = q > 0 && threshold != null && q <= threshold;
    final archived = product.read<int>('active') == 0;
    final status = StatusChip(
      label: archived
          ? 'Archived'
          : q == 0
          ? AppStrings.out
          : low
          ? AppStrings.low
          : AppStrings.ok,
      icon: archived
          ? Icons.archive_outlined
          : q == 0
          ? Icons.remove_circle_outline
          : low
          ? Icons.warning_amber_rounded
          : Icons.check_circle_outline,
      tone: archived || q == 0
          ? StatusTone.neutral
          : low
          ? StatusTone.caution
          : StatusTone.positive,
    );
    final name = Text(
      product.read<String>('name'),
      style: Theme.of(context).textTheme.titleMedium,
    );
    final quantity = Text(R.pieces(q));
    final price = Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          AppStrings.sellingPrice,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        AmountText(
          product.read<int>('default_sale_price_paisa'),
          textAlign: TextAlign.end,
        ),
      ],
    );
    final largeText = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (largeText) ...[
            name,
            const SizedBox(height: 4),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: AppTokens.innerGap,
              runSpacing: 4,
              children: [quantity, status],
            ),
            const SizedBox(height: 4),
            price,
          ] else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: name),
                const SizedBox(width: AppTokens.innerGap),
                Expanded(
                  flex: 2,
                  child: Align(alignment: Alignment.centerRight, child: status),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(child: quantity),
                const SizedBox(width: AppTokens.innerGap),
                Expanded(flex: 2, child: price),
              ],
            ),
          ],
        ],
      ),
    );
    return SectionCard(
      padding: EdgeInsets.zero,
      child: onTap == null ? content : InkWell(onTap: onTap, child: content),
    );
  }
}

class InfoPage extends StatelessWidget {
  const InfoPage({super.key, required this.title, required this.rows});
  final String title;
  final Map<String, String> rows;
  @override
  Widget build(BuildContext context) => KhataScaffold(
    title: title,
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SurfaceCard(
          child: Column(
            children: [
              for (final e in rows.entries)
                ListTile(title: Text(e.key), subtitle: Text(e.value)),
            ],
          ),
        ),
      ],
    ),
  );
}

class ProductDetailPage extends StatefulWidget {
  const ProductDetailPage({
    super.key,
    required this.db,
    required this.product,
    required this.products,
  });
  final ShopDatabase db;
  final QueryRow product;
  final List<QueryRow> products;
  @override
  State<ProductDetailPage> createState() => _ProductDetailPageState();
}

class _ProductDetailPageState extends State<ProductDetailPage> {
  late QueryRow product = widget.product;
  late List<QueryRow> products = widget.products;
  ShopDatabase get db => widget.db;
  bool updating = false;
  String? error;

  Future<void> refresh() async {
    if (!mounted) return;
    final updated = await db.products();
    if (!mounted) return;
    setState(() {
      products = updated;
      product = updated.firstWhere(
        (p) => p.read<String>('id') == product.read<String>('id'),
      );
    });
  }

  Future<void> _openAndRefresh(Widget page) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => page),
    );
    await refresh();
  }

  Future<void> edit() =>
      _openAndRefresh(ProductPage(existing: products, product: product));

  Future<void> unarchive() async {
    if (updating) return;
    setState(() {
      updating = true;
      error = null;
    });
    try {
      await db.unarchive(product.read<String>('id'));
      notifyLedgerChanged();
      await refresh();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Product unarchived')));
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Product could not be unarchived. Please retry.',
        );
      }
    } finally {
      if (mounted) setState(() => updating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = product.read<int>('quantity'),
        v = product.read<int>('value_paisa');
    final archived = product.read<int>('active') == 0;
    return KhataScaffold(
      title: product.read<String>('name'),
      actions: [
        IconButton(
          tooltip: 'Edit product',
          icon: const Icon(Icons.edit_outlined),
          onPressed: updating ? null : edit,
        ),
        PopupMenuButton<String>(
          enabled: !updating,
          tooltip: 'Product options',
          iconColor: context.khata.violet,
          onSelected: (value) async {
            if (value == 'loss') {
              await _openAndRefresh(
                CashPage(
                  db: db,
                  products: products,
                  initialProductId: product.read<String>('id'),
                ),
              );
            } else if (value == 'unarchive') {
              await unarchive();
            } else {
              final yes = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                  title: const Text('Archive product?'),
                  content: const Text(
                    'Its stock and history will be retained. You can unarchive it from Stock → Archived.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: const Text('Keep'),
                    ),
                    PrimaryButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('Archive'),
                    ),
                  ],
                ),
              );
              if (!mounted) return;
              if (yes == true) {
                setState(() {
                  updating = true;
                  error = null;
                });
                try {
                  await db.archive(product.read<String>('id'));
                  notifyLedgerChanged();
                  if (context.mounted) Navigator.pop(context);
                } catch (_) {
                  if (mounted) {
                    setState(
                      () => error =
                          'Product could not be archived. Please retry.',
                    );
                  }
                } finally {
                  if (mounted) setState(() => updating = false);
                }
              }
            }
          },
          itemBuilder: (_) => [
            PopupMenuItem(
              value: 'loss',
              enabled: q > 0 && !archived,
              child: const Text('Record stock loss'),
            ),
            PopupMenuItem(
              value: archived ? 'unarchive' : 'archive',
              child: Text(archived ? 'Unarchive product' : 'Archive product'),
            ),
          ],
        ),
      ],
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (error != null) ...[
            InfoBanner(error!, error: true),
            const SizedBox(height: AppTokens.compactGap),
          ],
          ProductCard(product: product),
          const SizedBox(height: 16),
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Quantity · ${R.pieces(q)}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                MoneyRow(
                  label: 'Average cost',
                  amount: q == 0 ? 0 : stockCost(v, q, 1),
                ),
                MoneyRow(label: AppStrings.stockValue, amount: v),
                if (product.readNullable<String>('code') != null)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(top: 4),
                    child: Text('Code · ${product.read<String>('code')}'),
                  ),
                if (product.readNullable<String>('category') != null)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(top: 4),
                    child: Text(
                      'Category · ${product.read<String>('category')}',
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (archived) ...[
            const InfoBanner(
              'This product is archived. Unarchive it to use it in new entries.',
            ),
            const SizedBox(height: 16),
            PrimaryButton(
              onPressed: updating ? null : unarchive,
              child: const Text('Unarchive product'),
            ),
          ] else ...[
            PrimaryButton(
              onPressed: q == 0
                  ? null
                  : () => _openAndRefresh(
                      TradePage(
                        db: db,
                        sale: true,
                        products: products,
                        initialProduct: product,
                      ),
                    ),
              child: Text(q == 0 ? 'Buy first' : 'Sell this product'),
            ),
            const SizedBox(height: AppTokens.innerGap),
            OutlinedButton(
              onPressed: () => _openAndRefresh(
                TradePage(
                  db: db,
                  sale: false,
                  products: products,
                  initialProduct: product,
                ),
              ),
              child: const Text('Buy this product'),
            ),
            const SizedBox(height: AppTokens.innerGap),
            TextButton(
              onPressed: () => _openAndRefresh(
                ExistingStockPage(
                  db: db,
                  products: products,
                  initialProductId: product.read<String>('id'),
                ),
              ),
              child: const Text('Add existing stock'),
            ),
          ],
          const SizedBox(height: 16),
          SurfaceCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                ActionRow(
                  icon: Icons.history,
                  title: 'Stock movements',
                  subtitle: 'Purchases, sales and losses',
                  onTap: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => LedgerDetailPage(
                        title: 'Stock movements',
                        product: true,
                        load: () => db.movements(product.read<String>('id')),
                      ),
                    ),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.notifications_outlined),
                  title: const Text('Low stock alert'),
                  subtitle: Text(
                    product.readNullable<int>('low_stock_threshold') == null
                        ? 'Not enabled'
                        : 'Alert at ${R.pieces(product.read<int>('low_stock_threshold'))}',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Catalogue form with duplicate-name review and unique code validation.
class ProductPage extends ConsumerStatefulWidget {
  const ProductPage({super.key, required this.existing, this.product});
  final List<QueryRow> existing;
  final QueryRow? product;
  @override
  ConsumerState<ProductPage> createState() => _ProductPageState();
}

class _ProductPageState extends ConsumerState<ProductPage> {
  final fields = List.generate(5, (_) => TextEditingController());
  String? error;
  bool saving = false;
  bool get editing => widget.product != null;
  @override
  void initState() {
    super.initState();
    final p = widget.product;
    if (p != null) {
      fields[0].text = p.read<String>('name');
      fields[1].text = p.readNullable<String>('code') ?? '';
      fields[2].text = p.readNullable<String>('category') ?? '';
      fields[3].text = money(
        p.read<int>('default_sale_price_paisa'),
      ).replaceFirst('PKR ', '');
      fields[4].text =
          p.readNullable<int>('low_stock_threshold')?.toString() ?? '';
    }
  }

  @override
  void dispose() {
    for (final c in fields) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: KhataScaffold(
      title: editing ? 'Edit product' : 'Add product',
      footer: PrimaryButton(
        onPressed: saving ? null : _save,
        child: Text(
          saving
              ? R.saving
              : editing
              ? 'Save changes'
              : 'Save product',
        ),
      ),
      body: FormList(
        padding: const EdgeInsets.all(16),
        children: [
          for (var i = 0; i < fields.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: TextField(
                controller: fields[i],
                enabled: !saving,
                keyboardType: i == 3
                    ? const TextInputType.numberWithOptions(decimal: true)
                    : i == 4
                    ? TextInputType.number
                    : TextInputType.text,
                inputFormatters: i == 3
                    ? const [MoneyInputFormatter()]
                    : i == 4
                    ? [FilteringTextInputFormatter.digitsOnly]
                    : null,
                decoration: InputDecoration(
                  labelText: [
                    'Product name',
                    'Code (optional)',
                    'Category (optional)',
                    'Selling price (PKR)',
                    'Low-stock alert (pieces)',
                  ][i],
                  helperText: i == 4
                      ? 'Optional. Leave blank to turn alerts off.'
                      : null,
                  helperMaxLines: 3,
                ),
              ),
            ),
          if (editing)
            const Text(
              'Changes apply to product details and future sales. Recorded quantities, prices and costs stay the same.',
            ),
          if (error != null) ...[
            const SizedBox(height: AppTokens.compactGap),
            InfoBanner(error!, error: true),
          ],
        ],
      ),
    ),
  );
  Future<void> _save() async {
    if (saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      if (fields[0].text.trim().isEmpty) {
        throw const FormatException('Enter a product name.');
      }
      final price = editableMoney(
        fields[3].text.isEmpty ? '0' : fields[3].text,
      );
      final threshold = fields[4].text.trim().isEmpty
          ? null
          : int.tryParse(fields[4].text);
      if (fields[4].text.trim().isNotEmpty &&
          (threshold == null || threshold < 0)) {
        throw const FormatException('Use a whole nonnegative threshold.');
      }
      final db = ref.read(databaseProvider);
      final existing = (await db.products())
          .where(
            (p) => p.read<String>('id') != widget.product?.read<String>('id'),
          )
          .toList();
      if (!mounted) return;
      if (existing.any(
        (p) =>
            p.readNullable<String>('code') != null &&
            p.read<String>('code') == fields[1].text.trim().toUpperCase(),
      )) {
        throw const FormatException('That product code already exists.');
      }
      if (existing.any(
        (p) => p.read<String>('normalized_name') == normalize(fields[0].text),
      )) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Similar product exists'),
            content: const Text(
              'A product already has this name. Keep both products?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Go back'),
              ),
              PrimaryButton(
                onPressed: () => Navigator.pop(c, true),
                child: Text(editing ? 'Use this name' : 'Add another'),
              ),
            ],
          ),
        );
        if (confirmed != true) {
          return;
        }
      }
      if (editing) {
        await db.updateProduct(
          id: widget.product!.read<String>('id'),
          name: fields[0].text,
          code: fields[1].text,
          category: fields[2].text,
          price: price,
          threshold: threshold,
        );
      } else {
        await db.addProduct(
          fields[0].text,
          fields[1].text,
          fields[2].text,
          price,
          threshold,
        );
      }
      notifyLedgerChanged();
      if (mounted) {
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is FormatException
              ? e.message
              : 'Product could not be saved. Check its code and try again.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => saving = false);
      }
    }
  }
}

/// Actual existing-shop cash and stock with an explicit posting review.
class OpeningPage extends ConsumerStatefulWidget {
  const OpeningPage({super.key, required this.products, this.initialName = ''});
  final List<QueryRow> products;
  final String initialName;
  @override
  ConsumerState<OpeningPage> createState() => _OpeningPageState();
}

class _OpeningPageState extends ConsumerState<OpeningPage> {
  final name = TextEditingController();
  final cash = TextEditingController();
  late final List<QueryRow> openingProducts;
  final quantities = <String, TextEditingController>{};
  final costs = <String, TextEditingController>{};
  final operationId = const Uuid().v4();
  bool saving = false;
  String? error;
  @override
  void initState() {
    super.initState();
    name.text = widget.initialName;
    openingProducts = List.of(widget.products);
    for (final p in openingProducts.where((p) => p.read<int>('active') == 1)) {
      final id = p.read<String>('id');
      quantities[id] = TextEditingController();
      costs[id] = TextEditingController();
    }
  }

  Future<void> addOpeningProduct() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => ProductPage(existing: openingProducts)),
    );
    final products = await ref.read(databaseProvider).products();
    if (!mounted) return;
    setState(() {
      openingProducts
        ..clear()
        ..addAll(products);
      for (final p in products.where((p) => p.read<int>('active') == 1)) {
        final id = p.read<String>('id');
        quantities.putIfAbsent(id, TextEditingController.new);
        costs.putIfAbsent(id, TextEditingController.new);
      }
    });
    ref.invalidate(snapshotProvider);
  }

  @override
  void dispose() {
    for (final c in [name, cash, ...quantities.values, ...costs.values]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: KhataScaffold(
      title: 'Opening setup',
      footer: PrimaryButton(
        onPressed: saving ? null : _review,
        child: Text(saving ? R.saving : 'Review opening balances'),
      ),
      body: FormList(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Record the cash and stock belonging to this ledger today. Opening capital is cash plus stock at cost; it is not income. Leave products with no existing stock blank.',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: name,
            decoration: const InputDecoration(
              labelText: 'Business name',
              floatingLabelBehavior: FloatingLabelBehavior.always,
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: cash,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: const [MoneyInputFormatter()],
            decoration: const InputDecoration(
              labelText: 'Opening cash (PKR)',
              floatingLabelBehavior: FloatingLabelBehavior.always,
              hintText: '0',
              helperText: 'Enter actual cash, including zero.',
              helperMaxLines: 3,
            ),
          ),
          const SizedBox(height: 16),
          TextButton.icon(
            onPressed: saving ? null : addOpeningProduct,
            icon: const Icon(Icons.add),
            label: const Text('Add product for existing stock'),
          ),
          const SizedBox(height: 16),
          for (final p in openingProducts.where(
            (p) => quantities.containsKey(p.read<String>('id')),
          ))
            SurfaceCard(
              padding: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.read<String>('name')),
                    const SizedBox(height: 12),
                    TextField(
                      controller: quantities[p.read<String>('id')],
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Existing quantity - pieces',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: costs[p.read<String>('id')],
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: const [MoneyInputFormatter()],
                      decoration: const InputDecoration(
                        labelText: 'Actual unit cost - PKR',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (error != null) ...[
            const SizedBox(height: AppTokens.compactGap),
            InfoBanner(error!, error: true),
          ],
          const SizedBox(height: 16),
        ],
      ),
    ),
  );
  Future<void> _review() async {
    setState(() {
      saving = true;
      error = null;
    });
    try {
      if (name.text.trim().isEmpty) {
        throw const FormatException('Enter your business name.');
      }
      final cashPaisa = editableMoney(cash.text);
      final lines = <OpeningLine>[];
      var stock = BigInt.zero;
      for (final id in quantities.keys) {
        final text = quantities[id]!.text.trim();
        if (text.isEmpty && costs[id]!.text.trim().isEmpty) {
          continue;
        }
        final qty = int.tryParse(text);
        if (qty == null || qty <= 0) {
          throw const FormatException(
            'Existing stock needs a positive whole quantity.',
          );
        }
        final cost = editableMoney(costs[id]!.text);
        lines.add(OpeningLine(id, qty, cost));
        stock += BigInt.from(qty) * BigInt.from(cost);
      }
      final capital = checked(stock + BigInt.from(cashPaisa));
      if (!mounted) return;
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => ReviewPage(
            title: 'Review opening balances',
            amountLabel: 'Opening capital',
            amount: capital,
            rows: {
              'Cash': cashPaisa,
              AppStrings.stockValue: checked(stock),
              'Shop name': name.text,
              'Opening capital': capital,
            },
            before: 0,
            after: cashPaisa,
            confirmLabel: 'Confirm opening',
            note:
                'Opening setup can be posted only once. Check these actual balances before recording purchases.',
            onConfirm: () async {
              await ref
                  .read(databaseProvider)
                  .openShop(operationId, name.text, cashPaisa, lines);
              return SavedReceipt('Your shop is ready', name.text, {
                'Cash available': cashPaisa,
                AppStrings.stockValue: checked(stock),
                'Opening capital': capital,
              });
            },
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is FormatException
              ? e.message
              : 'Opening was not saved. Your details are still here. Please retry.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => saving = false);
      }
    }
  }
}
