import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/redesign_widgets.dart';

Rect paintedRect(WidgetTester t, Finder finder) {
  final box = t.renderObject<RenderBox>(finder);
  return MatrixUtils.transformRect(
    box.getTransformTo(null),
    Offset.zero & box.size,
  );
}

void main() {
  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'currency precedes amount signs and large amounts fit at $scale',
      (t) async {
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        const amounts = [140000, -180000, 99999999999999];
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  for (final amount in amounts)
                    SizedBox(
                      width: 56,
                      child: AmountText(amount, signed: true),
                    ),
                ],
              ),
            ),
          ),
        );
        expect(find.text('PKR +1,400'), findsOneWidget);
        expect(find.text('PKR −1,800'), findsOneWidget);
        final values = find.byType(AmountText);
        for (var i = 0; i < values.evaluate().length; i++) {
          final textFinder = find.descendant(
            of: values.at(i),
            matching: find.byType(Text),
          );
          final text = t.widget<Text>(textFinder);
          expect(text.softWrap, isFalse);
          expect(text.maxLines, 1);
          expect(text.textSpan!.toPlainText(), isNot(contains('\u200b')));
          final paragraph = t.renderObject<RenderParagraph>(
            find.descendant(of: values.at(i), matching: find.byType(RichText)),
          );
          final painter = TextPainter(
            text: paragraph.text,
            textDirection: TextDirection.ltr,
            textScaler: paragraph.textScaler,
          )..layout();
          expect(painter.computeLineMetrics(), hasLength(1));
          painter.dispose();
          expect(paintedRect(t, textFinder).width, lessThanOrEqualTo(56.01));
        }
        expect(t.takeException(), isNull);
      },
    );
    testWidgets('compact line total and unit price fit at $scale', (t) async {
      t.view.physicalSize = const Size(360, 800);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: Scaffold(
            body: Column(
              children: [
                LineItemCard(
                  name: 'Cable',
                  stock: 10,
                  sale: true,
                  quantity: const Text('2'),
                  price: const Text('700'),
                  total: 140000,
                  onRemove: () {},
                ),
                const UnitPriceText(quantity: 2, price: 140000),
              ],
            ),
          ),
        ),
      );
      final values = find.byType(AmountText);
      expect(values, findsNWidgets(2));
      for (var i = 0; i < 2; i++) {
        final text = find.descendant(
          of: values.at(i),
          matching: find.byType(Text),
        );
        expect(t.widget<Text>(text).maxLines, 1);
        expect(paintedRect(t, text).right, lessThanOrEqualTo(360));
      }
      final unitAmount = t.widget<AmountText>(
        find.descendant(
          of: find.byType(UnitPriceText),
          matching: find.byType(AmountText),
        ),
      );
      expect(unitAmount.color, AppTokens.muted);
      expect(t.takeException(), isNull);
    });
  }
  testWidgets('AmountText respects explicit size > 28 and unifies sign order', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        theme: khataLightTheme(),
        home: const Scaffold(
          body: Column(
            children: [
              AmountText(140000, size: 36, signed: true),
              AmountText(
                -180000,
                signed: true,
                numberStyle: VisualTokens.numRow,
                rowCurrency: true,
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('PKR +1,400'), findsOneWidget);
    expect(find.text('PKR −1,800'), findsOneWidget);
    final largeText = t.widget<Text>(
      find.descendant(
        of: find.byType(AmountText).first,
        matching: find.byType(Text),
      ),
    );
    expect(largeText.style!.fontSize, 36);
  });
  testWidgets('review and saved summaries retain integer amounts for display', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 800);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    const rows = <String, Object>{
      'Cost per piece': 140000,
      'Profit': -180000,
      'Note': 'Keep this note',
    };
    await t.pumpWidget(
      MaterialApp(
        theme: khataLightTheme(),
        home: ReviewPage(
          title: 'Review',
          amountLabel: 'Amount',
          amount: 140000,
          rows: rows,
          before: 500000,
          after: 360000,
          onConfirm: () async => const SavedReceipt('Saved', 'Done', rows),
        ),
      ),
    );
    expect(find.text('Keep this note'), findsOneWidget);
    expect(
      t.widgetList<AmountText>(find.byType(AmountText)).map((w) => w.amount),
      containsAll([140000, -180000]),
    );
    expect(t.takeException(), isNull);
    await t.pumpWidget(
      MaterialApp(
        theme: khataLightTheme(),
        home: const SavedPage(receipt: SavedReceipt('Saved', 'Done', rows)),
      ),
    );
    expect(find.text('PKR −1,800'), findsOneWidget);
    expect(find.text('Keep this note'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'ReviewPage omits cash card when before/after are null and uses theme-aware destructive colors',
    (t) async {
      double contrast(Color a, Color b) {
        final x = a.computeLuminance(), y = b.computeLuminance();
        return ((x > y ? x : y) + .05) / ((x < y ? x : y) + .05);
      }

      for (final dark in [false, true]) {
        await t.pumpWidget(
          MaterialApp(
            theme: dark ? khataDarkTheme() : khataLightTheme(),
            home: ReviewPage(
              title: 'Review loss',
              amountLabel: 'Loss',
              amount: 10000,
              rows: const {'Quantity': '1 piece'},
              destructive: true,
              confirmLabel: 'Confirm delete',
              onConfirm: () async =>
                  const SavedReceipt('Saved', 'Done', {'Note': 'OK'}),
            ),
          ),
        );
        expect(find.text('Cash before'), findsNothing);
        expect(find.text('Cash after'), findsNothing);
        final btn = t.widget<FilledButton>(find.byType(FilledButton));
        final bg = btn.style!.backgroundColor!.resolve({})!;
        final fg = btn.style!.foregroundColor!.resolve({})!;
        expect(contrast(fg, bg), greaterThanOrEqualTo(4.5));
      }
    },
  );

  testWidgets('SavedPage separates and stretches footer buttons consistently', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        theme: khataLightTheme(),
        home: SavedPage(
          receipt: SavedReceipt(
            'Entry saved',
            'Cash entry recorded',
            const {'Cash available': 5000000},
            secondaryLabel: 'View in History',
            secondary: (_) => const SizedBox(),
          ),
        ),
      ),
    );
    final primaryRect = t.getRect(find.byType(PrimaryButton));
    final secondaryRect = t.getRect(find.byType(OutlinedButton));
    expect(
      secondaryRect.top - primaryRect.bottom,
      greaterThanOrEqualTo(AppTokens.innerGap),
    );
    expect(secondaryRect.width, closeTo(primaryRect.width, 0.01));
  });
}
