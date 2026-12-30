import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/appearance.dart';
import 'package:smart_khata_app/app/backup_page.dart';
import 'package:smart_khata_app/app/customer_receipt.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/more_tab.dart';
import 'package:smart_khata_app/app/redesign_models.dart';
import 'package:smart_khata_app/app/statement_card.dart';
import 'package:smart_khata_app/data/shop_database.dart';
import 'package:smart_khata_app/data/trade.dart';

Widget _wrap(Widget child) => ProviderScope(
  child: MaterialApp(theme: khataLightTheme(), home: child),
);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  testWidgets(
    'StatementCard renders shop, account, balance, and caps at 15 entries',
    (tester) async {
      final entries = [
        for (var i = 1; i <= 20; i++)
          StatementEntry(
            date: '2026-12-20',
            label: 'Sale S${i.toString().padLeft(3, '0')}',
            amountPaisa: 100000,
            summary: '1× Cable',
          ),
      ];
      final data = StatementData(
        shopName: 'Al-Fajar Mobiles',
        generatedDate: '2026-12-29',
        accountName: 'Ali Traders',
        phone: '0300 1234567',
        balancePaisa: 500000,
        entries: entries,
      );

      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: SingleChildScrollView(child: StatementCard(data: data)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Al-Fajar Mobiles'), findsOneWidget);
      expect(find.text('Ali Traders'), findsOneWidget);
      expect(find.text('0300 1234567'), findsOneWidget);
      expect(find.text('BALANCE DUE'), findsOneWidget);
      expect(find.text('Balance due: PKR 5,000'), findsNothing);
      expect(find.text('Sale S015'), findsOneWidget);
      expect(find.text('Sale S016'), findsNothing);
      expect(find.text('Statement by Smart Khata'), findsOneWidget);
    },
  );

  testWidgets(
    'StatementData.fromAccount strictly leaks zero cost, profit, freight, cash drawer, private note, or UUIDs',
    (tester) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);

      await db.addProduct('Demo Phone', 'PHN1', 'Phones', 5000000, 1);
      final prodId = (await db.products()).single.read<String>('id');
      // Opening drawer cash: PKR 77,777 (unique sentinel)
      await db.openShop(
        'op-open',
        'Raza Mobiles',
        7777700,
        [OpeningLine(prodId, 2, 3333300)], // Unit cost: PKR 33,333 (sentinel)
      );
      final aliId = await db.createAccount(
        name: 'Usman',
        phone: '0321 5556677',
        note: 'SECRET-PRIVATE-NOTE-99',
      );
      // Sell 1 @ PKR 50,000 -> Profit = 50,000 - 33,333 = 16,667 (sentinel)
      final saleId = await db.postTrade(
        operationId: 'op-secret-sale',
        sale: true,
        lines: [TradeLine(prodId, 1, 5000000)],
        note: 'INTERNAL-SALE-NOTE-88',
        accountId: aliId,
        paidPaisa: 1000000,
      );

      final account = (await db.getAccount(aliId))!;
      final history = await db.accountHistory(aliId);
      final data = StatementData.fromAccount(
        shopName: 'Raza Mobiles',
        account: account,
        history: history,
        generatedAt: DateTime.utc(2026, 12, 29, 10),
      );

      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: SingleChildScrollView(child: StatementCard(data: data)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final allText = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '')
          .join('\n');

      expect(allText, contains('Raza Mobiles'));
      expect(allText, contains('Usman'));
      expect(allText, contains('40,000')); // Balance due: 50,000 - 10,000
      // Privacy sentinels MUST NOT appear anywhere:
      expect(allText, isNot(contains('77,777'))); // drawer cash
      expect(allText, isNot(contains('33,333'))); // unit cost
      expect(allText, isNot(contains('16,667'))); // profit
      expect(allText, isNot(contains('SECRET-PRIVATE-NOTE-99')));
      expect(allText, isNot(contains('INTERNAL-SALE-NOTE-88')));
      expect(allText, isNot(contains(aliId)));
      expect(allText, isNot(contains(saleId)));
      expect(allText, isNot(contains(prodId)));
    },
  );

  testWidgets('UnitPriceText omits repeating PKR prefix', (tester) async {
    await tester.pumpWidget(
      _wrap(const Scaffold(body: UnitPriceText(quantity: 3, price: 33500))),
    );
    expect(find.text('3 × 335'), findsOneWidget);
    expect(find.textContaining('PKR'), findsNothing);
  });

  testWidgets('BackupPage moves Details behind InfoButton', (tester) async {
    final db = ShopDatabase.testing(NativeDatabase.memory());
    addTearDown(db.close);
    await db.openShop('op-open', 'Shop', 100000, const []);

    await tester.pumpWidget(_wrap(BackupPage(db: db, onReopen: () {})));
    await tester.pumpAndSettle();

    expect(find.byType(ExpansionTile), findsNothing);
    expect(find.byType(InfoButton), findsOneWidget);
    await tester.tap(find.byType(InfoButton));
    await tester.pumpAndSettle();
    expect(find.textContaining('limited to 100 MB'), findsOneWidget);
  });

  testWidgets(
    'SettingsPage Shop name dialog validates non-empty and renames shop',
    (tester) async {
      String? renamed;
      await tester.pumpWidget(
        _wrap(
          SettingsPage(
            business: 'Old Shop',
            onRenameShop: (name) async => renamed = name,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Old Shop'), findsOneWidget);
      expect(find.text('Currency'), findsNothing);
      expect(find.text('PKR'), findsNothing);
      expect(find.text('Full cash payment'), findsNothing);
      expect(find.text('Advanced'), findsNothing);

      await tester.tap(find.text('Shop name'));
      await tester.pumpAndSettle();

      // Blank validation
      await tester.enterText(find.byType(TextField), '   ');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a shop name.'), findsOneWidget);
      expect(renamed, isNull);

      // Valid rename
      await tester.enterText(find.byType(TextField), '  New Mobiles  ');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(renamed, 'New Mobiles');
      expect(find.text('New Mobiles'), findsOneWidget);
    },
  );

  testWidgets('About Smart Khata shows Currency and Time zone', (tester) async {
    await tester.pumpWidget(_wrap(MoreTab.aboutPage));
    await tester.pumpAndSettle();

    expect(find.text('Currency'), findsOneWidget);
    expect(find.text('PKR'), findsOneWidget);
    expect(find.text('Time zone'), findsOneWidget);
    expect(find.text('Asia/Karachi'), findsOneWidget);
  });

  testWidgets(
    'StatementCard settled state shows single status without duplicate pill',
    (tester) async {
      final data = const StatementData(
        shopName: 'Al-Fajar Mobiles',
        generatedDate: '2026-12-29',
        accountName: 'Zain',
        balancePaisa: 0,
        entries: [
          StatementEntry(
            date: '2026-12-28',
            label: 'Reversal',
            amountPaisa: -100000,
          ),
        ],
      );
      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: SingleChildScrollView(child: StatementCard(data: data)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('SETTLED'), findsOneWidget);
      expect(find.text('Settled'), findsNothing);
      expect(find.text('Reversal'), findsOneWidget);
    },
  );

  testWidgets(
    'ReceiptCard shows customer name, Paid, Balance due, and NEVER Paid in cash on partial and full udhaar',
    (tester) async {
      final partial = ReceiptData(
        shop: 'Al-Fajar Mobiles',
        number: 'S010',
        date: '2026-12-30',
        time: '10:30 AM',
        items: [
          ReceiptLine(
            name: 'Cable',
            quantity: 2,
            unitPrice: 50000,
            amount: 100000,
          ),
        ],
        total: 100000,
        cancelled: false,
        paidPaisa: 40000,
        accountName: 'Ali Traders',
      );
      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: SingleChildScrollView(child: ReceiptCard(data: partial)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Ali Traders'), findsOneWidget);
      expect(find.text('Paid'), findsOneWidget);
      expect(find.text('PKR 400'), findsOneWidget);
      expect(find.text('Balance due'), findsOneWidget);
      expect(find.text('PKR 600'), findsOneWidget);
      expect(find.text('Partial payment'), findsOneWidget);
      expect(find.text('Paid in cash'), findsNothing);
      expect(partial.text, isNot(contains('Paid in cash')));

      final fullUdhaar = ReceiptData(
        shop: 'Al-Fajar Mobiles',
        number: 'S011',
        date: '2026-12-30',
        time: '11:00 AM',
        items: [
          ReceiptLine(
            name: 'Charger',
            quantity: 1,
            unitPrice: 120000,
            amount: 120000,
          ),
        ],
        total: 120000,
        cancelled: false,
        paidPaisa: 0,
        accountName: 'Bilal Wholesale',
      );
      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: SingleChildScrollView(child: ReceiptCard(data: fullUdhaar)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bilal Wholesale'), findsOneWidget);
      expect(find.text('Paid'), findsOneWidget);
      expect(find.text('PKR 0'), findsOneWidget);
      expect(find.text('Balance due'), findsOneWidget);
      expect(find.text('On account'), findsOneWidget);
      expect(find.text('Paid in cash'), findsNothing);
      expect(fullUdhaar.text, isNot(contains('Paid in cash')));
    },
  );
}
