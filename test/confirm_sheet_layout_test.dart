import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/redesign_models.dart';
import 'package:smart_khata_app/app/redesign_widgets.dart';
import 'package:smart_khata_app/app/trade_review_sheet.dart';

void main() {
  for (final width in [320.0, 360.0]) {
    for (final dark in [false, true]) {
      for (final sale in [true, false]) {
        testWidgets('confirm $sale at $width dark $dark and 200% text', (
          t,
        ) async {
          t.view.physicalSize = Size(width, 800);
          t.view.devicePixelRatio = 1;
          t.platformDispatcher.textScaleFactorTestValue = 2;
          addTearDown(t.view.resetPhysicalSize);
          addTearDown(t.view.resetDevicePixelRatio);
          addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
          const name =
              'Long product name with multiple words USB charging cable';
          await t.pumpWidget(
            MaterialApp(
              theme: dark ? khataDarkTheme() : khataLightTheme(),
              home: Scaffold(
                body: Align(
                  alignment: Alignment.bottomCenter,
                  child: TradeReviewSheet(
                    sale: sale,
                    total: 280000,
                    items: const [
                      ReceiptLine(
                        name: name,
                        quantity: 2,
                        unitPrice: 140000,
                        amount: 280000,
                      ),
                    ],
                    onConfirm: (_) async => 'saved',
                  ),
                ),
              ),
            ),
          );
          await t.pumpAndSettle();
          final sheet = t.getRect(find.byType(ConfirmSheet));
          final title = find
              .text(sale ? 'Confirm sale' : 'Confirm purchase')
              .first;
          expect(t.getRect(title).top - sheet.top, closeTo(20, .1));
          final nameFinder = find.text(name);
          final nameWidget = t.widget<Text>(nameFinder);
          expect(nameWidget.maxLines, 2);
          expect(nameWidget.overflow, TextOverflow.ellipsis);
          final nameRect = t.getRect(nameFinder);
          final quantityRect = t.getRect(find.text(' × 2'));
          expect(quantityRect.top, closeTo(nameRect.top, .1));
          expect(quantityRect.left, greaterThanOrEqualTo(nameRect.right));
          final item = find.byType(TradeReviewItem);
          final amount = find.descendant(
            of: item,
            matching: find.byType(AmountText),
          );
          final amountRect = t.getRect(amount);
          expect(amountRect.top, closeTo(nameRect.top, .1));
          expect(amountRect.left, greaterThan(quantityRect.right));
          final total = find.byType(MoneyRow).last;
          final action = find.byType(FilledButton);
          expect(
            t.getRect(action).top - t.getRect(total).bottom,
            closeTo(16, .1),
          );
          expect(t.getRect(action).right, lessThanOrEqualTo(width));
          expect(t.takeException(), isNull);
        });
      }
    }
  }
}
