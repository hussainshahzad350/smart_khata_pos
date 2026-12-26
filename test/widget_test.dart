import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/app.dart';
import 'package:smart_khata_app/data/shop_database.dart';

void main() {
  testWidgets(
    'existing shop setup reviews and posts cash plus existing stock',
    (tester) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await tester.runAsync(() async {
        await db.addProduct('USB Mouse', 'M01', 'Accessories', 70000, 2);
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: const SmartKhataApp(),
        ),
      );
      await tester.runAsync(() async {
        await db.isOpen();
      });
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Set up my shop'));
      await tester.tap(find.text('Set up my shop'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), 'Existing shop');
      await tester.enterText(find.byType(TextField).at(1), '40000');
      await tester.enterText(find.byType(TextField).at(2), '20');
      await tester.enterText(find.byType(TextField).at(3), '500');
      await tester.scrollUntilVisible(
        find.text('Review opening balances'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Review opening balances'));
      await tester.pumpAndSettle();
      expect(find.text('PKR 50,000'), findsWidgets);
      expect(await db.isOpen(), false);
      await tester.tap(find.text('Confirm opening'));
      await tester.pumpAndSettle();
      expect(await db.cash(), 4000000);
      expect(await db.stock(), 1000000);
      expect(find.text('Set up your shop'), findsNothing);
      expect(find.text('PKR 40,000'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('all foundation destinations fit at 360 dp with doubled text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final db = ShopDatabase.testing(NativeDatabase.memory());
    addTearDown(db.close);
    await db.openShop('layout-opening', 'Layout test', 5000000, []);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const SmartKhataApp(),
      ),
    );
    await tester.pumpAndSettle();
    for (final destination in ['Stock', 'Cash', 'History', 'More', 'Home']) {
      await tester.tap(find.widgetWithText(NavigationDestination, destination));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: destination);
    }
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('opening form fits a 360 dp phone with 200 percent text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = ShopDatabase.testing(NativeDatabase.memory());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: const OpeningPage(products: []),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Review opening balances'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await db.close();
  });
  testWidgets('fresh shop guides setup without posting suggested capital', (
    tester,
  ) async {
    final db = ShopDatabase.testing(NativeDatabase.memory());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const SmartKhataApp(),
      ),
    );
    await tester.runAsync(() async {
      await db.isOpen();
    });
    await tester.pumpAndSettle();
    expect(find.text('Stock, sales and cash.\nAlways clear.'), findsOneWidget);
    expect(await db.isOpen(), false);
    await tester.ensureVisible(find.text('Set up my shop'));
    await tester.tap(find.text('Set up my shop'));
    await tester.pumpAndSettle();
    expect(find.text('Opening cash (PKR)'), findsOneWidget);
    expect(find.text('50000'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets(
    '3-day stale backup cadence drives More tab Badge, Backup due chip, and Home reminder',
    (tester) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.openShop('open-cadence', 'Cadence Shop', 100000, []);

      final twoDaysAgo = DateTime.now()
          .toUtc()
          .subtract(const Duration(days: 2))
          .toIso8601String();
      await db.customStatement('UPDATE settings SET last_backup_at_utc=?', [
        twoDaysAgo,
      ]);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: const SmartKhataApp(),
        ),
      );
      await tester.pumpAndSettle();
      final moreDestFresh = tester.widget<NavigationDestination>(
        find.widgetWithText(NavigationDestination, 'More'),
      );
      expect((moreDestFresh.icon as Badge).isLabelVisible, isFalse);
      expect(find.textContaining('Backup overdue'), findsNothing);
      await tester.tap(find.widgetWithText(NavigationDestination, 'More'));
      await tester.pumpAndSettle();
      expect(find.text('Backup due'), findsNothing);
      await tester.pumpWidget(const SizedBox());

      final threeDaysAgo = DateTime.now()
          .toUtc()
          .subtract(const Duration(days: 3))
          .toIso8601String();
      await db.customStatement('UPDATE settings SET last_backup_at_utc=?', [
        threeDaysAgo,
      ]);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: const SmartKhataApp(),
        ),
      );
      await tester.pumpAndSettle();
      final moreDestOverdue = tester.widget<NavigationDestination>(
        find.widgetWithText(NavigationDestination, 'More'),
      );
      expect((moreDestOverdue.icon as Badge).isLabelVisible, isTrue);
      expect(
        find.text('Backup overdue. Last backup 3 days ago'),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(NavigationDestination, 'More'));
      await tester.pumpAndSettle();
      expect(find.text('Backup due'), findsOneWidget);
      expect(find.text('Appearance and shop info'), findsOneWidget);
      expect(find.text('Shop name and preferences'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
