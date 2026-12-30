import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/account_detail_page.dart';
import 'package:smart_khata_app/app/accounts_page.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/home_redesign.dart';
import 'package:smart_khata_app/app/more_tab.dart';
import 'package:smart_khata_app/app/receive_pay_sheet.dart';
import 'package:smart_khata_app/app/redesign_models.dart';
import 'package:smart_khata_app/data/shop_database.dart';

Widget _wrap(
  Widget child, {
  double textScale = 1.0,
  TextDirection dir = TextDirection.ltr,
}) => ProviderScope(
  child: MaterialApp(
    theme: khataLightTheme(),
    home: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: Directionality(textDirection: dir, child: child),
    ),
  ),
);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late ShopDatabase db;

  setUp(() async {
    db = ShopDatabase.testing(NativeDatabase.memory());
    await db.openShop(
      'op-open',
      'Smart Khata Test',
      100000,
      const [],
    ); // PKR 1,000 cash
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets(
    'More -> Accounts opens AccountsPage and adds accounts with and without phone',
    (tester) async {
      var accountsOpened = false;
      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: MoreTab(
              lastBackup: null,
              onBackup: () {},
              onReports: () {},
              onSettings: () {},
              onAbout: () {},
              onAccounts: () => accountsOpened = true,
            ),
          ),
        ),
      );

      expect(find.text('Accounts'), findsOneWidget);
      await tester.tap(find.text('Accounts'));
      await tester.pumpAndSettle();
      expect(accountsOpened, isTrue);

      await tester.pumpWidget(
        _wrap(AccountsPage(db: db, shopName: 'Smart Khata Test')),
      );
      await tester.pumpAndSettle();

      // Empty state copy & single-row chips
      expect(find.text('No accounts yet'), findsOneWidget);
      expect(
        find.text('Add a customer or supplier to track udhaar.'),
        findsOneWidget,
      );
      expect(find.text('To get'), findsOneWidget);
      expect(find.text('To give'), findsOneWidget);

      // Add account WITH phone + collapsed opening balance "They owe me"
      await tester.tap(find.text('Add account'));
      await tester.pumpAndSettle();
      expect(find.text('Opening balance'), findsNothing);
      expect(find.text('They owe me'), findsNothing);
      await tester.enterText(
        find.widgetWithText(TextField, 'Name *'),
        'Ali Traders',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Phone (optional)'),
        '0300 1234567',
      );
      await tester.tap(find.text('Add opening balance'));
      await tester.pumpAndSettle();
      expect(find.text('They owe me'), findsNothing);
      await tester.enterText(
        find.widgetWithText(TextField, 'Opening balance'),
        '500',
      );
      await tester.pumpAndSettle();
      expect(find.text('They owe me'), findsOneWidget);
      await tester.tap(find.text('Save account'));
      await tester.pumpAndSettle();

      expect(find.text('Ali Traders'), findsOneWidget);
      expect(find.text('0300 1234567'), findsOneWidget);
      expect(find.text('PKR 500'), findsWidgets);

      // Add account WITHOUT phone
      await tester.tap(find.text('Add account'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Name *'),
        'Bilal Wholesale',
      );
      await tester.tap(find.text('Save account'));
      await tester.pumpAndSettle();

      expect(find.text('Bilal Wholesale'), findsOneWidget);
      expect(find.text('Settled'), findsWidgets);
    },
  );

  testWidgets(
    'Receive sheet shows customer advance warning without capping overpayment',
    (tester) async {
      final aliId = await db.createAccount(
        name: 'Ali',
        openingBalancePaisa: 50000,
      ); // PKR 500
      final ali = (await db.getAccount(aliId))!;

      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showReceivePaySheet(
                  context,
                  db: db,
                  receive: true,
                  account: ali,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextField, 'Amount *'), '800');
      await tester.pumpAndSettle();

      expect(
        find.text('PKR 300 will be saved as customer advance.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Confirm receive'));
      await tester.pumpAndSettle();

      expect(await db.accountBalance(aliId), -30000);
    },
  );

  testWidgets('Pay sheet shows insufficient cash error and disables confirm', (
    tester,
  ) async {
    final bilalId = await db.createAccount(
      name: 'Bilal',
      openingBalancePaisa: -200000,
    );
    final bilal = (await db.getAccount(bilalId))!;

    await tester.pumpWidget(
      _wrap(
        Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showReceivePaySheet(
                context,
                db: db,
                receive: false,
                account: bilal,
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    // Drawer cash is PKR 1,000; try paying PKR 1,500.
    await tester.enterText(find.widgetWithText(TextField, 'Amount *'), '1500');
    await tester.pumpAndSettle();

    expect(find.text('Not enough cash. Available PKR 1,000'), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Confirm pay'),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets(
    'Home shows To receive and To pay balance cards and stacks vertically at 2.0x text scale without overflow',
    (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var received = false;
      var paid = false;
      final snap = HomeSnapshot(
        cash: 100000,
        sales: 0,
        profit: 0,
        stock: 0,
        activity: [],
      );

      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: HomeRedesign(
              snapshot: snap,
              receivables: 50000,
              payables: 20000,
              onReports: () {},
              onSell: () {},
              onBuy: () {},
              onReceive: () => received = true,
              onPay: () => paid = true,
              onHistory: () {},
              onEntry: (_) {},
            ),
          ),
          textScale: 2.0,
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final receiveRect = tester.getRect(find.text('To receive'));
      final payRect = tester.getRect(find.text('To pay'));
      expect(payRect.top, greaterThan(receiveRect.bottom));

      await tester.tap(find.text('To receive'));
      await tester.tap(find.text('To pay'));
      expect(received, isTrue);
      expect(paid, isTrue);
    },
  );

  testWidgets(
    'AccountDetailPage shows non-zero balance warning when archiving',
    (tester) async {
      final aliId = await db.createAccount(
        name: 'Ali',
        phone: '03001234567',
        openingBalancePaisa: 50000,
      );

      await tester.pumpWidget(
        _wrap(
          AccountDetailPage(
            db: db,
            accountId: aliId,
            shopName: 'Smart Khata Test',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('WhatsApp reminder'), findsOneWidget);

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Archive'));
      await tester.pumpAndSettle();

      expect(find.text('Archive account with balance?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Archive'));
      await tester.pumpAndSettle();

      expect((await db.getAccount(aliId))!.active, isFalse);
      expect(
        find.text('Archived with open balance of PKR 500.'),
        findsOneWidget,
      );
    },
  );
}
