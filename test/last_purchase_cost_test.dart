import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/redesign_models.dart';
import 'package:smart_khata_app/data/shop_database.dart';
import 'package:smart_khata_app/data/trade.dart';

void main() {
  for (final hasPrevious in [true, false]) {
    test(
      'last cost after cancellation, previous purchase: $hasPrevious',
      () async {
        final db = ShopDatabase.testing(NativeDatabase.memory());
        addTearDown(db.close);
        await db.openShop('open', 'Shop', 1000000, []);
        await db.addProduct('Cable', '', '', 20000, null);
        final id = (await db.products()).single.read<String>('id');
        final queries = RedesignQueries(db);
        if (hasPrevious) {
          await db.postTrade(
            operationId: 'first',
            sale: false,
            lines: [TradeLine(id, 1, 10000)],
          );
          expect(await queries.lastPurchaseCosts(), {id: 'PKR 100'});
        }
        final latest = await db.postTrade(
          operationId: 'latest',
          sale: false,
          lines: [TradeLine(id, 1, 15000)],
        );
        expect(await queries.lastPurchaseCosts(), {id: 'PKR 150'});
        await db.cancelLatest(
          operationId: 'cancel',
          originalId: latest,
          reason: 'Mistake',
        );
        expect(
          await queries.lastPurchaseCosts(),
          hasPrevious ? {id: 'PKR 100'} : isEmpty,
        );
        expect(
          (await queries.draftStart(sale: false)).lastCosts,
          hasPrevious ? {id: 'PKR 100'} : isEmpty,
        );
      },
    );
  }
}
