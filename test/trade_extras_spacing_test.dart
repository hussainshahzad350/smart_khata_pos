import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/trade_page.dart';
import 'package:smart_khata_app/data/shop_database.dart';

void main() {
  for (final sale in [true, false]) {
    testWidgets(
      'expanded ${sale ? 'Sell' : 'Buy'} fields clear labels at 360dp, 200%',
      (t) async {
        t.view.physicalSize = const Size(360, 800);
        t.view.devicePixelRatio = 1;
        t.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        final db = ShopDatabase.testing(NativeDatabase.memory());
        addTearDown(db.close);
        await db.addProduct('Cable', '', '', 20000, null);
        final id = (await db.products()).single.read<String>('id');
        await db.openShop('open', 'Shop', 100000, [OpeningLine(id, 5, 10000)]);
        final products = await db.products();
        await t.pumpWidget(
          MaterialApp(
            theme: khataLightTheme(),
            home: TradePage(
              db: db,
              sale: sale,
              products: products,
              initialProduct: products.single,
            ),
          ),
        );
        await t.pumpAndSettle();
        final tile = find.byType(ExpansionTile);
        await t.ensureVisible(tile);
        await t.tap(find.text(sale ? 'More details' : 'Extras'));
        await t.pumpAndSettle();
        final fields = find.descendant(
          of: tile,
          matching: find.byType(TextField),
        );
        expect(fields, findsNWidgets(sale ? 2 : 3));
        for (final field in t.widgetList<TextField>(fields)) {
          final decoration = field.decoration!;
          expect(decoration.floatingLabelBehavior, isNull);
          expect(
            decoration.copyWith(labelText: 'Label'),
            const InputDecoration(labelText: 'Label'),
          );
        }
        for (var i = 0; i < fields.evaluate().length; i++) {
          await t.ensureVisible(fields.at(i));
          await t.enterText(fields.at(i), '1');
        }
        FocusManager.instance.primaryFocus?.unfocus();
        await t.pumpAndSettle();
        await t.ensureVisible(fields.last);
        await t.pumpAndSettle();
        final tileRect = t.getRect(tile);
        Rect? previous;
        for (var i = 0; i < fields.evaluate().length; i++) {
          final field = fields.at(i);
          final fieldRect = t.getRect(field);
          if (previous != null) {
            expect(fieldRect.top - previous.bottom, closeTo(12, .1));
          }
          final label = t.widget<TextField>(field).decoration!.labelText!;
          final labelRect = t.getRect(
            find.descendant(of: field, matching: find.text(label)),
          );
          expect(labelRect.top, greaterThanOrEqualTo(tileRect.top));
          expect(labelRect.left, greaterThanOrEqualTo(tileRect.left));
          expect(labelRect.right, lessThanOrEqualTo(tileRect.right));
          expect(labelRect.bottom, lessThanOrEqualTo(fieldRect.bottom));
          if (previous != null) {
            expect(labelRect.top, greaterThanOrEqualTo(previous.bottom));
          }
          expect(
            labelRect.top,
            greaterThanOrEqualTo(t.getRect(find.byType(AppBar)).bottom),
          );
          previous = fieldRect;
        }
        final footer = t.getRect(
          find.byWidgetPredicate((w) => w is StickySummaryBar),
        );
        expect(previous!.bottom, lessThanOrEqualTo(footer.top - 16));
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
}
