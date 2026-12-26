import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/history_redesign.dart';
import 'package:smart_khata_app/app/home_redesign.dart';
import 'package:smart_khata_app/app/redesign_models.dart';
import 'package:smart_khata_app/app/redesign_widgets.dart';
import 'package:smart_khata_app/app/transaction_detail.dart';
import 'package:smart_khata_app/data/shop_database.dart';

void main() {
  for (final stock in [true, false]) {
    testWidgets('investment label on Home, History and detail, stock: $stock', (
      t,
    ) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.openShop('open', 'Shop', 100000, []);
      await db.addProduct('Cable', '', '', 20000, null);
      final product = (await db.products()).single.read<String>('id');
      final id = stock
          ? await db.postExistingStock(
              operationId: 'stock',
              productId: product,
              quantity: 2,
              unitCost: 10000,
            )
          : await db.postCash(
              operationId: 'cash',
              kind: CashKind.investment,
              amount: 20000,
              category: 'Shop',
              reason: 'Capital',
            );
      final queries = RedesignQueries(db);
      final expected = stock ? 'Existing stock added' : 'Investment added';
      final activity = (await queries.activity()).first;
      expect(activity.title, expected);
      expect(
        activity.displaySubtitle,
        stock ? '1 item · ${activity.postedTime}' : activity.postedTime,
      );
      expect(activity.amount, stock ? isNull : 20000);
      expect(
        activity.subtitle,
        stock ? startsWith('1 item, ') : isNot(contains('item')),
      );
      expect(activity.subtitle, matches(r'\d+:\d{2} [AP]M$'));
      expect((await queries.detail(id)).title, expected);
      final snapshot = await queries.home(DateTime.now());
      for (final screen in <Widget>[
        HomeRedesign(
          snapshot: snapshot,
          onReports: () {},
          onSell: () {},
          onBuy: () {},
          onHistory: () {},
          onEntry: (_) {},
        ),
        HistoryRedesign(db: db, onEntry: (_) {}),
      ]) {
        await t.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: khataLightTheme(),
              home: Scaffold(body: screen),
            ),
          ),
        );
        await t.pumpAndSettle();
        final tile = find.byWidgetPredicate(
          (w) => w is ActivityTile && w.title == expected,
        );
        await t.ensureVisible(tile);
        expect(t.widget<ActivityTile>(tile).amount, stock ? isNull : 20000);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      }
      await t.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: TransactionDetailScreen(db: db, id: id),
        ),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('$expected T'), findsOneWidget);
      expect(find.byType(AmountText), stock ? findsNothing : findsWidgets);
      if (stock) expect(find.text('1 item'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  }
}
