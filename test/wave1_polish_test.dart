import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/app.dart' show databaseProvider;
import 'package:smart_khata_app/app/cash_page.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/existing_stock_page.dart';
import 'package:smart_khata_app/app/history_redesign.dart';
import 'package:smart_khata_app/app/home_redesign.dart';
import 'package:smart_khata_app/app/imei_scanner_sheet.dart';
import 'package:smart_khata_app/app/opening_page.dart';
import 'package:smart_khata_app/app/redesign_models.dart';
import 'package:smart_khata_app/app/trade_page.dart';
import 'package:smart_khata_app/app/trade_review_sheet.dart';
import 'package:smart_khata_app/app/transaction_detail.dart';
import 'package:smart_khata_app/data/shop_database.dart';
import 'package:smart_khata_app/data/trade.dart';

class _TestVisibilityStore extends ProfitVisibilityStore {
  _TestVisibilityStore({this.visible = true});
  bool visible;

  @override
  Future<bool> read() async => visible;

  @override
  Future<void> write(bool value) async {
    visible = value;
  }
}

String _validImei(int seed) {
  final prefix14 = '35${seed.toString().padLeft(12, '0')}';
  var sum = 0;
  for (var i = 0; i < 14; i++) {
    var d = prefix14.codeUnitAt(i) - 48;
    if (i.isOdd) {
      d *= 2;
      if (d > 9) d -= 9;
    }
    sum += d;
  }
  final check = (10 - (sum % 10)) % 10;
  return '$prefix14$check';
}

String _invalidLuhnImei(int seed) {
  final valid = _validImei(seed);
  final last = valid.codeUnitAt(14) - 48;
  final wrong = (last + 1) % 10;
  return '${valid.substring(0, 14)}$wrong';
}

void main() {
  tearDown(() {
    ImeiScannerSheet.testCameraViewBuilder = null;
  });

  testWidgets(
    'IMEI dialogs disable confirm buttons on Box Pack invalid checksum and partial digits, and support Clear on existing IMEI 2',
    (t) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.openShop('open', 'Shop', 50000000, []);
      await db.addProduct(
        'Galaxy A55',
        'A55',
        'Phones',
        11000000,
        null,
        trackingMode: TrackingMode.imei,
      );
      final products = await db.products();
      final phone = products.single;

      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: TradePage(
            db: db,
            sale: false,
            products: products,
            initialProduct: phone,
          ),
        ),
      );
      await t.pumpAndSettle();

      // Buy search bar with 15-digit IMEI does not offer "Add '35...' as new product".
      final unknownImei = _validImei(777);
      await t.enterText(
        find.widgetWithText(TextField, 'Search products'),
        unknownImei,
      );
      await t.pumpAndSettle();
      expect(find.text("Add '$unknownImei' as new product"), findsNothing);
      expect(find.text('No matching products.'), findsOneWidget);
      await t.enterText(find.widgetWithText(TextField, 'Search products'), '');
      await t.pumpAndSettle();

      // Open Add IMEI dialog: partial digits & invalid Box Pack checksum keep Add disabled.
      await t.tap(find.text('IMEI'));
      await t.pumpAndSettle();
      expect(find.text('Add IMEI'), findsOneWidget);
      expect(
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Add'))
            .onPressed,
        isNull,
      );

      await t.enterText(
        find.widgetWithText(TextField, 'Enter 15-digit IMEI'),
        _invalidLuhnImei(10),
      );
      await t.pumpAndSettle();
      expect(find.text('Invalid IMEI checksum for Box Pack.'), findsOneWidget);
      expect(
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Add'))
            .onPressed,
        isNull,
      );

      final imei1 = _validImei(10);
      await t.enterText(
        find.widgetWithText(TextField, 'Enter 15-digit IMEI'),
        imei1,
      );
      await t.pumpAndSettle();
      final addBtn = find.widgetWithText(FilledButton, 'Add');
      expect(t.widget<FilledButton>(addBtn).onPressed, isNotNull);
      await t.tap(addBtn);
      await t.pumpAndSettle();

      // Open IMEI 2 dialog: empty is valid, partial/same-as-IMEI1/invalid Box Pack disable Done.
      await t.tap(find.text('+ IMEI 2'));
      await t.pumpAndSettle();
      expect(find.text('Clear'), findsNothing);
      expect(
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Done'))
            .onPressed,
        isNotNull,
      );

      await t.enterText(
        find.widgetWithText(TextField, 'IMEI 2 (optional)'),
        '12345',
      );
      await t.pumpAndSettle();
      expect(
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Done'))
            .onPressed,
        isNull,
      );

      await t.enterText(
        find.widgetWithText(TextField, 'IMEI 2 (optional)'),
        imei1,
      );
      await t.pumpAndSettle();
      expect(
        find.text('IMEI 2 must be different from IMEI 1.'),
        findsOneWidget,
      );
      expect(
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Done'))
            .onPressed,
        isNull,
      );

      await t.enterText(
        find.widgetWithText(TextField, 'IMEI 2 (optional)'),
        _invalidLuhnImei(20),
      );
      await t.pumpAndSettle();
      expect(find.text('Invalid IMEI checksum for Box Pack.'), findsOneWidget);
      expect(
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Done'))
            .onPressed,
        isNull,
      );

      final imei2 = _validImei(20);
      await t.enterText(
        find.widgetWithText(TextField, 'IMEI 2 (optional)'),
        imei2,
      );
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Done'));
      await t.pumpAndSettle();
      expect(find.text('IMEI 2: $imei2'), findsOneWidget);

      // Reopen IMEI 2 dialog -> Clear button removes IMEI 2 in one tap.
      await t.tap(find.text('IMEI 2'));
      await t.pumpAndSettle();
      expect(find.text('Clear'), findsOneWidget);
      await t.tap(find.text('Clear'));
      await t.pumpAndSettle();
      expect(find.text('IMEI 2: $imei2'), findsNothing);
      expect(find.text('+ IMEI 2'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'ExistingStockPage excludes IMEI products with safe initialValue, and OpeningPage hides IMEI qty/cost fields and allows blank 0 cash',
    (t) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.addProduct('USB Cable', 'C1', 'Cables', 30000, null);
      await db.addProduct(
        'iPhone 15',
        'IP15',
        'Phones',
        25000000,
        null,
        trackingMode: TrackingMode.imei,
      );
      final products = await db.products();
      final phoneId = products
          .singleWhere((p) => p.read<String>('name') == 'iPhone 15')
          .read<String>('id');

      // 1. OpeningPage hides qty/cost inputs for iPhone 15 and allows blank cash (= 0).
      await t.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: khataLightTheme(),
            home: OpeningPage(products: products, initialName: 'Al-Noor Shop'),
          ),
        ),
      );
      await t.pumpAndSettle();

      expect(find.text('USB Cable'), findsOneWidget);
      expect(find.text('iPhone 15'), findsOneWidget);
      expect(find.text('Add IMEI units in Buy after setup.'), findsOneWidget);
      // Only 1 quantity field and 1 unit cost field (for USB Cable, not iPhone 15).
      expect(
        find.widgetWithText(TextField, 'Existing quantity - pieces'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(TextField, 'Actual unit cost - PKR'),
        findsOneWidget,
      );

      await t.tap(find.text('Review opening balances'));
      await t.pumpAndSettle();
      await t.tap(find.text('Confirm opening'));
      await t.pumpAndSettle();
      expect(await db.isOpen(), isTrue);
      expect(await db.cash(), 0);

      // 2. ExistingStockPage filters out iPhone 15 and does not crash even if initialProductId is an IMEI product.
      final postOpenProducts = await db.products();
      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: ExistingStockPage(
            db: db,
            products: postOpenProducts,
            initialProductId: phoneId,
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Add IMEI-tracked phones in Buy.'), findsOneWidget);
      await t.tap(find.byType(DropdownButtonFormField<String>));
      await t.pumpAndSettle();
      expect(find.text('USB Cable'), findsWidgets);
      expect(find.text('iPhone 15'), findsNothing);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'ImeiScannerSheet guards dual-SIM same-frame scans, allows immediate rescan after rejection, and keeps manual text on camera Use anyway',
    (t) async {
      var now = DateTime.utc(2026, 12, 28, 12, 0, 0);
      void Function(String)? emitCode;
      List<ScannedImei>? result;

      final sim1 = _validImei(301);
      final sim2 = _validImei(302);
      final inStockCode = _validImei(303);
      final usedBadLuhn = _invalidLuhnImei(304);

      var inStockFlag = true;

      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: FilledButton(
                onPressed: () async {
                  result = await ImeiScannerSheet.scanMultiple(
                    context,
                    condition: ImeiCondition.used,
                    isInStockChecker: (code) async =>
                        code == inStockCode && inStockFlag,
                    clock: () => now,
                    cameraViewBuilder: (context, onRawCode, _) {
                      emitCode = onRawCode;
                      return const ColoredBox(color: Colors.black);
                    },
                  );
                },
                child: const Text('Open scanner'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Open scanner'));
      await t.pumpAndSettle();

      // 1. Dual-SIM box frame: sim1 and sim2 emitted in the SAME frame -> only sim1 added!
      emitCode!(sim1);
      emitCode!(sim2);
      await t.pumpAndSettle();
      expect(find.text('1 scanned'), findsOneWidget);

      // Even 300ms later on next frame, sim2 remains suppressed from same dual-SIM box hold.
      now = now.add(const Duration(milliseconds: 300));
      emitCode!(sim2);
      await t.pumpAndSettle();
      expect(find.text('1 scanned'), findsOneWidget);

      // 2. Rejected barcode does NOT lock out immediate rescan (<1.2s).
      now = now.add(const Duration(seconds: 2));
      emitCode!(inStockCode);
      await t.pumpAndSettle();
      expect(find.text('IMEI is already in stock.'), findsOneWidget);
      expect(find.text('1 scanned'), findsOneWidget);

      // 200ms later (well under 1.2s cooldown), condition clears -> immediate rescan succeeds!
      inStockFlag = false;
      now = now.add(const Duration(milliseconds: 200));
      emitCode!(inStockCode);
      await t.pumpAndSettle();
      expect(find.text('2 scanned'), findsOneWidget);

      // 3. Typing partial manual IMEI is preserved when camera scan triggers "Use anyway".
      final manualField = find.widgetWithText(TextField, 'Enter 15-digit IMEI');
      await t.enterText(manualField, '359988');
      await t.pumpAndSettle();

      now = now.add(const Duration(seconds: 2));
      emitCode!(usedBadLuhn);
      await t.pumpAndSettle();
      expect(find.text('Use anyway'), findsOneWidget);
      await t.tap(find.text('Use anyway'));
      await t.pumpAndSettle();
      expect(find.text('3 scanned'), findsOneWidget);
      expect(t.widget<TextField>(manualField).controller!.text, '359988');

      await t.tap(find.widgetWithText(FilledButton, 'Done'));
      await t.pumpAndSettle();
      expect(result!.map((s) => s.imei).toList(), [
        sim1,
        inStockCode,
        usedBadLuhn,
      ]);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'TransactionDetail shows owner sale profit on quantity-only and mixed sales, adjusts for RESTOCK and DAMAGED_LOSS returns, and keeps customer receipt profit-free',
    (t) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.addProduct('Fast Charger', 'FC1', 'Accessories', 200000, null);
      final chargerId = (await db.products()).single.read<String>('id');
      await db.openShop('open', 'Shop', 1000000, [
        OpeningLine(chargerId, 4, 120000),
      ]);

      // Sell 3 chargers @ PKR 2,000 (cost PKR 1,200 each -> initial profit +PKR 2,400).
      final saleId = await db.postTrade(
        operationId: 'sale-qty',
        sale: true,
        lines: [TradeLine(chargerId, 3, 200000)],
      );
      final saleLineId = (await db.transactionLines(
        saleId,
      )).single.read<String>('id');

      final queries = RedesignQueries(db);
      expect((await queries.detail(saleId)).saleProfitPaisa, 240000);

      // Render TransactionDetailScreen -> Profit row visible for quantity-only sale!
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            profitVisibilityStoreProvider.overrideWithValue(
              _TestVisibilityStore(visible: true),
            ),
          ],
          child: MaterialApp(
            theme: khataLightTheme(),
            home: TransactionDetailScreen(db: db, id: saleId),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Profit'), findsOneWidget);
      expect(find.text('PKR +2,400'), findsOneWidget);

      // 1. Return 1 charger as RESTOCK -> remaining 2 chargers give +PKR 1,600 profit.
      await db.postSaleReturn(
        operationId: 'ret-restock',
        originalSaleId: saleId,
        lines: [SaleReturnLineInput(originalLineId: saleLineId, quantity: 1)],
        reason: 'Changed mind',
      );
      expect((await queries.detail(saleId)).saleProfitPaisa, 160000);
      expect((await db.report()).profit, 160000);

      // 2. Return 1 charger as DAMAGED_LOSS -> 1 kept (+800) + 1 damaged (-1,200 cost loss) = -PKR 400 net profit!
      await db.postSaleReturn(
        operationId: 'ret-damaged',
        originalSaleId: saleId,
        lines: [
          SaleReturnLineInput(
            originalLineId: saleLineId,
            quantity: 1,
            damagedLoss: true,
          ),
        ],
        reason: 'Broken port',
      );
      expect((await queries.detail(saleId)).saleProfitPaisa, -40000);
      expect((await db.report()).profit, -40000);

      // Customer receipt remains strictly free of profit or cost.
      final receipt = await queries.receipt(saleId);
      expect(receipt.text.toLowerCase(), isNot(contains('profit')));
      expect(receipt.text.toLowerCase(), isNot(contains('cost')));
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'CashPage shows clean insufficient cash error, History routes Existing stock added to Stock filter, and TradeReviewSheet sanitizes internal exceptions',
    (t) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.addProduct('Adapter', 'A1', 'Accessories', 50000, null);
      final adapterId = (await db.products()).single.read<String>('id');
      await db.openShop('open', 'Shop', 30000, []); // PKR 300 available

      // 1. Expense > available cash shows "Not enough cash. Available PKR 300".
      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: CashPage(db: db, kind: CashKind.expense),
        ),
      );
      await t.pumpAndSettle();
      await t.enterText(find.widgetWithText(TextField, 'Amount (PKR)'), '500');
      await t.tap(find.byType(DropdownButtonFormField<String>));
      await t.pumpAndSettle();
      await t.tap(find.text('Transport').last);
      await t.pumpAndSettle();
      await t.enterText(
        find.widgetWithText(TextField, 'Reason / note'),
        'Courier',
      );
      await t.tap(find.text('Review entry'));
      await t.pumpAndSettle();
      expect(find.text('Not enough cash. Available PKR 300'), findsOneWidget);
      expect(find.text('Amount is outside the supported range.'), findsNothing);

      // 2. Existing stock added appears under Stock filter and NOT under Cash filter.
      await db.postExistingStock(
        operationId: 'ex-1',
        productId: adapterId,
        quantity: 2,
        unitCost: 20000,
      );
      final queries = RedesignQueries(db);
      final cashItems = await queries.activity(filter: 'CASH');
      final stockItems = await queries.activity(filter: 'STOCK');
      expect(cashItems.any((i) => i.title == 'Existing stock added'), isFalse);
      expect(stockItems.any((i) => i.title == 'Existing stock added'), isTrue);

      await t.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: khataLightTheme(),
            home: Scaffold(
              body: HistoryRedesign(db: db, onEntry: (_) {}),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(ChoiceChip, 'Cash'));
      await t.pumpAndSettle();
      expect(find.text('Existing stock added'), findsNothing);
      await t.tap(find.widgetWithText(ChoiceChip, 'Stock'));
      await t.pumpAndSettle();
      expect(find.text('Existing stock added'), findsOneWidget);

      // 3. TradeReviewSheet renders single sanitized error banner and resets Continue anyway on failure.
      var throwWarning = true;
      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: Scaffold(
            body: TradeReviewSheet(
              sale: true,
              total: 10000,
              items: const [
                ReceiptLine(
                  name: 'Adapter',
                  quantity: 1,
                  unitPrice: 10000,
                  amount: 10000,
                ),
              ],
              onConfirm: (_) async {
                if (throwWarning) {
                  throwWarning = false;
                  throw const SalePriceWarning(['Adapter']);
                }
                throw StateError('Ledger reconciliation failed.');
              },
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Confirm sale'));
      await t.pumpAndSettle();
      expect(find.text('Continue anyway'), findsOneWidget);

      await t.tap(find.widgetWithText(FilledButton, 'Continue anyway'));
      await t.pumpAndSettle();
      expect(find.text('Continue anyway'), findsNothing);
      expect(find.widgetWithText(FilledButton, 'Retry'), findsOneWidget);
      expect(find.text('Ledger reconciliation failed.'), findsNothing);
      expect(find.byType(InfoBanner), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
}
