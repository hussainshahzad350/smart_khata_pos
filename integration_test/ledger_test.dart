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
import 'package:smart_khata_app/data/trade.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final started = DateTime.now().toUtc();
  unawaited(
    binding.allTestsPassed.future.then((passed) async {
      final dir = await getApplicationDocumentsDirectory();
      await File('${dir.path}/phase3-device-result.json').writeAsString(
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
    'Android cash entries, cancellation and reports persist',
    (tester) async {
      final name = 'phase3_test_${DateTime.now().microsecondsSinceEpoch}';
      var db = ShopDatabase(name: name);
      try {
        await db.addProduct('USB Mouse', 'M', '', 70000, null);
        final product = (await db.products()).single.read<String>('id');
        await db.openShop('open', 'Test shop', 5000000, []);
        await db.postTrade(
          operationId: 'buy',
          sale: false,
          lines: [TradeLine(product, 20, 50000)],
        );
        await db.postTrade(
          operationId: 'sale',
          sale: true,
          lines: [TradeLine(product, 5, 70000)],
        );
        Future<void> mount() async {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [databaseProvider.overrideWithValue(db)],
              child: const SmartKhataApp(),
            ),
          );
          await tester.pumpAndSettle();
        }

        Future<void> entry(String label, String amount) async {
          await tester.tap(find.widgetWithText(NavigationDestination, 'Cash'));
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(
            find.text(label),
            150,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.tap(find.text(label));
          await tester.pumpAndSettle();
          await tester.enterText(
            find.widgetWithText(TextField, 'Amount (PKR)'),
            amount,
          );
          await tester.enterText(
            find.widgetWithText(TextField, 'Category'),
            'Shop',
          );
          await tester.enterText(
            find.widgetWithText(TextField, 'Reason / note'),
            'Device check',
          );
          FocusManager.instance.primaryFocus?.unfocus();
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(
            find.text('Review entry'),
            150,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.tap(find.text('Review entry'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Confirm entry'));
          await tester.pumpAndSettle();
        }

        await mount();
        await entry('Record expense', '200');
        await entry('Owner withdrawal', '500');
        expect(await db.cash(), 4280000);
        expect(await db.stock(), 750000);
        expect((await db.report()).profit, 80000);
        await tester.tap(find.widgetWithText(NavigationDestination, 'History'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('WITHDRAWAL'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel entry'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Cancellation reason'),
          'Wrong withdrawal',
        );
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Confirm cancellation'));
        await tester.pumpAndSettle();
        expect(await db.cash(), 4330000);
        expect((await db.report()).profit, 80000);
        await tester.tap(find.widgetWithText(NavigationDestination, 'More'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Reports'));
        await tester.pumpAndSettle();
        expect(find.text('Accessory sales'), findsOneWidget);
        await binding.convertFlutterSurfaceToImage();
        await tester.pumpAndSettle();
        final bytes = await binding.takeScreenshot('phase3-report');
        final dir = await getApplicationDocumentsDirectory();
        await File('${dir.path}/phase3-report.png').writeAsBytes(bytes);
        await tester.pumpWidget(const SizedBox());
        await db.close();
        db = ShopDatabase(name: name);
        await mount();
        expect(await db.cash(), 4330000);
        expect((await db.history()).length, 6);
        await db.verifyLedger();
      } finally {
        await tester.pumpWidget(const SizedBox());
        await db.close();
      }
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
