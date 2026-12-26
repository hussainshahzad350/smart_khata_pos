import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/redesign_models.dart';
import 'package:smart_khata_app/app/ledger_view.dart';
import 'package:smart_khata_app/data/shop_database.dart';
import 'package:smart_khata_app/data/trade.dart';

void main() {
  test('Karachi 23:59 and 00:01 belong to different days', () {
    expect(karachiDay(DateTime.utc(2026, 11, 7, 18, 59)), '2026-11-07');
    expect(karachiDay(DateTime.utc(2026, 11, 7, 19, 1)), '2026-11-08');
    expect(
      postingDayLabel('2026-11-07', now: DateTime.utc(2026, 11, 7, 19, 1)),
      'Yesterday',
    );
    expect(
      postingDayLabel('2026-11-08', now: DateTime.utc(2026, 11, 7, 19, 1)),
      'Today',
    );
    expect(wholeRupees(149), 100);
    expect(wholeRupees(150), 200);
    expect(wholeRupees(-150), -200);
  });
  test(
    'safe receipts use per-type numbering and keep reversals on their own day',
    () async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.addProduct('Cable', 'C', '', 20000, null);
      final product = (await db.products()).single.read<String>('id');
      await db.openShop('open', 'Shop', 100000, [
        OpeningLine(product, 3, 10000),
      ]);
      final sale = await db.postTrade(
        operationId: 'sale',
        sale: true,
        lines: [TradeLine(product, 1, 20000)],
        note: 'PRIVATE',
        reference: 'INTERNAL',
      );
      final q = RedesignQueries(db);
      final receipt = await q.receipt(sale);
      expect(receipt.number, 'S001');
      expect(receipt.items.single.amount, 20000);
      expect(receipt.text, isNot(contains('PRIVATE')));
      expect(receipt.text, isNot(contains('INTERNAL')));
      final reversal = await db.cancelLatest(
        operationId: 'cancel',
        originalId: sale,
        reason: 'Mistake',
      );
      expect((await q.receipt(sale)).cancelled, isTrue);
      final activity = await q.activity();
      expect(activity.first.id, reversal);
      expect(activity[1].cancelled, isTrue);
      final snapshot = HomeSnapshot.map(
        cash: await db.cash(),
        stock: await db.stock(),
        headers: await db.history(),
        activity: activity,
        now: DateTime.now(),
      );
      expect(snapshot.cash, 100000);
      expect(snapshot.stock, 30000);
      expect(snapshot.sales, 0);
      expect(snapshot.profit, 0);
      final second = await db.postTrade(
        operationId: 'second',
        sale: true,
        lines: [TradeLine(product, 1, 20000)],
      );
      expect((await q.receipt(second)).number, 'S002');
    },
  );
  test(
    'ActivityItem.displaySubtitle preserves rich details and never repeats title',
    () async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.addProduct('USB Mouse', 'M', '', 70000, null);
      final product = (await db.products()).single.read<String>('id');
      await db.openShop('open', 'Shop', 100000, [
        OpeningLine(product, 5, 40000),
      ]);
      await db.postStockLoss(
        operationId: 'loss',
        productId: product,
        quantity: 1,
        reason: 'Damaged',
      );
      await db.postCash(
        operationId: 'exp-note',
        kind: CashKind.expense,
        amount: 5000,
        category: 'Transport',
        reason: 'Courier',
      );
      final expEmptyId = await db.postCash(
        operationId: 'exp-empty',
        kind: CashKind.expense,
        amount: 1000,
        category: 'Other',
        reason: 'Temp',
      );
      await db.customStatement('UPDATE transactions SET note=NULL WHERE id=?', [
        expEmptyId,
      ]);
      await db.postCash(
        operationId: 'adj',
        kind: CashKind.adjustment,
        amount: 95000,
        category: 'Other',
        reason: 'Count',
      );
      await db.postCash(
        operationId: 'wd',
        kind: CashKind.withdrawal,
        amount: 2000,
        category: 'Owner',
        reason: 'Home',
      );
      await db.postCash(
        operationId: 'inc',
        kind: CashKind.income,
        amount: 3000,
        category: 'Services',
        reason: 'Setup',
      );
      await db.postTrade(
        operationId: 'sale',
        sale: true,
        lines: [TradeLine(product, 1, 70000)],
      );

      final items = await RedesignQueries(db).activity();
      ActivityItem byType(String t, {bool Function(ActivityItem)? where}) =>
          items.firstWhere((i) => i.type == t && (where == null || where(i)));

      final sale = byType('SALE');
      expect(sale.subtitle, startsWith('USB Mouse × 1, '));
      expect(sale.displaySubtitle, 'Sale · ${sale.postedTime}');

      final loss = byType('STOCK_LOSS');
      expect(loss.displaySubtitle, 'USB Mouse × 1 · ${loss.postedTime}');

      final expNote = byType(
        'EXPENSE',
        where: (i) => i.title.contains('Transport'),
      );
      expect(expNote.displaySubtitle, 'Courier · ${expNote.postedTime}');

      final expNoNote = byType(
        'EXPENSE',
        where: (i) => i.title.contains('Other'),
      );
      expect(expNoNote.displaySubtitle, expNoNote.postedTime);

      final adj = byType('CASH_ADJUSTMENT');
      expect(adj.displaySubtitle, 'Counted cash · ${adj.postedTime}');

      final opening = byType('OPENING');
      expect(opening.displaySubtitle, '1 item · ${opening.postedTime}');

      final wd = byType('WITHDRAWAL');
      expect(wd.displaySubtitle, wd.postedTime);

      final inc = byType('INCOME');
      expect(inc.displaySubtitle, inc.postedTime);
    },
  );
  test(
    'TransactionDetail populates allocated purchase freight and keeps sale freight zero',
    () async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.addProduct('Cable', 'C', '', 20000, null);
      await db.addProduct('Mouse', 'M', '', 70000, null);
      final products = await db.products();
      final p1 = products[0].read<String>('id');
      final p2 = products[1].read<String>('id');
      await db.openShop('open', 'Shop', 500000, []);
      final purchase = await db.postTrade(
        operationId: 'buy-1',
        sale: false,
        lines: [TradeLine(p1, 2, 10000), TradeLine(p2, 1, 40000)],
        freight: 3333,
      );
      final zeroFreight = await db.postTrade(
        operationId: 'buy-2',
        sale: false,
        lines: [TradeLine(p1, 1, 10000)],
      );
      final sale = await db.postTrade(
        operationId: 'sale-1',
        sale: true,
        lines: [TradeLine(p1, 1, 20000)],
      );
      final q = RedesignQueries(db);
      final dPurchase = await q.detail(purchase);
      expect(dPurchase.freight, 3333);
      expect(dPurchase.total, 63333);
      expect((await q.detail(zeroFreight)).freight, 0);
      expect((await q.detail(sale)).freight, 0);
    },
  );
}
