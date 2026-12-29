import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/redesign_widgets.dart';
import 'package:smart_khata_app/app/redesign_models.dart';

void main() {
  testWidgets('compact back keeps a 48 dp target and original title offset', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        theme: khataLightTheme(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const KhataScaffold(
                  compactBack: true,
                  title: 'Sell',
                  body: SizedBox(),
                ),
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    expect(t.getSize(find.byType(BackButton)), const Size(48, 48));
    expect(t.getRect(find.byType(BackButtonIcon)).left, closeTo(16, .1));
    expect(t.getRect(find.text('Sell')).left, closeTo(56, .1));
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    expect(find.text('Open'), findsOneWidget);
  });
  for (final dark in [false, true]) {
    test('visual role contrast, dark $dark', () {
      final p = KhataPalette(dark: dark);
      double ratio(Color ink, Color paper) {
        final fg = Color.alphaBlend(ink, paper).computeLuminance();
        final bg = paper.computeLuminance();
        return fg > bg ? (fg + .05) / (bg + .05) : (bg + .05) / (fg + .05);
      }

      for (final (ink, paper) in [
        (p.ink, p.surface),
        (p.grey, p.surface),
        (p.grey, p.bandFill),
        (p.grey, p.canvas),
        (p.green, p.surface),
        (p.amber, p.surface),
        (p.green, p.greenTint),
        (p.error, p.errorTint),
        (p.violet, p.surface),
        (VisualTokens.onHero, p.heroFill),
        (VisualTokens.onHeroMuted, p.heroFill),
        (
          VisualTokens.onHero,
          Color.alphaBlend(VisualTokens.heroPanel, p.heroFill),
        ),
        (
          VisualTokens.onHeroStatLabel,
          Color.alphaBlend(VisualTokens.heroPanel, p.heroFill),
        ),
        (VisualTokens.onHeroMuted, VisualTokens.splashFill),
      ]) {
        expect(
          ratio(ink, paper),
          greaterThanOrEqualTo(4.5),
          reason: '$ink on $paper',
        );
      }
    });
  }

  test(
    'activity mapping keeps legacy metadata and projects the trade copy',
    () {
      const row = ActivityItem(
        id: 'sale',
        type: 'SALE',
        title: 'Sale',
        subtitle: 'Cable x 2, 8:56 PM',
        day: '2024-11-11',
        sequence: 1,
        amount: 140000,
        cancelled: false,
        productTitle: 'Cable + 1 more',
        postedTime: '8:56 PM',
      );
      expect(row.title, 'Sale');
      expect(row.displayTitle, 'Cable + 1 more');
      expect(row.displaySubtitle, 'Sale · 8:56 PM');
    },
  );

  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'trade controls fit and retain their measurements at scale $scale',
      (t) async {
        t.view.physicalSize = Size(scale == 1 ? 360 : 320, 800);
        t.view.devicePixelRatio = 1;
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        final qty = TextEditingController(text: '2');
        final price = TextEditingController(text: '1,400');
        final search = TextEditingController();
        addTearDown(qty.dispose);
        addTearDown(price.dispose);
        addTearDown(search.dispose);
        await t.pumpWidget(
          MaterialApp(
            theme: khataLightTheme(),
            home: KhataScaffold(
              title: 'Sell',
              footer: StickyTotalBar(
                total: 280000,
                compact: true,
                onReview: scale == 1 ? () {} : null,
                helper: scale == 1
                    ? null
                    : 'Enter cost for a long product name',
                reviewLabel: 'Review sale',
              ),
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    AppSearchField(
                      controller: search,
                      onChanged: (_) {},
                      compact: true,
                    ),
                    LineItemCard(
                      compact: true,
                      name: 'Long product name',
                      stock: 2,
                      sale: true,
                      onRemove: () {},
                      total: 280000,
                      quantity: QuantityStepper(
                        compact: true,
                        controller: qty,
                        onChanged: (_) {},
                        onStep: (_) {},
                        atLimit: true,
                      ),
                      price: TradePriceField(
                        controller: price,
                        enabled: true,
                        onChanged: (_) {},
                        label: 'Price',
                        formatter: const MoneyInputFormatter(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        final searchRect = t.getRect(find.byType(AppSearchField));
        expect(searchRect.height, greaterThanOrEqualTo(AppTokens.touch));
        final stepper = t.getRect(find.byType(QuantityStepper));
        final input = t.getRect(find.byType(TradePriceField));
        expect(stepper.size, const Size(112, AppTokens.touch));
        if (scale == 1) {
          expect(input.height, AppTokens.touch);
        } else {
          expect(input.height, greaterThanOrEqualTo(AppTokens.touch));
        }
        expect(
          t.getSize(find.widgetWithIcon(IconButton, Icons.remove)),
          const Size(AppTokens.touch, AppTokens.touch),
        );
        expect(
          t.getSize(find.widgetWithIcon(IconButton, Icons.add)),
          const Size(AppTokens.touch, AppTokens.touch),
        );
        expect(
          t.getSize(find.widgetWithIcon(IconButton, Icons.delete_outline)),
          const Size(AppTokens.touch, AppTokens.touch),
        );
        final remove = t.getRect(find.byIcon(Icons.delete_outline));
        final line = t.getRect(find.byType(TradeLineLayout));
        expect(remove.right, closeTo(line.right - 16, .1));
        final name = t.widget<Text>(find.text('Long product name'));
        expect(name.maxLines, 1);
        expect(name.overflow, TextOverflow.ellipsis);
        final bar = t.getRect(find.byType(StickyTotalBar));
        final buttonRect = t.getRect(
          find.widgetWithText(FilledButton, 'Review sale'),
        );
        if (scale == 1) {
          expect(bar.height, 80);
          expect(buttonRect.size, const Size(168, 48));
        } else {
          final reason = t.getRect(
            find.text('Enter cost for a long product name'),
          );
          final totalRect = t.getRect(find.text('TOTAL'));
          expect(reason.top - bar.top, 8);
          expect(reason.left - bar.left, 16);
          expect(reason.bottom, lessThan(totalRect.top));
          expect(totalRect.bottom, lessThan(buttonRect.top));
          expect(buttonRect.height, AppTokens.touch);
          expect(buttonRect.width, closeTo(320 - 32, .1));
        }
        if (scale == 1) {
          expect(input.left - stepper.right, 12);
        } else {
          expect(input.top - stepper.bottom, 8);
          expect(input.left, stepper.left);
        }
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('StickyTotalBar adapts button width on 320dp at 1.0x scale', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        theme: khataLightTheme(),
        home: KhataScaffold(
          title: 'Sell',
          footer: StickyTotalBar(
            total: 2800000,
            compact: true,
            onReview: () {},
            reviewLabel: 'Review sale',
          ),
          body: const SizedBox(),
        ),
      ),
    );
    final buttonSize = t.getSize(
      find.widgetWithText(FilledButton, 'Review sale'),
    );
    expect(buttonSize.height, AppTokens.touch);
    expect(buttonSize.width, lessThan(168));
    expect(buttonSize.width, closeTo((320 - 32) * 0.52, .1));
    expect(t.getRect(find.text('TOTAL')).width, greaterThan(0));
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'compact QuantityStepper uses dark disabledControl in dark mode',
    (t) async {
      final qty = TextEditingController(text: '2');
      addTearDown(qty.dispose);
      await t.pumpWidget(
        MaterialApp(
          theme: khataDarkTheme(),
          home: Scaffold(
            body: QuantityStepper(
              compact: true,
              controller: qty,
              onChanged: (_) {},
              onStep: (_) {},
              atLimit: true,
            ),
          ),
        ),
      );
      final plus = t.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.add),
      );
      expect(
        plus.disabledColor,
        const KhataPalette(dark: true).disabledControl,
      );
      expect(plus.disabledColor, isNot(VisualTokens.disabledControl));
    },
  );
}
