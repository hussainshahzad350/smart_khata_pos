import 'dart:io';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/customer_receipt.dart';
import 'package:smart_khata_app/app/trade_page.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/redesign_models.dart';
import 'package:smart_khata_app/app/redesign_widgets.dart';
import 'package:smart_khata_app/data/shop_database.dart';
import 'package:smart_khata_app/data/trade.dart';

import 'test_fonts.dart';

ReceiptData fixture(int count) => ReceiptData(
  shop: 'Smart shop',
  number: 'S001',
  date: '2026-11-07',
  time: '3:42 PM',
  items: [
    for (var i = 0; i < count; i++)
      ReceiptLine(
        name: 'Cable model ${i + 1}',
        quantity: 1,
        unitPrice: 125050,
        amount: 125050,
      ),
  ],
  total: 125050 * count,
  cancelled: false,
);

class FakeShare extends ReceiptShare {
  FakeShare(this.directory);
  final Directory directory;
  File? exported;
  Uint8List? png;
  bool? availableAtShare;
  String? sharedText;
  @override
  Future<File> temporaryPng(List<int> bytes) async {
    final f = File('${directory.path}/receipt.png');
    await f.writeAsBytes(bytes);
    return f;
  }

  @override
  Future<bool> image(File file) async {
    exported = file;
    availableAtShare = await file.exists();
    png = await file.readAsBytes();
    return true;
  }

  @override
  Future<void> text(String text) async {
    sharedText = text;
  }
}

void main() {
  setUpAll(() => loadTestFonts(includeIcons: false));
  for (final count in [1, 6]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'receipt $count items at 360dp and $scale scale is theme invariant',
        (t) async {
          t.view.physicalSize = const Size(360, 800);
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.resetPhysicalSize);
          addTearDown(t.view.resetDevicePixelRatio);
          final key = GlobalKey();
          Future<void> mount(ThemeData theme) async {
            await t.runAsync(() async {
              final asset = const AssetImage('assets/branding/ledger-mark.png');
              await rootBundle.load(asset.assetName);
            });
            await t.pumpWidget(
              MaterialApp(
                theme: theme,
                home: MediaQuery(
                  data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                  child: Scaffold(
                    body: SingleChildScrollView(
                      child: RepaintBoundary(
                        key: key,
                        child: ReceiptCard(data: fixture(count)),
                      ),
                    ),
                  ),
                ),
              ),
            );
            await t.pumpAndSettle();
          }

          await mount(khataLightTheme());
          await t.runAsync(() async {
            await precacheImage(
              const AssetImage('assets/branding/ledger-mark.png'),
              key.currentContext!,
            );
          });
          await t.pumpAndSettle();
          expect(t.getSize(find.byType(ReceiptCard)).width, 360);
          Future<List<int>?> pixels() => t.runAsync(() async {
            final image =
                await (key.currentContext!.findRenderObject()!
                        as RenderRepaintBoundary)
                    .toImage();
            final bytes = await image.toByteData();
            image.dispose();
            return bytes!.buffer.asUint8List();
          });

          final items = find.byType(AmountText);
          final total = t.getRect(items.last);
          final title = t.getRect(find.text('TOTAL'));
          for (var i = 0; i < count; i++) {
            expect(t.getRect(items.at(i)).right, closeTo(total.right, .01));
            expect(
              t.getRect(find.text('Cable model ${i + 1}')).left,
              closeTo(title.left, .01),
            );
          }
          final lightBytes = await pixels();

          await expectLater(
            find.byKey(key),
            matchesGoldenFile(
              'goldens/redesign_receipt_${count}_${scale.toInt()}.png',
            ),
          );
          await mount(khataDarkTheme());
          final darkBytes = await pixels();
          expect(darkBytes, lightBytes);
          expect(find.textContaining('profit'), findsNothing);
          expect(find.textContaining('cost'), findsNothing);
          expect(find.textContaining('stock'), findsNothing);
          expect(t.takeException(), isNull);
          await t.pumpWidget(const SizedBox());
        },
      );
    }
  }
  for (final dark in [false, true]) {
    testWidgets('line card reflows at 200 percent, dark $dark', (t) async {
      t.view.physicalSize = const Size(360, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final quantity = TextEditingController(text: '1'),
          price = TextEditingController(text: '1,250.50');
      addTearDown(quantity.dispose);
      addTearDown(price.dispose);
      await t.pumpWidget(
        MaterialApp(
          theme: dark ? khataDarkTheme() : khataLightTheme(),
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: Scaffold(
              body: SingleChildScrollView(
                child: LineItemCard(
                  name: 'Long product name with model and brand',
                  stock: 2,
                  sale: true,
                  total: 125050,
                  onRemove: () {},
                  quantity: QuantityStepper(
                    controller: quantity,
                    onChanged: (_) {},
                    onStep: (_) {},
                  ),
                  price: TextField(controller: price),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });
  }
  testWidgets(
    'image/text share use safe content, delete PNG, and disable after cancellation',
    (t) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      final directory = (await t.runAsync(
        () => Directory.systemTemp.createTemp('khata-receipt-test'),
      ))!;
      addTearDown(() => directory.delete(recursive: true));
      final fake = FakeShare(directory);
      await db.addProduct('Cable', 'C', '', 20000, null);
      final id = (await db.products()).single.read<String>('id');
      await db.openShop('open', 'Shop', 100000, [OpeningLine(id, 2, 10000)]);
      final sale = await db.postTrade(
        operationId: 'sale',
        sale: true,
        lines: [TradeLine(id, 1, 20000)],
        note: 'PRIVATE',
        reference: 'INTERNAL',
      );
      await t.pumpWidget(
        ProviderScope(
          overrides: [receiptShareProvider.overrideWithValue(fake)],
          child: MaterialApp(
            home: ReceiptScreen(db: db, transactionId: sale),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Share receipt'));
      for (var i = 0; i < 100; i++) {
        await t.pumpAndSettle();
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        if (fake.exported != null &&
            await t.runAsync(() => fake.exported!.exists()) == false) {
          break;
        }
      }
      await t.pumpAndSettle();
      expect(fake.exported, isNotNull);
      expect(fake.availableAtShare, isTrue);
      expect(fake.png!.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
      expect(ByteData.sublistView(fake.png!).getUint32(16), 1224);
      expect(await t.runAsync(() => fake.exported!.exists()), isFalse);
      await t.tap(find.text('Share as text'));
      await t.pumpAndSettle();
      expect(fake.sharedText, contains('Receipt S001'));
      expect(fake.sharedText, isNot(contains('PRIVATE')));
      expect(fake.sharedText, isNot(contains('INTERNAL')));
      await db.cancelLatest(
        operationId: 'cancel',
        originalId: sale,
        reason: 'Wrong entry',
      );
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(
        MaterialApp(
          home: ReceiptScreen(db: db, transactionId: sale),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Cancelled'), findsOneWidget);
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Share receipt'),
            )
            .onPressed,
        isNull,
      );
      await t.pumpWidget(const SizedBox());
    },
  );
  for (final dark in [false, true]) {
    for (final sale in [false, true]) {
      testWidgets(
        'saved screen actions at 200 percent, sale $sale dark $dark',
        (t) async {
          t.view.physicalSize = const Size(360, 800);
          t.view.devicePixelRatio = 1;
          t.platformDispatcher.textScaleFactorTestValue = 2;
          addTearDown(t.view.resetPhysicalSize);
          addTearDown(t.view.resetDevicePixelRatio);
          addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
          final db = ShopDatabase.testing(NativeDatabase.memory());
          addTearDown(db.close);
          await db.addProduct('Cable', 'C', '', 20000, null);
          final id = (await db.products()).single.read<String>('id');
          await db.openShop('open', 'Shop', 100000, [
            OpeningLine(id, 3, 10000),
          ]);
          final purchase = await db.postTrade(
            operationId: 'buy',
            sale: false,
            lines: [TradeLine(id, 1, 10000)],
          );
          final sold = await db.postTrade(
            operationId: 'sell',
            sale: true,
            lines: [TradeLine(id, 1, 20000)],
            note: 'PRIVATE',
            reference: 'INTERNAL',
          );
          await t.pumpWidget(
            MaterialApp(
              theme: dark ? khataDarkTheme() : khataLightTheme(),
              home: TradeSavedPage(
                db: db,
                sale: sale,
                id: sale ? sold : purchase,
              ),
            ),
          );
          await t.pumpAndSettle();
          expect(
            find.text(sale ? 'New sale' : 'New purchase').hitTestable(),
            findsOneWidget,
          );
          expect(find.text('Done').hitTestable(), findsOneWidget);
          expect(
            find.byType(ReceiptCard),
            sale ? findsOneWidget : findsNothing,
          );
          expect(find.textContaining('PRIVATE'), findsNothing);
          expect(find.textContaining('INTERNAL'), findsNothing);
          if (sale) {
            expect(find.text('Share receipt').hitTestable(), findsOneWidget);
            expect(find.text('Share as text').hitTestable(), findsOneWidget);
            await t.tap(find.text('Share receipt'));
            await t.pumpAndSettle();
            expect(find.byType(ReceiptScreen), findsNothing);
            expect(find.byType(TradeSavedPage), findsOneWidget);
          }
          expect(t.takeException(), isNull);
          await t.pumpWidget(const SizedBox());
        },
      );
    }
  }
  testWidgets(
    'receipt screen fits 320dp without clipping, has 48dp text share button, and separates error copy from Retry',
    (t) async {
      t.view.physicalSize = const Size(320, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.addProduct('Cable', 'C', '', 20000, null);
      final id = (await db.products()).single.read<String>('id');
      await db.openShop('open', 'Shop', 100000, [OpeningLine(id, 2, 10000)]);
      final sale = await db.postTrade(
        operationId: 'sale',
        sale: true,
        lines: [TradeLine(id, 1, 20000)],
      );
      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: ReceiptScreen(db: db, transactionId: sale),
        ),
      );
      await t.pumpAndSettle();
      final preview = t.getRect(find.byType(ReceiptCard));
      expect(preview.left, greaterThanOrEqualTo(0));
      expect(preview.right, lessThanOrEqualTo(320));
      expect(
        t.getSize(find.widgetWithText(TextButton, 'Share as text')).height,
        greaterThanOrEqualTo(AppTokens.touch),
      );
      expect(t.takeException(), isNull);
      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: ReceiptScreen(db: db, transactionId: 'missing-id'),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Could not load receipt.'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Retry'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'TradeSavedPage Purchase uses SectionCard with TradeReviewItem, Unicode multiply, Freight and Total',
    (t) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.addProduct('Cable', 'C', '', 20000, null);
      final id = (await db.products()).single.read<String>('id');
      await db.openShop('open', 'Shop', 200000, []);
      final purchase = await db.postTrade(
        operationId: 'buy-saved',
        sale: false,
        lines: [TradeLine(id, 3, 10000)],
        freight: 2500,
      );
      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: TradeSavedPage(db: db, sale: false, id: purchase),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byType(SectionCard), findsOneWidget);
      expect(find.text('Cable\u00a0×\u00a03'), findsOneWidget);
      expect(find.text('Cable x 3'), findsNothing);
      final freightRow = t.widget<MoneyRow>(
        find
            .ancestor(of: find.text('Freight'), matching: find.byType(MoneyRow))
            .first,
      );
      expect(freightRow.amount, 2500);
      expect(freightRow.rowCurrency, isTrue);
      final totalRow = t.widget<MoneyRow>(
        find
            .ancestor(of: find.text('Total'), matching: find.byType(MoneyRow))
            .first,
      );
      expect(totalRow.amount, 32500);
      expect(totalRow.rowCurrency, isTrue);
      expect(find.text('Paid in cash'), findsOneWidget);
      final newPurchaseRect = t.getRect(
        find.widgetWithText(OutlinedButton, 'New purchase'),
      );
      final doneRect = t.getRect(find.widgetWithText(TextButton, 'Done'));
      expect(doneRect.top - newPurchaseRect.bottom, greaterThanOrEqualTo(8));
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'TradeSavedPage Sale fits 320dp at $scale scale without nested scroll and spaces footer actions',
      (t) async {
        t.view.physicalSize = const Size(320, 800);
        t.view.devicePixelRatio = 1;
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        final db = ShopDatabase.testing(NativeDatabase.memory());
        addTearDown(db.close);
        await db.addProduct('Cable', 'C', '', 20000, null);
        final id = (await db.products()).single.read<String>('id');
        await db.openShop('open', 'Shop', 100000, [OpeningLine(id, 3, 10000)]);
        final sold = await db.postTrade(
          operationId: 'sell-320',
          sale: true,
          lines: [TradeLine(id, 1, 20000)],
        );
        await t.pumpWidget(
          MaterialApp(
            theme: khataLightTheme(),
            home: TradeSavedPage(db: db, sale: true, id: sold),
          ),
        );
        await t.pumpAndSettle();
        final cardRect = t.getRect(find.byType(ReceiptCard));
        expect(cardRect.left, greaterThanOrEqualTo(0));
        expect(cardRect.right, lessThanOrEqualTo(320));
        expect(find.byType(SingleChildScrollView), findsOneWidget);
        final shareRect = t.getRect(
          find.widgetWithText(FilledButton, 'Share receipt'),
        );
        final newSaleRect = t.getRect(
          find.widgetWithText(OutlinedButton, 'New sale'),
        );
        final doneRect = t.getRect(find.widgetWithText(TextButton, 'Done'));
        expect(newSaleRect.top - shareRect.bottom, greaterThanOrEqualTo(8));
        expect(doneRect.top - newSaleRect.bottom, greaterThanOrEqualTo(8));
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
}
