import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/app.dart';
import 'package:smart_khata_app/app/backup_page.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/welcome_page.dart';
import 'package:smart_khata_app/data/shop_database.dart';

void main() {
  for (final dark in [false, true]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'welcome actions remain reachable at 360dp, scale $scale, dark $dark',
        (tester) async {
          tester.view.physicalSize = const Size(360, 800);
          tester.view.devicePixelRatio = 1;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          var setups = 0, restores = 0;
          await tester.pumpWidget(
            MaterialApp(
              theme: dark ? khataDarkTheme() : khataLightTheme(),
              home: WelcomePage(
                onSetup: () => setups++,
                onRestore: () => restores++,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.ensureVisible(find.text('Set up my shop'));
          await tester.tap(find.text('Set up my shop'));
          await tester.ensureVisible(find.text('Restore backup'));
          await tester.tap(find.text('Restore backup'));
          expect(setups, 1);
          expect(restores, 1);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets(
    'welcome restore opens verified backup flow without posting an opening',
    (tester) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: const SmartKhataApp(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Restore backup'));
      await tester.tap(find.text('Restore backup'));
      await tester.pumpAndSettle();
      expect(find.byType(BackupPage), findsOneWidget);
      expect(await db.isOpen(), isFalse);
      expect(await db.history(), isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('existing ledger bypasses welcome and keeps balances', (
    tester,
  ) async {
    final db = ShopDatabase.testing(NativeDatabase.memory());
    addTearDown(db.close);
    await db.openShop('opening', 'Existing shop', 1234500, []);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const SmartKhataApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(WelcomePage), findsNothing);
    expect(find.text('Existing shop'), findsOneWidget);
    expect(await db.cash(), 1234500);
    expect((await db.history()).length, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'opening can add existing-stock products without losing entered cash',
    (tester) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: khataLightTheme(),
            home: const OpeningPage(products: []),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField).at(0), 'My shop');
      await tester.enterText(find.byType(TextField).at(1), '12000');
      await tester.tap(find.text('Add product for existing stock'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), 'USB Cable');
      await tester.ensureVisible(find.text('Save product'));
      await tester.tap(find.text('Save product'));
      await tester.pumpAndSettle();
      expect(find.text('USB Cable'), findsOneWidget);
      expect(find.text('My shop'), findsOneWidget);
      expect(find.text('12,000'), findsOneWidget);
      expect(await db.isOpen(), isFalse);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
