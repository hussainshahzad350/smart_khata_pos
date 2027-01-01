import 'dart:io';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/app.dart';
import 'package:smart_khata_app/app/appearance.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/reports_page.dart';
import 'package:smart_khata_app/data/shop_database.dart';

class MemoryAppearance extends AppearanceStore {
  ThemeMode mode = ThemeMode.dark;
  bool fail = false;
  @override
  Future<ThemeMode> read() async => mode;
  @override
  Future<void> write(ThemeMode value) async {
    if (fail) throw const FileSystemException('Storage full');
    mode = value;
  }
}

class FileAppearance extends AppearanceStore {
  FileAppearance(this.target);
  final File target;
  @override
  Future<File> get file async => target;
}

void main() {
  test('appearance survives reopening independently of ledger files', () async {
    final dir = await Directory.systemTemp.createTemp('khata-appearance-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/prefs/appearance.txt');
    expect(await FileAppearance(file).read(), ThemeMode.light);
    await FileAppearance(file).write(ThemeMode.dark);
    expect(await FileAppearance(file).read(), ThemeMode.dark);
    await FileAppearance(file).write(ThemeMode.system);
    expect(await FileAppearance(file).read(), ThemeMode.system);
    await file.writeAsString('unrecognized');
    expect(await FileAppearance(file).read(), ThemeMode.light);
  });

  testWidgets(
    'settings switches theme, follows system and retains choice on failure',
    (tester) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      final store = MemoryAppearance();
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          appearanceStoreProvider.overrideWithValue(store),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const SmartKhataApp(),
        ),
      );
      await tester.pumpAndSettle();
      final navigator = tester.state<NavigatorState>(
        find.byType(Navigator).first,
      );
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const SettingsPage(business: 'Test shop'),
        ),
      );
      await tester.pumpAndSettle();
      Brightness brightness() =>
          Theme.of(tester.element(find.text('Appearance'))).brightness;
      expect(brightness(), Brightness.dark);
      await tester.tap(find.text('Light'));
      await tester.pumpAndSettle();
      expect(brightness(), Brightness.light);
      expect(store.mode, ThemeMode.light);
      await tester.tap(find.text('System'));
      await tester.pumpAndSettle();
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await tester.pumpAndSettle();
      expect(brightness(), Brightness.dark);
      store.fail = true;
      await tester.tap(find.text('Light'));
      await tester.pumpAndSettle();
      expect(brightness(), Brightness.dark);
      expect(store.mode, ThemeMode.system);
      expect(find.textContaining('Could not save appearance'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await db.close();
    },
  );

  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'all tabs, Reports and Saved use compact accessible app bars at text scale $scale',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final db = ShopDatabase.testing(NativeDatabase.memory());
        await db.openShop('open', 'Test shop', 5000000, []);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              appearanceStoreProvider.overrideWithValue(MemoryAppearance()),
            ],
            child: const SmartKhataApp(),
          ),
        );
        await tester.pumpAndSettle();

        for (final name in ['Stock', 'Cash', 'History', 'More', 'Home']) {
          await tester.tap(find.widgetWithText(NavigationDestination, name));
          await tester.pumpAndSettle();
          expect(
            tester.getSize(find.byKey(const ValueKey('khata-appbar'))).height,
            greaterThanOrEqualTo(AppTokens.appBar),
            reason: name,
          );
          expect(tester.takeException(), isNull, reason: name);
        }
        final navigator = tester.state<NavigatorState>(
          find.byType(Navigator).first,
        );
        navigator.push(
          MaterialPageRoute<void>(builder: (_) => ReportsPage(db: db)),
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .getSize(find.byKey(const ValueKey('khata-appbar')).last)
              .height,
          greaterThanOrEqualTo(AppTokens.appBar),
        );
        final reportsVerticalScroll = find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axis == Axis.vertical,
            )
            .last;
        await tester.scrollUntilVisible(
          find.text('View transactions'),
          150,
          scrollable: reportsVerticalScroll,
        );
        expect(find.text('View transactions'), findsOneWidget);
        for (var i = 0; i < 9; i++) {
          await tester.drag(reportsVerticalScroll, const Offset(0, -300));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'Reports scroll $i');
        }
        navigator.pop();
        await tester.pumpAndSettle();
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => const SavedPage(
              receipt: SavedReceipt(
                'Purchase saved',
                'Full cash payment recorded',
                {'Paid': 'PKR 100', 'Cash available': 'PKR 49,900'},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .getSize(find.byKey(const ValueKey('khata-appbar')).last)
              .height,
          greaterThanOrEqualTo(AppTokens.appBar),
        );
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Purchase saved'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await db.close();
      },
    );
  }

  test('dark semantic text and action labels meet normal text contrast', () {
    const palette = KhataPalette(dark: true);
    double contrast(Color a, Color b) {
      final x = a.computeLuminance(), y = b.computeLuminance();
      return ((x > y ? x : y) + .05) / ((x < y ? x : y) + .05);
    }

    for (final color in [
      palette.ink,
      palette.grey,
      palette.violet,
      palette.green,
    ]) {
      expect(contrast(color, palette.surface), greaterThanOrEqualTo(4.5));
    }
    expect(
      contrast(palette.error, palette.errorTint),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      contrast(palette.amber, palette.amberTint),
      greaterThanOrEqualTo(4.5),
    );
    for (final background in palette.gradient.colors) {
      expect(contrast(Colors.white, background), greaterThanOrEqualTo(4.5));
    }
  });

  test('Deep Navy light and dark tokens meet WCAG AA contrast', () {
    double ratio(Color fg, Color bg) {
      final a = Color.alphaBlend(fg, bg).computeLuminance();
      final b = bg.computeLuminance();
      return a > b ? (a + .05) / (b + .05) : (b + .05) / (a + .05);
    }

    const light = KhataPalette(dark: false);
    const dark = KhataPalette(dark: true);

    expect(VisualTokens.splashFill, const Color(0xff1b365d));
    expect(light.primaryButton, const Color(0xff1b365d));
    expect(dark.primaryButton, const Color(0xff2e5b9a));
    expect(light.heroGradient.colors, const [
      Color(0xff1b365d),
      Color(0xff24477a),
    ]);
    expect(dark.heroGradient.colors, const [
      Color(0xff1d3b66),
      Color(0xff152b4c),
    ]);

    for (final p in [light, dark]) {
      expect(
        ratio(VisualTokens.onHero, p.primaryButton),
        greaterThanOrEqualTo(4.5),
      );
      for (final stop in p.heroGradient.colors) {
        final panel = Color.alphaBlend(VisualTokens.heroPanel, stop);
        for (final (fg, bg) in [
          (VisualTokens.onHero, stop),
          (VisualTokens.onHeroMuted, stop),
          (VisualTokens.onHero, panel),
          (VisualTokens.onHeroStatLabel, panel),
        ]) {
          expect(ratio(fg, bg), greaterThanOrEqualTo(4.5));
        }
      }
      for (final (fg, bg) in [
        (p.ink, p.surface),
        (p.ink, p.canvas),
        (p.ink, p.info),
        (p.grey, p.surface),
        (p.grey, p.canvas),
        (p.grey, p.bandFill),
        (p.violet, p.surface),
        (p.violet, p.info),
        (p.green, p.surface),
        (p.green, p.greenTint),
        (p.amber, p.surface),
        (p.amber, p.amberTint),
        (p.error, p.surface),
        (p.error, p.errorTint),
      ]) {
        expect(ratio(fg, bg), greaterThanOrEqualTo(4.5));
      }
    }
  });

  test('FilledButton theme uses palette-aware Deep Navy fills', () {
    final lightStyle = khataLightTheme().filledButtonTheme.style!;
    final darkStyle = khataDarkTheme().filledButtonTheme.style!;
    expect(
      lightStyle.backgroundColor?.resolve({}),
      const KhataPalette(dark: false).primaryButton,
    );
    expect(
      darkStyle.backgroundColor?.resolve({}),
      const KhataPalette(dark: true).primaryButton,
    );
    expect(lightStyle.foregroundColor?.resolve({}), VisualTokens.onHero);
    expect(darkStyle.foregroundColor?.resolve({}), VisualTokens.onHero);
  });
}
