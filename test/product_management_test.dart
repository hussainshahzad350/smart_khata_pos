import 'dart:async';
import 'package:drift/drift.dart' show QueryRow;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/app.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/redesign_widgets.dart';
import 'package:smart_khata_app/app/trade_page.dart';
import 'package:smart_khata_app/data/shop_database.dart';
import 'package:smart_khata_app/data/trade.dart';

void main() {
  late ShopDatabase db;
  late String id;
  setUp(() async {
    db = ShopDatabase.testing(NativeDatabase.memory());
    await db.addProduct('USB Mouse', 'M', 'Accessories', 70000, 2);
    id = (await db.products()).single.read<String>('id');
    await db.openShop('open', 'Shop', 5000000, [OpeningLine(id, 5, 40000)]);
  });
  tearDown(() => db.close());

  Future<void> edit({
    String? productId,
    String code = 'M2',
    String name = 'Wireless Mouse',
    int price = 125050,
    int? threshold = 3,
  }) => db.updateProduct(
    id: productId ?? id,
    name: name,
    code: code,
    category: 'Computer',
    price: price,
    threshold: threshold,
  );

  test(
    'catalogue edits preserve identity, stock, cash, posting prices and costs',
    () async {
      final sale = await db.postTrade(
        operationId: 'sale',
        sale: true,
        lines: [TradeLine(id, 1, 70000)],
      );
      final before = (await db.history()).map((r) => r.data).toList();
      final stockBefore = await db.stock();
      final cashBefore = await db.cash();
      await edit();
      final p = (await db.products()).single;
      expect(p.read<String>('id'), id);
      expect(p.read<String>('name'), 'Wireless Mouse');
      expect(p.read<String>('normalized_name'), 'wireless mouse');
      expect(p.read<String>('code'), 'M2');
      expect(p.read<String>('category'), 'Computer');
      expect(p.read<int>('default_sale_price_paisa'), 125050);
      expect(p.read<int>('low_stock_threshold'), 3);
      expect(p.read<int>('quantity'), 4);
      final line = (await db.transactionLines(sale)).single;
      expect(line.read<int>('unit_price_paisa'), 70000);
      expect(line.read<int>('cost_paisa'), 40000);
      expect(await db.stock(), stockBefore);
      expect(await db.cash(), cashBefore);
      expect((await db.history()).map((r) => r.data).toList(), before);
      await db.verifyLedger();
    },
  );

  test(
    'duplicate code and invalid edits leave the original unchanged',
    () async {
      await db.addProduct('Cable', 'C', '', 10000, null);
      final before = (await db.products())
          .firstWhere((p) => p.read<String>('id') == id)
          .data;
      for (final update in [
        () => edit(code: 'c'),
        () => edit(name: ' '),
        () => edit(price: -1),
        () => edit(threshold: -1),
        () => edit(productId: 'missing'),
      ]) {
        await expectLater(update(), throwsA(anything));
      }
      expect(
        (await db.products())
            .firstWhere((p) => p.read<String>('id') == id)
            .data,
        before,
      );
      await edit(code: 'M', threshold: null);
      expect(
        (await db.products())
            .firstWhere((p) => p.read<String>('id') == id)
            .readNullable<int>('low_stock_threshold'),
        isNull,
      );
    },
  );

  test(
    'editing archived details preserves archive state and unarchive restores the same stock',
    () async {
      await db.archive(id);
      await edit();
      expect((await db.products()).single.read<int>('active'), 0);
      await expectLater(
        db.postTrade(
          operationId: 'archived',
          sale: true,
          lines: [TradeLine(id, 1, 70000)],
        ),
        throwsStateError,
      );
      await db.unarchive(id);
      await db.unarchive(id);
      expect((await db.products()).single.read<int>('active'), 1);
      expect((await db.products()).single.read<int>('quantity'), 5);
      expect(await db.stock(), 200000);
      expect(await db.cash(), 5000000);
      expect((await db.history()).length, 1);
      await db.postTrade(
        operationId: 'restored',
        sale: true,
        lines: [TradeLine(id, 1, 70000)],
      );
      await db.verifyLedger();
    },
  );

  test('catalogue changes respect backup maintenance lock', () async {
    db.enterMaintenance();
    await expectLater(edit(), throwsStateError);
    await expectLater(db.unarchive(id), throwsStateError);
    db.exitMaintenance();
    await expectLater(db.unarchive('missing'), throwsStateError);
  });

  Future<void> mount(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const SmartKhataApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(NavigationDestination, 'Stock'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    if (find.text(label).evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        find.text(label),
        150,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await tester.ensureVisible(find.text(label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'edit uses current values and refreshes detail, search and future sale price',
    (tester) async {
      await mount(tester);
      await tap(tester, 'USB Mouse');
      await tester.tap(find.byTooltip('Edit product'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(
              find.widgetWithText(TextField, 'Code (optional)'),
            )
            .controller!
            .text,
        'M',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Product name'),
        'Wireless Mouse',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Code (optional)'),
        'WM',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Selling price (PKR)'),
        '1250.50',
      );
      await tap(tester, 'Save changes');
      expect(find.text('Wireless Mouse'), findsWidgets);
      expect(find.text('Code · WM'), findsOneWidget);
      await tap(tester, 'Sell this product');
      expect(find.byType(TradePage), findsOneWidget);
      expect(
        find
            .byType(TextField)
            .evaluate()
            .map((e) => (e.widget as TextField).controller?.text),
        contains('1,250.50'),
      );
      final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
      nav.pop();
      await tester.pumpAndSettle();
      nav.pop();
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Search name, code, or IMEI'),
        'WM',
      );
      await tester.pumpAndSettle();
      expect(find.text('Wireless Mouse'), findsOneWidget);
      expect((await db.history()).length, 1);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'unchanged own code/name saves and duplicate code is blocked with draft retained',
    (tester) async {
      await db.addProduct('Cable', 'C', '', 10000, null);
      await mount(tester);
      await tap(tester, 'USB Mouse');
      await tester.tap(find.byTooltip('Edit product'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Code (optional)'),
        'C',
      );
      await tap(tester, 'Save changes');
      expect(find.text('That product code already exists.'), findsOneWidget);
      expect(find.text('Edit product'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Code (optional)'),
        'M',
      );
      await tap(tester, 'Save changes');
      expect(find.byType(ProductPage), findsNothing);
      expect(find.text('Similar product exists'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final scale in [1.0, 2.0]) {
    testWidgets('archive then find and unarchive product at ${scale}x text', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await mount(tester);
      await tap(tester, 'USB Mouse');
      await tester.tap(find.byTooltip('Product options'));
      await tester.pumpAndSettle();
      await tap(tester, 'Archive product');
      await tap(tester, 'Archive');
      expect(find.text('USB Mouse'), findsNothing);
      await tap(tester, 'Archived');
      await tester.enterText(
        find.widgetWithText(TextField, 'Search name or code'),
        'M',
      );
      await tester.pumpAndSettle();
      await tap(tester, 'USB Mouse');
      expect(find.text('Buy this product'), findsNothing);
      await tap(tester, 'Unarchive product');
      expect(find.text('Buy this product'), findsOneWidget);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
      expect(find.text('USB Mouse'), findsNothing);
      await tap(tester, 'All items');
      expect(find.text('USB Mouse'), findsOneWidget);
      expect((await db.products()).single.read<int>('quantity'), 5);
      expect(await db.cash(), 5000000);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'Stock tab persists search across tabs, supports Clear search, and pluralizes 1 product',
    (tester) async {
      await mount(tester);
      expect(find.text('1 product'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Search name, code, or IMEI'),
        'Mouse',
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Clear search'), findsOneWidget);
      await tester.tap(find.widgetWithText(NavigationDestination, 'Home'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(NavigationDestination, 'Stock'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(
              find.widgetWithText(TextField, 'Search name, code, or IMEI'),
            )
            .controller!
            .text,
        'Mouse',
      );
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(
              find.widgetWithText(TextField, 'Search name, code, or IMEI'),
            )
            .controller!
            .text,
        isEmpty,
      );
      expect(find.byTooltip('Clear search'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'ProductDetailPage header is non-clickable, pluralizes 1 piece, and refreshes after existing stock',
    (tester) async {
      await db.updateProduct(
        id: id,
        name: 'USB Mouse',
        code: 'M',
        category: 'Accessories',
        price: 70000,
        threshold: 1,
      );
      await db.postStockLoss(
        operationId: 'loss-4',
        productId: id,
        quantity: 4,
        reason: 'Test',
      );
      await mount(tester);
      await tap(tester, 'USB Mouse');
      expect(
        tester.widget<ProductCard>(find.byType(ProductCard)).onTap,
        isNull,
      );
      expect(find.text('Quantity · 1 piece'), findsOneWidget);
      expect(find.text('Alert at 1 piece'), findsOneWidget);

      await tester.tap(find.byTooltip('Edit product'));
      await tester.pumpAndSettle();
      final thresholdField = tester.widget<TextField>(
        find.widgetWithText(TextField, 'Low-stock alert (pieces)'),
      );
      expect(thresholdField.keyboardType, TextInputType.number);
      await tester.enterText(
        find.widgetWithText(TextField, 'Low-stock alert (pieces)'),
        '1.5',
      );
      await tester.pumpAndSettle();
      expect(thresholdField.controller!.text, '15');
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();

      await tap(tester, 'Add existing stock');
      await db.postExistingStock(
        operationId: 'ext-2',
        productId: id,
        quantity: 2,
        unitCost: 40000,
      );
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
      expect(find.text('Quantity · 3 pieces'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Stock tab sorts in-stock items before zero-stock items and uses Stock at cost and Selling price labels',
    (tester) async {
      tester.view.physicalSize = const Size(400, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await db.addProduct('Alpha Adapter', 'AA', 'Accessories', 50000, 2);
      await db.addProduct('Beta Cable', 'BC', 'Accessories', 25000, null);
      await db.addProduct('Zeta Hub', 'ZH', 'Accessories', 150000, 3);
      final zetaId = (await db.products())
          .firstWhere((p) => p.read<String>('name') == 'Zeta Hub')
          .read<String>('id');
      await db.postExistingStock(
        operationId: 'stock-zeta',
        productId: zetaId,
        quantity: 2,
        unitCost: 100000,
      );

      await mount(tester);
      expect(find.text('Stock at cost'), findsOneWidget);
      expect(find.text('Stock value'), findsNothing);
      expect(find.text('Selling price'), findsWidgets);
      expect(find.text('Unit price'), findsNothing);

      final cards = tester
          .widgetList<ProductCard>(find.byType(ProductCard))
          .map((c) => c.product.read<String>('name'))
          .toList();
      expect(cards, ['USB Mouse', 'Zeta Hub', 'Alpha Adapter', 'Beta Cable']);

      await tap(tester, 'Low stock');
      final lowCards = tester
          .widgetList<ProductCard>(find.byType(ProductCard))
          .map((c) => c.product.read<String>('name'))
          .toList();
      expect(lowCards, ['Zeta Hub', 'Alpha Adapter']);

      await tap(tester, 'All items');
      await tap(tester, 'USB Mouse');
      expect(find.text('Average cost'), findsOneWidget);
      expect(find.text('PKR 400'), findsOneWidget);
      expect(find.text('Stock at cost'), findsOneWidget);
      expect(find.text('PKR 2,000'), findsOneWidget);
      expect(find.textContaining('Stock value'), findsNothing);
      expect(find.text('Buy this product'), findsOneWidget);
      expect(find.text('Purchase this product'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'ProductPage uses MoneyInputFormatter on price and InfoBanner for errors',
    (tester) async {
      await mount(tester);
      await tap(tester, 'Add product');
      await tester.enterText(
        find.widgetWithText(TextField, 'Selling price (PKR)'),
        '12500.50',
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(
              find.widgetWithText(TextField, 'Selling price (PKR)'),
            )
            .controller!
            .text,
        '12,500.50',
      );
      await tap(tester, 'Save product');
      expect(find.byType(InfoBanner), findsOneWidget);
      expect(find.text('Enter a product name.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('LedgerDetailPage renders LoadingSkeleton while loading', (
    tester,
  ) async {
    final completer = Completer<List<QueryRow>>();
    await tester.pumpWidget(
      MaterialApp(
        theme: khataLightTheme(),
        home: LedgerDetailPage(
          title: 'Stock movements',
          product: true,
          load: () => completer.future,
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(LoadingSkeleton), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    completer.complete(const []);
    await tester.pumpAndSettle();
    expect(find.byType(LoadingSkeleton), findsNothing);
    expect(find.text('No stock movements yet.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
