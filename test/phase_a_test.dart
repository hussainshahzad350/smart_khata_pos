import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:smart_khata_app/app/app.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/welcome_page.dart';
import 'package:smart_khata_app/data/shop_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    // Flutter's bundled Roboto makes readable, portable golden baselines.
    final config =
        jsonDecode(await File('.dart_tool/package_config.json').readAsString())
            as Map<String, dynamic>;
    final root = Uri.parse('${config['flutterRoot']}/');
    final loader = FontLoader('Roboto');
    for (final weight in ['regular', 'medium', 'bold']) {
      final file = File.fromUri(
        root.resolve('bin/cache/artifacts/material_fonts/roboto-$weight.ttf'),
      );
      loader.addFont(file.readAsBytes().then(ByteData.sublistView));
    }
    await loader.load();
    final icons = FontLoader('MaterialIcons');
    icons.addFont(
      File.fromUri(
        root.resolve(
          'bin/cache/artifacts/material_fonts/materialicons-regular.otf',
        ),
      ).readAsBytes().then(ByteData.sublistView),
    );
    await icons.load();
  });

  void viewport(WidgetTester tester, double scale, {double height = 800}) {
    tester.view.physicalSize = Size(360, height);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  for (final dark in [false, true]) {
    for (final scale in [1.0, 2.0]) {
      final label = '${dark ? 'dark' : 'light'}-${scale == 1 ? '100' : '200'}';
      testWidgets('Phase A welcome golden at 360dp $label', (tester) async {
        viewport(tester, scale);
        final key = GlobalKey();
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? khataDarkTheme() : khataLightTheme(),
            home: RepaintBoundary(
              key: key,
              child: WelcomePage(onSetup: () {}, onRestore: () {}),
            ),
          ),
        );
        await tester.runAsync(
          () => precacheImage(
            const AssetImage('assets/branding/ledger-mark.png'),
            tester.element(find.byType(WelcomePage)),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await expectLater(
          find.byKey(key),
          matchesGoldenFile('goldens/phase_a_welcome_$label.png'),
        );
        await tester.ensureVisible(find.text('Restore backup'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        if (scale == 2) {
          await expectLater(
            find.byKey(key),
            matchesGoldenFile('goldens/phase_a_welcome_${label}_actions.png'),
          );
        }
      });
      testWidgets('Phase A shared component golden at 360dp $label', (
        tester,
      ) async {
        viewport(tester, scale, height: 1100);
        final key = GlobalKey();
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? khataDarkTheme() : khataLightTheme(),
            home: RepaintBoundary(
              key: key,
              child: KhataScaffold(
                tab: true,
                title: 'Design foundation',
                footer: StickySummaryBar(total: 1234567, onReview: () {}),
                body: ListView(
                  padding: const EdgeInsets.all(AppTokens.gap),
                  children: [
                    SectionCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Cash available'),
                          const SizedBox(height: AppTokens.innerGap),
                          const AmountText(1234567, size: AppTokens.heroAmount),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppTokens.sectionGap),
                    const Wrap(
                      spacing: AppTokens.innerGap,
                      runSpacing: AppTokens.innerGap,
                      children: [
                        StatusChip(
                          label: 'Out',
                          icon: Icons.remove_circle_outline,
                        ),
                        StatusChip(
                          label: 'Low',
                          icon: Icons.warning_amber_rounded,
                          tone: StatusTone.caution,
                        ),
                        StatusChip(
                          label: 'OK',
                          icon: Icons.check_circle_outline,
                          tone: StatusTone.positive,
                        ),
                      ],
                    ),
                    const SizedBox(height: AppTokens.sectionGap),
                    EntryTile(
                      title: 'Sale',
                      subtitle: 'USB cable · 10:30',
                      amount: 125000,
                      onTap: () {},
                    ),
                    const SizedBox(height: AppTokens.innerGap),
                    EntryTile(
                      title: 'Purchase',
                      subtitle: 'Corrected amount',
                      amount: -350000,
                      cancelled: true,
                      onTap: () {},
                    ),
                    const SizedBox(height: AppTokens.sectionGap),
                    const TextField(
                      decoration: InputDecoration(
                        labelText: 'Quantity',
                        hintText: 'Whole pieces',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await expectLater(
          find.byKey(key),
          matchesGoldenFile('goldens/phase_a_components_$label.png'),
        );
      });
    }
  }

  testWidgets('welcome name stays a draft and carries into opening setup', (
    tester,
  ) async {
    final db = ShopDatabase.testing(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const SmartKhataApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Shop name (optional)'),
      'My shop',
    );
    await tester.ensureVisible(find.text('Set up my shop'));
    await tester.tap(find.text('Set up my shop'));
    await tester.pumpAndSettle();
    expect(find.text('My shop'), findsOneWidget);
    expect(await db.isOpen(), isFalse);
    expect(await db.history(), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  test('Phase A small text and button contrast meets 4.5:1', () {
    double ratio(Color a, Color b) {
      final x = a.computeLuminance(), y = b.computeLuminance();
      return ((x > y ? x : y) + .05) / ((x < y ? x : y) + .05);
    }

    for (final dark in [false, true]) {
      final p = KhataPalette(dark: dark);
      for (final foreground in [p.grey, p.ink, p.violet]) {
        for (final background in [p.canvas, p.surface]) {
          expect(ratio(foreground, background), greaterThanOrEqualTo(4.5));
        }
      }
    }
    expect(ratio(Colors.white, AppTokens.primary), greaterThanOrEqualTo(4.5));
    expect(
      ratio(Colors.white, AppTokens.primaryDeep),
      greaterThanOrEqualTo(4.5),
    );
  });

  testWidgets(
    'disabled review explains the next action and does not invoke a command',
    (tester) async {
      viewport(tester, 2);
      await tester.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: const Scaffold(
            bottomNavigationBar: StickySummaryBar(
              total: 0,
              onReview: null,
              helper: 'Add at least one product',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Add at least one product'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
