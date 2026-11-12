import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:smart_khata_app/app/app.dart';
import 'package:smart_khata_app/app/appearance.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/welcome_page.dart';
import 'package:smart_khata_app/data/shop_database.dart';

class PreviewAppearance extends AppearanceStore {
  ThemeMode mode = ThemeMode.light;
  @override
  Future<ThemeMode> read() async => mode;
  @override
  Future<void> write(ThemeMode value) async {
    mode = value;
  }
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final started = DateTime.now().toUtc();
  unawaited(
    binding.allTestsPassed.future.then((passed) async {
      final dir = await getApplicationDocumentsDirectory();
      await File('${dir.path}/branding-device-result.json').writeAsString(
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
  testWidgets('branding and onboarding use an isolated ledger', (tester) async {
    final dir = await getApplicationDocumentsDirectory();
    final db = ShopDatabase(
      name: 'branding_verify_${DateTime.now().microsecondsSinceEpoch}',
    );
    final appearance = PreviewAppearance();
    final key = GlobalKey();
    final view = ValueNotifier<({double width, double height, double scale})>((
      width: 390,
      height: 844,
      scale: 1,
    ));
    try {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            appearanceStoreProvider.overrideWithValue(appearance),
          ],
          child: SmartKhataApp(
            builder: (context, child) => ValueListenableBuilder(
              valueListenable: view,
              builder: (context, v, _) => Align(
                alignment: Alignment.topCenter,
                child: SizedBox(
                  width: v.width,
                  height: v.height,
                  child: RepaintBoundary(
                    key: key,
                    child: MediaQuery(
                      data: MediaQuery.of(context).copyWith(
                        size: Size(v.width, v.height),
                        textScaler: TextScaler.linear(v.scale),
                      ),
                      child: child!,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> shot(String label) async {
        await tester.pumpAndSettle();
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(
          '${dir.path}/branding-$label.png',
        ).writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      }

      expect(find.byType(WelcomePage), findsOneWidget);
      await shot('welcome');
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ShopHome)),
      );
      await container.read(appearanceProvider.notifier).choose(ThemeMode.dark);
      await shot('welcome-dark');
      view.value = (width: 360, height: 800, scale: 2);
      await shot('welcome-dark-200');
      await tester.ensureVisible(find.text('Restore backup'));
      await shot('welcome-dark-200-actions');
      expect(tester.takeException(), isNull);
      view.value = (width: 390, height: 844, scale: 1);
      await container.read(appearanceProvider.notifier).choose(ThemeMode.light);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Set up my shop'));
      await tester.tap(find.text('Set up my shop'));
      await tester.pumpAndSettle();
      await shot('opening');
      expect(find.text('Actual opening cash - PKR'), findsOneWidget);
      expect(await db.isOpen(), isFalse);
      await db.openShop(
        'test-opening',
        'Branding verification shop',
        5000000,
        [],
      );
      await tester.binding.handlePopRoute();
      container.invalidate(snapshotProvider);
      await tester.pumpAndSettle();
      expect(find.byType(WelcomePage), findsNothing);
      await shot('home');
      await db.verifyLedger();
      // Capture the branded loading frame without delaying normal startup.
      await tester.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: RepaintBoundary(key: key, child: const BrandLoadingPage()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(
        '${dir.path}/branding-loading.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox());
      await db.close();
      view.dispose();
    }
  });
}
