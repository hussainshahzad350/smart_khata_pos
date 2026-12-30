import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/shop_database.dart';
import '../l10n/redesign_strings.dart';
import 'accounts_page.dart';
import 'appearance.dart';
import 'backup_page.dart';
import 'cash_page.dart';
import 'cash_tab.dart';
import 'design.dart';
import 'existing_stock_page.dart';
import 'feedback_navigation.dart';
import 'history_redesign.dart';
import 'home_redesign.dart';
import 'imei_scanner_sheet.dart';
import 'ledger_events.dart';
import 'more_tab.dart';
import 'opening_page.dart';
import 'product_detail_page.dart';
import 'product_page.dart';
import 'redesign_models.dart';
import 'redesign_providers.dart';
import 'redesign_widgets.dart' show LoadingSkeleton;
import 'reports_page.dart';
import 'stock_tab.dart';
import 'trade_page.dart';
import 'transaction_detail.dart';
import 'welcome_page.dart';

export 'info_page.dart';
export 'opening_page.dart';
export 'product_card.dart';
export 'product_detail_page.dart';
export 'product_page.dart';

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
    accountsOverview: await db.accountsOverview(includeArchived: true),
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
  final historyKey = GlobalKey<HistoryRedesignState>();
  final searchController = TextEditingController();
  int tab = 0;
  String search = '';
  int stockFilter = 0;
  String welcomeName = '';
  Set<String> _stockImeiMatchIds = const {};
  int _imeiSearchSeq = 0;

  void _updateStockSearch(String value, ShopDatabase db) {
    setState(() {
      search = value;
      if (value.trim().isEmpty) {
        _stockImeiMatchIds = const {};
      }
    });
    final trimmed = value.trim();
    if (trimmed.isEmpty) return;
    final seq = ++_imeiSearchSeq;
    db
        .searchProductIdsMatchingImei(trimmed)
        .then((ids) {
          if (mounted && seq == _imeiSearchSeq) {
            setState(() => _stockImeiMatchIds = ids);
          }
        })
        .catchError((_) {
          if (mounted && seq == _imeiSearchSeq) {
            setState(() => _stockImeiMatchIds = const {});
          }
        });
  }

  Future<void> _scanStockImei(ShopDatabase db, List products) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final scanned = await ImeiScannerSheet.scanSingle(
      context,
      allowLookupAny15Digit: true,
    );
    if (scanned == null || !mounted) return;
    searchController.text = scanned;
    final unit = await RedesignQueries(db).findActiveImeiUnit(scanned);
    if (!mounted) return;
    if (unit == null) {
      _updateStockSearch(scanned, db);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text(R.imeiNotFound)));
      return;
    }
    setState(() {
      search = scanned;
      _stockImeiMatchIds = {unit.productId};
    });
    final allProducts = await db.products();
    if (!mounted) return;
    final matched = allProducts
        .where((p) => p.read<String>('id') == unit.productId)
        .firstOrNull;
    if (matched != null) {
      await _push(
        ProductDetailPage(db: db, product: matched, products: allProducts),
      );
    }
  }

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

  Future<void> _push(Widget page) async {
    ScaffoldMessenger.of(context).clearSnackBars();
    FocusManager.instance.primaryFocus?.unfocus();
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => page),
    );
    if (mounted) {
      ref.invalidate(snapshotProvider);
    }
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
      skipLoadingOnRefresh: true,
      skipLoadingOnReload: true,
      loading: () => _initialLoadFinished
          ? KhataScaffold(
              title: ['Smart Khata', 'Stock', 'Cash', 'History', 'More'][tab],
              titleWidget: tab == 0 ? const BrandWordmark() : null,
              tab: true,
              navigation: nav,
              body: const LoadingSkeleton(),
            )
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
            onSetup: () => _push(
              OpeningPage(products: s.products, initialName: welcomeName),
            ),
            onRestore: _backup,
          );
        }
        final lowStockCount = countLowStockProducts(s.products);
        final homeInfo = isBackupDue(s.lastBackup)
            ? s.lastBackup == null
                  ? R.noBackup
                  : R.backupOverdue(
                      DateTime.now().toUtc().difference(s.lastBackup!).inDays,
                    )
            : lowStockCount > 0
            ? R.lowStockCount(lowStockCount)
            : null;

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
                    StockAddBar(
                      onAddProduct: () =>
                          _push(ProductPage(existing: s.products)),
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
              ? KhataHeaderTabs(
                  labels: const ['All items', 'Low stock', 'Archived'],
                  selected: stockFilter,
                  onChanged: (v) => setState(() => stockFilter = v),
                )
              : null,
          body: switch (tab) {
            0 => HomeRedesign(
              snapshot: s.home,
              business: s.business ?? 'Smart Khata',
              onSell: () =>
                  _push(TradePage(db: db, sale: true, products: s.products)),
              onBuy: () =>
                  _push(TradePage(db: db, sale: false, products: s.products)),
              receivables: s.accountsOverview.totalReceivablesPaisa,
              payables: s.accountsOverview.totalPayablesPaisa,
              onReceive: () => _push(
                AccountsPage(db: db, initialFilter: AccountFilter.receivables),
              ),
              onPay: () => _push(
                AccountsPage(db: db, initialFilter: AccountFilter.payables),
              ),
              onReports: () => _push(ReportsPage(db: db)),
              onHistory: () => selectTab(3),
              onEntry: (id) => _push(TransactionDetailScreen(db: db, id: id)),
              info: homeInfo,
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
            ),
            1 => StockTab(
              products: s.products,
              stockValue: s.stock,
              stockFilter: stockFilter,
              search: search,
              searchController: searchController,
              clockWarning: s.clockWarning,
              imeiMatchedProductIds: _stockImeiMatchIds,
              onSearchChanged: (v) => _updateStockSearch(v, db),
              onClearSearch: () {
                searchController.clear();
                _imeiSearchSeq++;
                setState(() {
                  search = '';
                  _stockImeiMatchIds = const {};
                });
              },
              onScanImei: () => _scanStockImei(db, s.products),
              onAddProduct: () => _push(ProductPage(existing: s.products)),
              onOpenProduct: (p) => _push(
                ProductDetailPage(db: db, product: p, products: s.products),
              ),
            ),
            2 => CashTab(
              cash: s.cash,
              clockWarning: s.clockWarning,
              onOpenCash: (kind) => _push(CashPage(db: db, kind: kind)),
            ),
            3 => HistoryRedesign(
              key: historyKey,
              db: db,
              onEntry: (id) => _push(TransactionDetailScreen(db: db, id: id)),
            ),
            _ => MoreTab(
              lastBackup: s.lastBackup,
              clockWarning: s.clockWarning,
              onBackup: _backup,
              onAccounts: () => _push(
                AccountsPage(db: db, shopName: s.business ?? 'Smart Khata'),
              ),
              onReports: () => _push(ReportsPage(db: db)),
              onSettings: () => _push(
                SettingsPage(
                  business: s.business ?? 'Not set up',
                  onRenameShop: !s.open
                      ? null
                      : (name) async {
                          await db.customStatement(
                            'UPDATE settings SET business_name=? WHERE id=1',
                            [name],
                          );
                          notifyLedgerChanged();
                          ref.invalidate(snapshotProvider);
                        },
                ),
              ),
              onAbout: () => _push(MoreTab.aboutPage),
            ),
          },
        );
      },
    );
  }
}
