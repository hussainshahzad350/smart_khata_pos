import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:smart_khata_app/app/app.dart';
import 'package:smart_khata_app/data/shop_database.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final started = DateTime.now().toUtc();
  unawaited(
    binding.allTestsPassed.future.then((passed) async {
      final directory = await getApplicationDocumentsDirectory();
      await File('${directory.path}/phase2-device-result.json').writeAsString(
        jsonEncode({
          'passed': passed,
          'startedAtUtc': started.toIso8601String(),
          'completedAtUtc': DateTime.now().toUtc().toIso8601String(),
          'failures': binding.failureMethodsDetails
              .map((f) => {'test': f.methodName, 'details': f.details})
              .toList(),
        }),
        flush: true,
      );
    }),
  );
  testWidgets(
    'purchase and sale on Android survive database reopen',
    (tester) async {
      final name = 'phase2_test_${DateTime.now().microsecondsSinceEpoch}';
      var db = ShopDatabase(name: name);
      try {
        await db.addProduct('USB Mouse', 'M01', 'Accessories', 70000, 2);
        await db.openShop('open', 'Device test', 5000000, []);
        Future<void> mount() async {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [databaseProvider.overrideWithValue(db)],
              child: const SmartKhataApp(),
            ),
          );
          await tester.pumpAndSettle();
        }

        Future<void> trade(bool sale) async {
          await tester.scrollUntilVisible(
            find.text(sale ? 'Sell' : 'Buy'),
            150,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.tap(find.text(sale ? 'Sell' : 'Buy'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Add product'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('USB Mouse'));
          await tester.pumpAndSettle();
          await tester.enterText(
            find.widgetWithText(TextField, 'Quantity (pieces)'),
            sale ? '5' : '20',
          );
          await tester.enterText(
            find.widgetWithText(
              TextField,
              sale ? 'Sale price per piece (PKR)' : 'Cost per piece (PKR)',
            ),
            sale ? '700' : '500',
          );
          FocusManager.instance.primaryFocus?.unfocus();
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(
            find.text('Review and save'),
            150,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.tap(find.text('Review and save'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Confirm'));
          await tester.pumpAndSettle();
        }

        await mount();
        await trade(false);
        await trade(true);
        expect(await db.cash(), 4350000);
        expect(await db.stock(), 750000);
        expect((await db.totals()).profit, 100000);
        await tester.pumpWidget(const SizedBox());
        await db.close();
        db = ShopDatabase(name: name);
        await mount();
        expect(await db.cash(), 4350000);
        expect((await db.history()).length, 3);
        expect(find.text('PKR 43,500.00'), findsOneWidget);
        await binding.convertFlutterSurfaceToImage();
        await tester.pumpAndSettle();
        final bytes = await binding.takeScreenshot('phase2-home');
        final directory = await getApplicationDocumentsDirectory();
        await File('${directory.path}/phase2-home.png').writeAsBytes(bytes);
        await tester.tap(find.widgetWithText(NavigationDestination, 'Stock'));
        await tester.pumpAndSettle();
        expect(find.textContaining('15 pieces'), findsOneWidget);
        await tester.tap(find.text('USB Mouse'));
        await tester.pumpAndSettle();
        expect(find.textContaining('SALE'), findsOneWidget);
        expect(find.textContaining('PURCHASE'), findsOneWidget);
      } finally {
        await tester.pumpWidget(const SizedBox());
        await db.close();
      }
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
