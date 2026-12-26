import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/home_redesign.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/redesign_models.dart';

import 'test_fonts.dart';

class MemoryVisibility extends ProfitVisibilityStore {
  bool visible = true;
  @override
  Future<bool> read() async => visible;
  @override
  Future<void> write(bool value) async {
    visible = value;
  }
}

void main() {
  setUpAll(() => loadTestFonts(includeIcons: false));
  testWidgets('profit preference persists and hides only profit', (t) async {
    final store = MemoryVisibility();
    Future<void> mount() async {
      await t.pumpWidget(
        ProviderScope(
          overrides: [profitVisibilityStoreProvider.overrideWithValue(store)],
          child: MaterialApp(
            theme: khataLightTheme(),
            home: Scaffold(
              body: HomeRedesign(
                snapshot: HomeSnapshot(
                  cash: 10000,
                  stock: 20000,
                  sales: 30000,
                  profit: 40000,
                  activity: [],
                ),
                onReports: () {},
                onSell: () {},
                onBuy: () {},
                onHistory: () {},
                onEntry: (_) {},
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    await mount();
    final target = t.getRect(
      find.byWidgetPredicate(
        (w) => w is IconButton && w.tooltip == 'Hide profit',
      ),
    );
    expect(target.height, greaterThanOrEqualTo(AppTokens.touch));
    await t.tapAt(Offset(target.center.dx, target.bottom - 1));
    await t.pumpAndSettle();
    expect(find.text('••••'), findsOneWidget);
    expect(store.visible, isFalse);
    expect(
      t.widgetList<AmountText>(find.byType(AmountText)).map((w) => w.amount),
      containsAll([10000, 20000, 30000]),
    );
    await t.pumpWidget(const SizedBox());
    await mount();
    expect(find.text('••••'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('six activity rows fit a 360 by 800 phone without info strip', (
    t,
  ) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final now = karachiDay(DateTime.now());
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          profitVisibilityStoreProvider.overrideWithValue(MemoryVisibility()),
        ],
        child: MaterialApp(
          theme: khataLightTheme(),
          home: Scaffold(
            appBar: AppBar(title: const Text('Shop')),
            bottomNavigationBar: const SizedBox(height: AppTokens.navigation),
            body: HomeRedesign(
              snapshot: HomeSnapshot(
                cash: 10000,
                stock: 20000,
                sales: 30000,
                profit: 40000,
                activity: [
                  for (var i = 0; i < 6; i++)
                    ActivityItem(
                      id: '$i',
                      type: 'SALE',
                      title: 'Sale',
                      subtitle: 'Airpod AIR 6 + 1 more, 3:42 PM',
                      day: now,
                      sequence: 6 - i,
                      amount: 10000,
                      cancelled: i == 1,
                    ),
                ],
              ),
              onReports: () {},
              onSell: () {},
              onBuy: () {},
              onHistory: () {},
              onEntry: (_) {},
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    final seeAll = t.getSize(find.widgetWithText(TextButton, 'See all'));
    expect(seeAll.width, greaterThanOrEqualTo(AppTokens.touch));
    expect(seeAll.height, greaterThanOrEqualTo(AppTokens.touch));
    final sixth = t.getRect(find.byKey(const ValueKey('5')));
    expect(sixth.bottom, lessThanOrEqualTo(800 - AppTokens.navigation));
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('home info strip meets 48dp minimum touch target height', (
    t,
  ) async {
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          profitVisibilityStoreProvider.overrideWithValue(MemoryVisibility()),
        ],
        child: MaterialApp(
          theme: khataLightTheme(),
          home: Scaffold(
            body: HomeRedesign(
              snapshot: HomeSnapshot(
                cash: 10000,
                stock: 20000,
                sales: 30000,
                profit: 40000,
                activity: [],
              ),
              info: '1 item low on stock',
              onInfo: () {},
              onReports: () {},
              onSell: () {},
              onBuy: () {},
              onHistory: () {},
              onEntry: (_) {},
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    final infoStrip = find.ancestor(
      of: find.text('1 item low on stock'),
      matching: find.byType(InkWell),
    );
    expect(t.getSize(infoStrip).height, greaterThanOrEqualTo(AppTokens.touch));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('home hero card shows subtle Reports tap cue and hint', (
    t,
  ) async {
    var tappedReports = false;
    final semantics = t.ensureSemantics();
    try {
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            profitVisibilityStoreProvider.overrideWithValue(MemoryVisibility()),
          ],
          child: MaterialApp(
            theme: khataLightTheme(),
            home: Scaffold(
              body: HomeRedesign(
                snapshot: HomeSnapshot(
                  cash: 10000,
                  stock: 20000,
                  sales: 30000,
                  profit: 40000,
                  activity: [],
                ),
                onReports: () => tappedReports = true,
                onSell: () {},
                onBuy: () {},
                onHistory: () {},
                onEntry: (_) {},
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();

      final chevron = find.byIcon(Icons.chevron_right);
      expect(chevron, findsOneWidget);
      final icon = t.widget<Icon>(chevron);
      expect(icon.size, 18);
      expect(icon.color, VisualTokens.onHeroMuted);

      expect(
        find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.hint == 'Open reports',
        ),
        findsOneWidget,
      );

      await t.tap(chevron);
      await t.pumpAndSettle();
      expect(tappedReports, isTrue);
      await t.pumpWidget(const SizedBox());
    } finally {
      semantics.dispose();
    }
  });
}
