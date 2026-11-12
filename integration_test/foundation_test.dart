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
  final startedAt = DateTime.now().toUtc();
  if (const bool.fromEnvironment('STANDALONE_DEVICE_TEST')) {
    unawaited(
      binding.allTestsPassed.future.then((passed) async {
        final directory = await getApplicationDocumentsDirectory();
        await File('${directory.path}/phase1-device-result.json').writeAsString(
          jsonEncode({
            'passed': passed,
            'startedAtUtc': startedAt.toIso8601String(),
            'completedAtUtc': DateTime.now().toUtc().toIso8601String(),
            'failures': binding.failureMethodsDetails
                .map(
                  (failure) => {
                    'test': failure.methodName,
                    'details': failure.details,
                  },
                )
                .toList(),
          }),
          flush: true,
        );
      }),
    );
  }

  testWidgets(
    'Android opening setup persists through database restart',
    (tester) async {
      // A separate app-private database keeps this test away from live records.
      final databaseName =
          'phase1_test_${DateTime.now().microsecondsSinceEpoch}';
      var db = ShopDatabase(name: databaseName);
      try {
        await db.addProduct('USB Mouse', 'M01', 'Accessories', 70000, 2);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: const SmartKhataApp(),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Opening setup'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(TextField).at(0),
          'Existing shop test',
        );
        await tester.enterText(find.byType(TextField).at(1), '40000');
        await tester.enterText(find.byType(TextField).at(2), '20');
        await tester.enterText(find.byType(TextField).at(3), '500');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Review opening balances'),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Review opening balances'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Opening capital: PKR 50,000.00'),
          findsOneWidget,
        );
        await tester.tap(find.text('Confirm opening'));
        await tester.pumpAndSettle();
        expect(await db.cash(), 4000000);
        expect(await db.stock(), 1000000);
        await tester.pumpWidget(const SizedBox());
        await db.close();

        db = ShopDatabase(name: databaseName);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: const SmartKhataApp(),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Set up your shop'), findsNothing);
        expect(find.text('PKR 40,000.00'), findsOneWidget);
        expect(await db.stock(), 1000000);
        expect((await db.history()).length, 1);
        if (const bool.fromEnvironment('CAPTURE_PREVIEWS')) {
          await binding.convertFlutterSurfaceToImage();
          await tester.pumpAndSettle();
          final bytes = await binding.takeScreenshot('phase1-home');
          final directory = await getApplicationDocumentsDirectory();
          await File('${directory.path}/phase1-home.png').writeAsBytes(bytes);
        }
        await tester.tap(find.widgetWithText(NavigationDestination, 'Stock'));
        await tester.pumpAndSettle();
        expect(find.text('USB Mouse'), findsOneWidget);
        expect(find.textContaining('20 pieces'), findsOneWidget);
        if (const bool.fromEnvironment('CAPTURE_PREVIEWS')) {
          final bytes = await binding.takeScreenshot('phase1-stock');
          final directory = await getApplicationDocumentsDirectory();
          await File('${directory.path}/phase1-stock.png').writeAsBytes(bytes);
        }
        await tester.pumpWidget(const SizedBox());
      } finally {
        await db.close();
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
