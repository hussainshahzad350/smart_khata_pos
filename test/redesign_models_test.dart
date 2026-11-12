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
}
