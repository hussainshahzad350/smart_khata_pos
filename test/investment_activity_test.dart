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
      final expectedSubtitle = stock
          ? 'Cable × 2 · ${activity.postedTime}'
          : activity.postedTime!;
      expect(activity.title, expected);
      expect(activity.displaySubtitle, expectedSubtitle);
      expect(activity.amount, stock ? isNull : 20000);
      expect(
        activity.subtitle,
        stock ? startsWith('Cable × 2, ') : isNot(contains('item')),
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
        expect(t.widget<ActivityTile>(tile).subtitle, expectedSubtitle);
        expect(
          find.descendant(of: tile, matching: find.text(expectedSubtitle)),
          findsOneWidget,
        );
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

  testWidgets(
    'multi-product existing stock shows first product plus remaining count on Home and History',
    (t) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.openShop('open', 'Shop', 100000, []);
      await db.addProduct('Cable', 'C1', '', 20000, null);
      await db.addProduct('Mouse', 'M1', '', 70000, null);
      await db.addProduct('Charger', 'CH1', '', 50000, null);
      final products = {
        for (final p in await db.products())
          p.read<String>('name'): p.read<String>('id'),
      };

      Future<void> addExtraLine({
        required String txId,
        required String lineId,
        required String moveId,
        required String productId,
        required int quantity,
        required int unitCost,
      }) async {
        final value = quantity * unitCost;
        await db.customStatement(
          'INSERT INTO transaction_lines (id,transaction_id,product_id,quantity,unit_price_paisa,allocated_freight_paisa,revenue_paisa,cost_paisa) VALUES (?,?,?,?,?,0,0,?)',
          [lineId, txId, productId, quantity, unitCost, value],
        );
        await db.customStatement(
          'INSERT INTO stock_movements VALUES (?,?,?,?,?,?)',
          [moveId, txId, productId, lineId, quantity, value],
        );
        await db.customStatement(
          'INSERT INTO product_balances VALUES (?,?,?) '
          'ON CONFLICT(product_id) DO UPDATE SET '
          'quantity=quantity+excluded.quantity, '
          'value_paisa=value_paisa+excluded.value_paisa',
          [productId, quantity, value],
        );
        await db.customStatement(
          'UPDATE transactions '
          'SET total_paisa=total_paisa+?, investment_paisa=investment_paisa+? '
          'WHERE id=?',
          [value, value, txId],
        );
      }

      // 2-product existing stock entry: <first> + 1 more
      final twoLineId = await db.postExistingStock(
        operationId: 'stock-2',
        productId: products['Cable']!,
        quantity: 2,
        unitCost: 10000,
      );
      await addExtraLine(
        txId: twoLineId,
        lineId: 'line-2-mouse',
        moveId: 'move-2-mouse',
        productId: products['Mouse']!,
        quantity: 1,
        unitCost: 30000,
      );

      // 3-product existing stock entry: <first> + 2 more
      final threeLineId = await db.postExistingStock(
        operationId: 'stock-3',
        productId: products['Cable']!,
        quantity: 2,
        unitCost: 10000,
      );
      await addExtraLine(
        txId: threeLineId,
        lineId: 'line-3-mouse',
        moveId: 'move-3-mouse',
        productId: products['Mouse']!,
        quantity: 3,
        unitCost: 30000,
      );
      await addExtraLine(
        txId: threeLineId,
        lineId: 'line-3-charger',
        moveId: 'move-3-charger',
        productId: products['Charger']!,
        quantity: 1,
        unitCost: 25000,
      );
      await db.verifyLedger();

      final queries = RedesignQueries(db);
      final threeFirst = (await queries.lines(threeLineId)).first.name;
      final twoFirst = (await queries.lines(twoLineId)).first.name;
      expect(threeFirst, isIn(const ['Cable', 'Mouse', 'Charger']));
      expect(twoFirst, isIn(const ['Cable', 'Mouse']));

      final activities = await queries.activity();
      final threeItem = activities.firstWhere((a) => a.id == threeLineId);
      final twoItem = activities.firstWhere((a) => a.id == twoLineId);

      final expectedThree = '$threeFirst + 2 more · ${threeItem.postedTime}';
      final expectedTwo = '$twoFirst + 1 more · ${twoItem.postedTime}';
      expect(threeItem.title, 'Existing stock added');
      expect(threeItem.amount, isNull);
      expect(
        threeItem.subtitle,
        '$threeFirst + 2 more, ${threeItem.postedTime}',
      );
      expect(threeItem.displaySubtitle, expectedThree);
      expect(twoItem.title, 'Existing stock added');
      expect(twoItem.amount, isNull);
      expect(twoItem.subtitle, '$twoFirst + 1 more, ${twoItem.postedTime}');
      expect(twoItem.displaySubtitle, expectedTwo);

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
        for (final expectedSub in [expectedThree, expectedTwo]) {
          final tile = find.byWidgetPredicate(
            (w) =>
                w is ActivityTile &&
                w.title == 'Existing stock added' &&
                w.subtitle == expectedSub,
          );
          await t.ensureVisible(tile);
          expect(t.widget<ActivityTile>(tile).amount, isNull);
          expect(
            find.descendant(of: tile, matching: find.text(expectedSub)),
            findsOneWidget,
          );
        }
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      }
    },
  );

  test(
    'reversal of existing stock keeps Existing stock added label distinct from cash investment reversal',
    () async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.openShop('open', 'Shop', 100000, []);
      await db.addProduct('Cable', '', '', 20000, null);
      final product = (await db.products()).single.read<String>('id');

      final stockId = await db.postExistingStock(
        operationId: 'stock',
        productId: product,
        quantity: 2,
        unitCost: 10000,
      );
      final stockReversalId = await db.cancelLatest(
        operationId: 'cancel-stock',
        originalId: stockId,
        reason: 'Wrong count',
      );
      final cashId = await db.postCash(
        operationId: 'cash',
        kind: CashKind.investment,
        amount: 20000,
        category: 'Shop',
        reason: 'Capital',
      );
      final cashReversalId = await db.cancelLatest(
        operationId: 'cancel-cash',
        originalId: cashId,
        reason: 'Entered twice',
      );

      final items = await RedesignQueries(db).activity();
      ActivityItem byId(String id) => items.firstWhere((i) => i.id == id);

      final origStock = byId(stockId);
      final revStock = byId(stockReversalId);
      expect(origStock.title, 'Existing stock added');
      expect(origStock.displaySubtitle, 'Cable × 2 · ${origStock.postedTime}');
      expect(origStock.cancelled, isTrue);
      expect(revStock.title, 'Existing stock added cancelled');
      expect(
        revStock.subtitle,
        'Reverses ${origStock.postedTime} existing stock added',
      );
      expect(
        revStock.displaySubtitle,
        'Reverses ${origStock.postedTime} existing stock added · ${revStock.postedTime}',
      );
      expect(revStock.amount, isNull);

      final origCash = byId(cashId);
      final revCash = byId(cashReversalId);
      expect(origCash.title, 'Investment added');
      expect(origCash.displaySubtitle, origCash.postedTime);
      expect(revCash.title, 'Investment added cancelled');
      expect(
        revCash.subtitle,
        'Reverses ${origCash.postedTime} investment added',
      );
      expect(
        revCash.displaySubtitle,
        'Reverses ${origCash.postedTime} investment added · ${revCash.postedTime}',
      );
      expect(revCash.amount, -20000);
    },
  );
}
