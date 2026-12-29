import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/app.dart';
import 'package:smart_khata_app/app/cash_page.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/home_redesign.dart';
import 'package:smart_khata_app/app/imei_scanner_sheet.dart';
import 'package:smart_khata_app/app/redesign_models.dart';
import 'package:smart_khata_app/app/trade_page.dart';
import 'package:smart_khata_app/app/transaction_detail.dart';
import 'package:smart_khata_app/core/imei.dart';
import 'package:smart_khata_app/data/shop_database.dart';
import 'package:smart_khata_app/data/trade.dart';

class _MemoryVisibility extends ProfitVisibilityStore {
  _MemoryVisibility({this.visible = true});
  bool visible;
  @override
  Future<bool> read() async => visible;
  @override
  Future<void> write(bool value) async => visible = value;
}

String _validImei(int seed) {
  final prefix14 = '3569380356${seed.toString().padLeft(4, '0')}';
  return buildImeiWithLuhn(prefix14);
}

String _invalidLuhnImei(int seed) {
  final valid = _validImei(seed);
  final lastDigit = int.parse(valid.substring(14));
  final badDigit = (lastDigit + 1) % 10;
  return '${valid.substring(0, 14)}$badDigit';
}

void main() {
  tearDown(() {
    ImeiScannerSheet.testCameraViewBuilder = null;
  });

  testWidgets(
    'ProductPage defaults to Quantity, saves IMEI mode, and locks toggle after movements',
    (t) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.openShop('open', 'Al-Fajar Mobiles', 50000000, []);

      // 1. Create a new IMEI product via ProductPage.
      await t.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: khataLightTheme(),
            home: const ProductPage(existing: []),
          ),
        ),
      );
      await t.pumpAndSettle();

      // Default tracking mode is Quantity.
      final qtyChip = t.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, 'Quantity'),
      );
      final imeiChip = t.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, 'IMEI'),
      );
      expect(qtyChip.selected, isTrue);
      expect(imeiChip.selected, isFalse);

      await t.enterText(
        find.widgetWithText(TextField, 'Product name'),
        'Samsung A55',
      );
      await t.enterText(
        find.widgetWithText(TextField, 'Selling price (PKR)'),
        '120000',
      );
      await t.scrollUntilVisible(
        find.widgetWithText(ChoiceChip, 'IMEI'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(find.widgetWithText(ChoiceChip, 'IMEI'));
      await t.pumpAndSettle();

      await t.tap(find.widgetWithText(FilledButton, 'Save product'));
      await t.pumpAndSettle();

      final created = (await db.products()).single;
      expect(created.read<String>('name'), 'Samsung A55');
      expect(created.read<String>('tracking_mode'), 'IMEI');

      // 2. Before movements, editing allows switching back to Quantity.
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: khataLightTheme(),
            home: ProductPage(existing: [created], product: created),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(
        t
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Quantity'))
            .onSelected,
        isNotNull,
      );
      expect(
        find.text("Tracking mode can't be changed after stock movements."),
        findsNothing,
      );

      // 3. Record a purchase movement -> editing now locks the tracking toggle.
      await db.postTrade(
        operationId: 'buy-a55',
        sale: false,
        lines: [
          TradeLine(
            created.read<String>('id'),
            1,
            10000000,
            imeiUnits: [ImeiUnitInput(imei1: _validImei(1))],
          ),
        ],
      );
      final updated = (await db.products()).single;
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: khataLightTheme(),
            home: ProductPage(existing: [updated], product: updated),
          ),
        ),
      );
      await t.pumpAndSettle();

      expect(
        t
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Quantity'))
            .onSelected,
        isNull,
      );
      expect(
        t
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'IMEI'))
            .onSelected,
        isNull,
      );
      expect(
        find.text("Tracking mode can't be changed after stock movements."),
        findsOneWidget,
      );
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'ImeiScannerSheet ignores non-15-digit reads, enforces cooldown & duplicate guards, validates Luhn, supports Used override, torch toggle, and manual fallback',
    (t) async {
      var now = DateTime.utc(2026, 12, 27, 10, 0, 0);
      void Function(String)? emitCode;
      bool lastTorch = false;
      List<ScannedImei>? result;

      final imei1 = _validImei(10);
      final imei2 = _validImei(11);
      final imei3 = _validImei(12);
      final dbDuplicate = _validImei(99);
      final badLuhn = _invalidLuhnImei(55);

      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () async {
                    result = await ImeiScannerSheet.scanMultiple(
                      context,
                      condition: ImeiCondition.used,
                      isInStockChecker: (code) async => code == dbDuplicate,
                      clock: () => now,
                      cameraViewBuilder: (context, onRawCode, torchOn) {
                        emitCode = onRawCode;
                        lastTorch = torchOn;
                        return const ColoredBox(color: Colors.black);
                      },
                    );
                  },
                  child: const Text('Launch scanner'),
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Launch scanner'));
      await t.pumpAndSettle();

      expect(find.text('0 scanned'), findsOneWidget);

      // Torch toggle flips state.
      expect(lastTorch, isFalse);
      await t.tap(find.byTooltip('Toggle flash'));
      await t.pumpAndSettle();
      expect(lastTorch, isTrue);

      // Non-15-digit EAN-13 read is silently ignored (still 0 scanned, no error).
      emitCode!('1234567890123');
      await t.pumpAndSettle();
      expect(find.text('0 scanned'), findsOneWidget);

      // Valid 15-digit scan succeeds.
      emitCode!(imei1);
      await t.pumpAndSettle();
      expect(find.text('1 scanned'), findsOneWidget);
      expect(find.textContaining('Valid IMEI'), findsOneWidget);

      // Within 1.2s cooldown: same code ignored silently.
      now = now.add(const Duration(milliseconds: 500));
      emitCode!(imei1);
      await t.pumpAndSettle();
      expect(find.text('1 scanned'), findsOneWidget);

      // After 1.2s cooldown: session duplicate guard toast appears.
      now = now.add(const Duration(milliseconds: 1500));
      emitCode!(imei1);
      await t.pumpAndSettle();
      expect(find.text('Already scanned in this list.'), findsOneWidget);
      expect(find.text('1 scanned'), findsOneWidget);

      // Active DB duplicate guard appears.
      emitCode!(dbDuplicate);
      await t.pumpAndSettle();
      expect(find.text('IMEI is already in stock.'), findsOneWidget);
      expect(find.text('1 scanned'), findsOneWidget);

      // Invalid Luhn on Used shows warning with explicit 'Use anyway' override.
      emitCode!(badLuhn);
      await t.pumpAndSettle();
      expect(
        find.textContaining('IMEI checksum warning on Used phone.'),
        findsOneWidget,
      );
      expect(find.text('Use anyway'), findsOneWidget);
      await t.tap(find.text('Use anyway'));
      await t.pumpAndSettle();
      expect(find.text('2 scanned'), findsOneWidget);

      // Manual 15-digit fallback with live digit counter.
      await t.enterText(
        find.widgetWithText(TextField, 'Enter 15-digit IMEI'),
        imei2,
      );
      await t.pumpAndSettle();
      expect(find.text('15/15 digits'), findsOneWidget);
      await t.tap(find.widgetWithText(OutlinedButton, '+ IMEI'));
      await t.pumpAndSettle();
      expect(find.text('3 scanned'), findsOneWidget);

      // One more scan -> Done returns 4 units cleanly.
      emitCode!(imei3);
      await t.pumpAndSettle();
      expect(find.text('4 scanned'), findsOneWidget);

      await t.tap(find.widgetWithText(FilledButton, 'Done'));
      await t.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.length, 4);
      expect(result![0].imei, imei1);
      expect(result![0].luhnOverridden, isFalse);
      expect(result![1].imei, badLuhn);
      expect(result![1].luhnOverridden, isTrue);
      expect(result![2].imei, imei2);
      expect(result![3].imei, imei3);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    '+ Buy IMEI flow: no Bulk label, + IMEI -> Add more, Used-only PTA pills, Luhn block on Box Pack vs override on Used, optional IMEI 2, and 6+ units with pinned summary',
    (t) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.openShop('open', 'Al-Fajar Mobiles', 100000000, []);
      await db.addProduct(
        'Redmi Note 13',
        'RN13',
        'Phones',
        5500000,
        null,
        trackingMode: TrackingMode.imei,
      );
      final products = await db.products();
      final phone = products.single;
      final phoneId = phone.read<String>('id');

      void Function(String)? emitCode;
      ImeiScannerSheet.testCameraViewBuilder = (context, onRawCode, torchOn) {
        emitCode = onRawCode;
        return const ColoredBox(color: Colors.black);
      };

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

      // Zero "Bulk" label anywhere; starts with single-plus "IMEI" button (no "+  + IMEI").
      expect(find.textContaining('Bulk'), findsNothing);
      expect(find.textContaining('bulk'), findsNothing);
      expect(find.text('+ IMEI'), findsNothing);
      expect(find.text('IMEI'), findsOneWidget);
      expect(find.text('Add more'), findsNothing);

      // PTA pills must NOT be visible on Box Pack.
      expect(find.widgetWithText(ChoiceChip, 'PTA'), findsNothing);
      expect(find.widgetWithText(ChoiceChip, 'Non-PTA'), findsNothing);

      // Box Pack hard-rejects invalid Luhn via manual Add IMEI dialog and disables Add button.
      await t.tap(find.text('IMEI'));
      await t.pumpAndSettle();
      expect(find.text('Add IMEI'), findsOneWidget);
      await t.enterText(
        find.widgetWithText(TextField, 'Enter 15-digit IMEI'),
        _invalidLuhnImei(1),
      );
      await t.pumpAndSettle();
      expect(find.text('Invalid IMEI checksum for Box Pack.'), findsOneWidget);
      expect(
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Add'))
            .onPressed,
        isNull,
      );
      expect(find.text('Use anyway'), findsNothing);
      await t.tap(find.text('Back to edit'));
      await t.pumpAndSettle();

      // Switch to Used -> PTA pills appear; select PTA, then switch back to Box Pack -> clears PTA & hides pills.
      await t.tap(find.widgetWithText(ChoiceChip, 'Used'));
      await t.pumpAndSettle();
      expect(find.widgetWithText(ChoiceChip, 'PTA'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Non-PTA'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'JV'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Patch'), findsOneWidget);
      await t.tap(find.widgetWithText(ChoiceChip, 'PTA'));
      await t.pumpAndSettle();
      expect(find.textContaining('Used · PTA'), findsOneWidget);

      // Switch back to Box Pack: PTA pills disappear and selection is cleared.
      await t.tap(find.widgetWithText(ChoiceChip, 'Box Pack'));
      await t.pumpAndSettle();
      expect(find.widgetWithText(ChoiceChip, 'PTA'), findsNothing);
      expect(find.textContaining('Used · PTA'), findsNothing);

      // Scan 6 Box Pack phones continuously via Scan IMEI button.
      await t.tap(find.byTooltip('Scan IMEI').last);
      await t.pumpAndSettle();
      for (var i = 1; i <= 6; i++) {
        emitCode!(_validImei(100 + i));
        await t.pumpAndSettle();
      }
      expect(find.text('6 scanned'), findsOneWidget);
      await t.tap(find.widgetWithText(FilledButton, 'Done'));
      await t.pumpAndSettle();

      // Label switches from "+ IMEI" to "Add more", pinned total bar & Review purchase stay visible.
      expect(find.text('Add more'), findsOneWidget);
      expect(find.text('6 units · Box Pack'), findsOneWidget);
      expect(find.text('Review purchase'), findsOneWidget);

      // Add optional IMEI 2 on the first unit.
      await t.tap(find.text('+ IMEI 2').first);
      await t.pumpAndSettle();
      final imei2 = _validImei(201);
      await t.enterText(
        find.widgetWithText(TextField, 'IMEI 2 (optional)'),
        imei2,
      );
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Done'));
      await t.pumpAndSettle();
      expect(find.text('IMEI 2: $imei2'), findsOneWidget);

      // Enter single cost per phone (PKR 50,000) applied across all 6 units -> total PKR 300,000.
      final costField = find.descendant(
        of: find.byType(TradePriceField),
        matching: find.byType(TextField),
      );
      await t.enterText(costField, '50000');
      await t.pumpAndSettle();

      final reviewBtn = find.widgetWithText(FilledButton, 'Review purchase');
      expect(t.widget<FilledButton>(reviewBtn).onPressed, isNotNull);
      await t.tap(reviewBtn);
      await t.pumpAndSettle();

      await t.tap(find.widgetWithText(FilledButton, 'Confirm purchase'));
      await t.pumpAndSettle();
      expect(find.text('Purchase saved'), findsOneWidget);

      // Verify DB has all 6 IN_STOCK IMEI units with exact cost & IMEI 2.
      final units = await RedesignQueries(db).inStockImeiUnits(phoneId);
      expect(units.length, 6);
      expect(units.first.imei2, imei2);
      expect(units.every((u) => u.costPaisa == 5000000), isTrue);
      await db.verifyLedger();

      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    '+ Sell IMEI flow: single grouped row, auto-select when qty == 1, chip picker, owner-only exact profit (respecting hidden toggle), and ReceiptCard IMEI + Used PTA privacy',
    (t) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.openShop('open', 'Al-Fajar Mobiles', 50000000, []);
      await db.addProduct(
        'iPhone 13',
        'IP13',
        'Phones',
        9500000,
        null,
        trackingMode: TrackingMode.imei,
      );
      await db.addProduct(
        'Pixel 8',
        'PX8',
        'Phones',
        11000000,
        null,
        trackingMode: TrackingMode.imei,
      );
      final prods = {
        for (final p in await db.products())
          p.read<String>('name'): p.read<String>('id'),
      };
      final ip13Id = prods['iPhone 13']!;
      final px8Id = prods['Pixel 8']!;

      final ipImei1 = _validImei(301);
      final ipImei2 = _validImei(302);
      final ipSecondImei = _validImei(303);
      final pxImei1 = _validImei(401);

      // Buy 1 Used PTA iPhone 13 @ PKR 82,000, 1 Box Pack iPhone 13 @ PKR 88,000, and 1 Box Pack Pixel 8 @ PKR 95,000.
      await db.postTrade(
        operationId: 'buy-ip-used',
        sale: false,
        lines: [
          TradeLine(
            ip13Id,
            1,
            8200000,
            imeiUnits: [
              ImeiUnitInput(
                imei1: ipImei1,
                imei2: ipImei2,
                condition: ImeiCondition.used,
                ptaStatus: PtaStatus.pta,
                notes: 'SECRET_BUY_NOTE_77',
              ),
            ],
          ),
        ],
      );
      await db.postTrade(
        operationId: 'buy-ip-box',
        sale: false,
        lines: [
          TradeLine(
            ip13Id,
            1,
            8800000,
            imeiUnits: [ImeiUnitInput(imei1: ipSecondImei)],
          ),
        ],
      );
      await db.postTrade(
        operationId: 'buy-px-single',
        sale: false,
        lines: [
          TradeLine(
            px8Id,
            1,
            9500000,
            imeiUnits: [ImeiUnitInput(imei1: pxImei1)],
          ),
        ],
      );

      final allProducts = await db.products();
      final pxRow = allProducts.singleWhere(
        (p) => p.read<String>('id') == px8Id,
      );

      // 1. Auto-select when inStockUnits.length == 1 (Pixel 8).
      final visibility = _MemoryVisibility(visible: true);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            profitVisibilityStoreProvider.overrideWithValue(visibility),
          ],
          child: MaterialApp(
            theme: khataLightTheme(),
            home: TradeFlow(
              db: db,
              sale: true,
              products: allProducts,
              initialProduct: pxRow,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();

      // Pixel 8 chip auto-selected; exact profit shown: Cost PKR 95,000 · Profit +PKR 15,000.
      final pxChip = t.widget<FilterChip>(
        find.widgetWithText(FilterChip, pxImei1),
      );
      expect(pxChip.selected, isTrue);
      expect(find.text('Cost PKR 95,000 · Profit +PKR 15,000'), findsOneWidget);

      // 2. Search by imei2 digits finds iPhone 13 (single grouped row with 2 chips).
      await t.enterText(find.byType(TextField).first, ipImei2.substring(8));
      await t.pumpAndSettle();
      expect(find.text('iPhone 13'), findsOneWidget);
      await t.tap(find.text('iPhone 13'));
      await t.pumpAndSettle();

      // Select the Used PTA chip on iPhone 13 (selling @ 95,000 vs cost 82,000 -> Profit +PKR 13,000).
      final usedChipFinder = find.widgetWithText(
        FilterChip,
        '$ipImei1 · Used · PTA',
      );
      expect(usedChipFinder, findsOneWidget);
      await t.drag(find.byType(ListView).first, const Offset(0, -300));
      await t.pumpAndSettle();
      await t.tap(usedChipFinder);
      await t.pumpAndSettle();
      expect(find.text('Cost PKR 82,000 · Profit +PKR 13,000'), findsOneWidget);

      // 3. Review sale -> TradeReviewSheet shows IMEIs and owner-only profit.
      await t.tap(find.widgetWithText(FilledButton, 'Review sale'));
      await t.pumpAndSettle();
      expect(find.textContaining('IMEI: $ipImei1'), findsOneWidget);
      expect(find.text('Cost PKR 82,000 · Profit +PKR 13,000'), findsWidgets);

      await t.tap(find.widgetWithText(FilledButton, 'Confirm sale'));
      await t.pumpAndSettle();
      expect(find.text('Sale saved'), findsOneWidget);

      // 4. Saved ReceiptCard prints IMEI1, IMEI2, Used · PTA ONLY on Used phone, and ZERO cost/profit/notes!
      expect(find.text('IMEI: $ipImei1'), findsOneWidget);
      expect(find.text('IMEI 2: $ipImei2'), findsOneWidget);
      expect(find.text('Used · PTA'), findsOneWidget);
      expect(find.text('IMEI: $pxImei1'), findsOneWidget);
      expect(find.textContaining('Box Pack'), findsNothing);
      expect(find.textContaining('Profit'), findsNothing);
      expect(find.textContaining('Cost'), findsNothing);
      expect(find.textContaining('82,000'), findsNothing);
      expect(
        find.textContaining('95,000'),
        findsWidgets,
      ); // Sale price of iPhone 13 (unit price + line amount)
      expect(find.textContaining('SECRET_BUY_NOTE_77'), findsNothing);
      await db.verifyLedger();

      // 5. Verify profitVisibilityProvider hidden state masks profit on TradeFlow.
      await t.pumpWidget(const SizedBox());
      final remainingProducts = await db.products();
      final ipRow = remainingProducts.singleWhere(
        (p) => p.read<String>('id') == ip13Id,
      );
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            profitVisibilityStoreProvider.overrideWithValue(
              _MemoryVisibility(visible: false),
            ),
          ],
          child: MaterialApp(
            theme: khataLightTheme(),
            home: TradeFlow(
              db: db,
              sale: true,
              products: remainingProducts,
              initialProduct: ipRow,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Cost •••• · Profit ••••'), findsOneWidget);
      expect(find.textContaining('88,000'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'ProductDetailPage displays in-stock IMEIs, CashPage Stock Loss picks IMEI chips, and ReturnOrReverseSheet handles IMEI returns + Return reason dropdown',
    (t) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.openShop('open', 'Al-Fajar Mobiles', 100000000, []);
      await db.addProduct(
        'Galaxy S24',
        'S24',
        'Phones',
        20000000,
        null,
        trackingMode: TrackingMode.imei,
      );
      final phone = (await db.products()).single;
      final phoneId = phone.read<String>('id');
      final imeiA = _validImei(501);
      final imeiB = _validImei(502);
      final imeiC = _validImei(503);

      await db.postTrade(
        operationId: 'buy-s24',
        sale: false,
        lines: [
          TradeLine(
            phoneId,
            3,
            17500000,
            imeiUnits: [
              ImeiUnitInput(
                imei1: imeiA,
                condition: ImeiCondition.used,
                ptaStatus: PtaStatus.nonPta,
              ),
              ImeiUnitInput(imei1: imeiB),
              ImeiUnitInput(imei1: imeiC),
            ],
          ),
        ],
      );

      final allProducts = await db.products();
      final updatedPhone = allProducts.single;

      // 1. ProductDetailPage shows all 3 in-stock IMEI units with condition/PTA and exact cost.
      await t.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: khataLightTheme(),
            home: ProductDetailPage(
              db: db,
              product: updatedPhone,
              products: allProducts,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('In-stock IMEI units (3)'), findsOneWidget);
      expect(find.text(imeiA), findsOneWidget);
      expect(find.text('Used · Non-PTA'), findsOneWidget);
      expect(find.text(imeiB), findsOneWidget);
      expect(find.text(imeiC), findsOneWidget);
      await t.pumpWidget(const SizedBox());

      // 2. CashPage Record Stock Loss for IMEI product uses chip picker and posts exact cost loss.
      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: CashPage(
            db: db,
            products: allProducts,
            initialProductId: phoneId,
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Select IMEI units (0/3)'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Quantity (pieces)'), findsNothing);
      await t.tap(find.textContaining(imeiC));
      await t.pumpAndSettle();
      await t.enterText(
        find.widgetWithText(TextField, 'Reason / note'),
        'Dropped in shop',
      );
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Review entry'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Confirm entry'));
      await t.pumpAndSettle();
      expect(find.text('Stock loss saved'), findsOneWidget);
      expect((await RedesignQueries(db).inStockImeiUnits(phoneId)).length, 2);
      await db.verifyLedger();
      await t.pumpWidget(const SizedBox());

      // 3. Sell imeiA & imeiB, then return imeiA via ReturnOrReverseSheet with dropdown.
      final unitsToSell = await RedesignQueries(db).inStockImeiUnits(phoneId);
      final saleId = await db.postTrade(
        operationId: 'sell-s24-pair',
        sale: true,
        lines: [
          TradeLine(
            phoneId,
            2,
            20000000,
            imeiUnitIds: [for (final u in unitsToSell) u.id],
          ),
        ],
      );

      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: TransactionDetailScreen(db: db, id: saleId),
        ),
      );
      await t.pumpAndSettle();

      // TransactionDetail shows sold IMEIs and owner-only exact sale profit (+PKR 50,000).
      expect(find.textContaining('IMEI: $imeiA'), findsOneWidget);
      expect(find.textContaining('IMEI: $imeiB'), findsOneWidget);
      expect(find.text('Profit'), findsOneWidget);

      await t.scrollUntilVisible(
        find.text('Return items'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(find.text('Return items'));
      await t.pumpAndSettle();

      // Select only imeiA chip (not raw qty stepper).
      final imeiAChip = find.widgetWithText(
        FilterChip,
        '$imeiA · Used · Non-PTA',
      );
      expect(imeiAChip, findsOneWidget);
      await t.tap(imeiAChip);
      await t.pumpAndSettle();

      // Dropdown test: 'Defective / faulty' hides custom text box; 'Other' reveals it.
      final dropdown = find.byType(DropdownButtonFormField<String>);
      await t.scrollUntilVisible(
        dropdown,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await t.tap(dropdown);
      await t.pumpAndSettle();
      await t.tap(find.text('Defective / faulty').last);
      await t.pumpAndSettle();
      expect(
        find.widgetWithText(TextField, 'Specify return reason'),
        findsNothing,
      );

      // Switch to 'Other' -> reveals text field, Confirm disabled until typed.
      await t.tap(dropdown);
      await t.pumpAndSettle();
      await t.tap(find.text('Other').last);
      await t.pumpAndSettle();
      final otherField = find.widgetWithText(
        TextField,
        'Specify return reason',
      );
      expect(otherField, findsOneWidget);
      final confirmBtn = find.widgetWithText(FilledButton, 'Confirm return');
      expect(t.widget<FilledButton>(confirmBtn).onPressed, isNull);

      await t.enterText(otherField, 'Speaker crackle');
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        confirmBtn,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await t.tap(confirmBtn);
      await t.pumpAndSettle();

      // imeiA is back IN_STOCK; imeiB remains SOLD.
      final backInStock = await RedesignQueries(db).inStockImeiUnits(phoneId);
      expect(backInStock.map((u) => u.imei1).toList(), [imeiA]);
      await db.verifyLedger();
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'NewTradeProductSheet supports IMEI toggle, Sell top-bar scan selects unit by imei2, and StockTab search/scan finds IMEI model',
    (t) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.openShop('open', 'Al-Fajar Mobiles', 100000000, []);

      // 1. Create an IMEI product inline via NewTradeProductSheet inside Buy flow.
      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: TradePage(db: db, sale: false, products: const []),
        ),
      );
      await t.pumpAndSettle();

      await t.enterText(find.byType(TextField).first, 'Infinix Hot 40');
      await t.pumpAndSettle();
      await t.tap(find.text("Add 'Infinix Hot 40' as new product"));
      await t.pumpAndSettle();

      // Switch Tracking from Quantity to IMEI and save.
      await t.scrollUntilVisible(
        find.widgetWithText(ChoiceChip, 'IMEI'),
        150,
        scrollable: find.byType(Scrollable).last,
      );
      await t.tap(find.widgetWithText(ChoiceChip, 'IMEI'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.widgetWithText(FilledButton, 'Add product'),
        150,
        scrollable: find.byType(Scrollable).last,
      );
      await t.tap(find.widgetWithText(FilledButton, 'Add product'));
      await t.pumpAndSettle();

      final created = (await db.products()).single;
      expect(created.read<String>('tracking_mode'), 'IMEI');
      final phoneId = created.read<String>('id');
      await t.pumpWidget(const SizedBox());

      // Seed 2 units, second having an imei2.
      final u1Imei1 = _validImei(601);
      final u2Imei1 = _validImei(602);
      final u2Imei2 = _validImei(603);
      await db.postTrade(
        operationId: 'buy-hot40',
        sale: false,
        lines: [
          TradeLine(
            phoneId,
            2,
            3000000,
            imeiUnits: [
              ImeiUnitInput(imei1: u1Imei1),
              ImeiUnitInput(imei1: u2Imei1, imei2: u2Imei2),
            ],
          ),
        ],
      );

      // 2. Top search bar scan icon in + Sell scans u2Imei2 -> adds grouped model row & selects u2 automatically.
      void Function(String)? emitCode;
      ImeiScannerSheet.testCameraViewBuilder = (context, onRawCode, torchOn) {
        emitCode = onRawCode;
        return const ColoredBox(color: Colors.black);
      };

      final allProducts = await db.products();
      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: TradePage(db: db, sale: true, products: allProducts),
        ),
      );
      await t.pumpAndSettle();

      await t.tap(find.byTooltip('Scan IMEI').first);
      await t.pumpAndSettle();
      emitCode!(u2Imei2);
      await t.pumpAndSettle();

      // Model added once; u2 chip selected, u1 chip unselected.
      expect(find.text('Infinix Hot 40'), findsOneWidget);
      expect(
        t.widget<FilterChip>(find.widgetWithText(FilterChip, u2Imei1)).selected,
        isTrue,
      );
      expect(
        t.widget<FilterChip>(find.widgetWithText(FilterChip, u1Imei1)).selected,
        isFalse,
      );
      await t.pumpWidget(const SizedBox());

      // 3. Stock tab search by imei2 digits & scan jump to ProductDetailPage inside ShopHome.
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            profitVisibilityStoreProvider.overrideWithValue(
              _MemoryVisibility(),
            ),
          ],
          child: const SmartKhataApp(),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Stock'));
      await t.pumpAndSettle();

      await t.enterText(
        find.widgetWithText(TextField, 'Search name, code, or IMEI'),
        u2Imei2.substring(9),
      );
      await t.pumpAndSettle();
      expect(find.text('Infinix Hot 40'), findsOneWidget);

      // Tap Stock scan button -> scans u1Imei1 -> opens ProductDetailPage directly.
      await t.tap(find.byTooltip('Scan IMEI'));
      await t.pumpAndSettle();
      emitCode!(u1Imei1);
      await t.pumpAndSettle();
      expect(find.text('In-stock IMEI units (2)'), findsOneWidget);
      expect(find.text(u1Imei1), findsOneWidget);
      expect(find.text('IMEI 2: $u2Imei2'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  for (final width in [320.0, 360.0]) {
    for (final scale in [1.0, 2.0]) {
      for (final dark in [false, true]) {
        testWidgets(
          'IMEI Buy, Sell, Scanner & ProductDetail stay overflow-free with >= 48dp targets at ${width.toInt()}dp, scale $scale, dark $dark',
          (t) async {
            t.view.physicalSize = Size(width, 800);
            t.view.devicePixelRatio = 1;
            t.platformDispatcher.textScaleFactorTestValue = scale;
            addTearDown(t.view.resetPhysicalSize);
            addTearDown(t.view.resetDevicePixelRatio);
            addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);

            final db = ShopDatabase.testing(NativeDatabase.memory());
            addTearDown(db.close);
            await db.openShop('open', 'Al-Fajar Mobiles', 50000000, []);
            await db.addProduct(
              'Samsung Galaxy A55 5G 256GB',
              'A55',
              'Phones',
              12500000,
              null,
              trackingMode: TrackingMode.imei,
            );
            final phoneId = (await db.products()).single.read<String>('id');
            await db.postTrade(
              operationId: 'buy-resp-imei',
              sale: false,
              lines: [
                TradeLine(
                  phoneId,
                  2,
                  10500000,
                  imeiUnits: [
                    ImeiUnitInput(
                      imei1: _validImei(701),
                      condition: ImeiCondition.used,
                      ptaStatus: PtaStatus.pta,
                    ),
                    ImeiUnitInput(imei1: _validImei(702)),
                  ],
                ),
              ],
            );
            final products = await db.products();
            final phone = products.single;
            final theme = dark ? khataDarkTheme() : khataLightTheme();

            // 1. ImeiScannerSheet responsive check.
            await t.pumpWidget(
              MaterialApp(
                theme: theme,
                home: ImeiScannerSheet(
                  continuous: true,
                  condition: ImeiCondition.used,
                  cameraViewBuilder: (context, onRawCode, torchOn) =>
                      const ColoredBox(color: Colors.black),
                ),
              ),
            );
            await t.pumpAndSettle();
            expect(t.takeException(), isNull);
            final flashBtn = find.byTooltip('Toggle flash');
            expect(
              t.getSize(flashBtn).height,
              greaterThanOrEqualTo(AppTokens.touch),
            );
            expect(
              t.getSize(flashBtn).width,
              greaterThanOrEqualTo(AppTokens.touch),
            );

            // 2. TradePage Buy IMEI responsive check.
            await t.pumpWidget(const SizedBox());
            await t.pumpWidget(
              MaterialApp(
                theme: theme,
                home: TradePage(
                  db: db,
                  sale: false,
                  products: products,
                  initialProduct: phone,
                ),
              ),
            );
            await t.pumpAndSettle();
            expect(t.takeException(), isNull);

            // 3. TradePage Sell IMEI responsive check.
            await t.pumpWidget(const SizedBox());
            await t.pumpWidget(
              MaterialApp(
                theme: theme,
                home: TradePage(
                  db: db,
                  sale: true,
                  products: products,
                  initialProduct: phone,
                ),
              ),
            );
            await t.pumpAndSettle();
            expect(t.takeException(), isNull);

            // 4. ProductDetailPage IMEI responsive check.
            await t.pumpWidget(const SizedBox());
            await t.pumpWidget(
              ProviderScope(
                overrides: [databaseProvider.overrideWithValue(db)],
                child: MaterialApp(
                  theme: theme,
                  home: ProductDetailPage(
                    db: db,
                    product: phone,
                    products: products,
                  ),
                ),
              ),
            );
            await t.pumpAndSettle();
            expect(t.takeException(), isNull);
            await t.pumpWidget(const SizedBox());
          },
        );
      }
    }
  }
}
