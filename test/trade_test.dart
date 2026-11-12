import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/data/shop_database.dart';
import 'package:smart_khata_app/data/trade.dart';

void main() {
  late ShopDatabase db;
  late String mouse;
  setUp(() async {
    db = ShopDatabase.testing(NativeDatabase.memory());
    await db.addProduct('Mouse', 'M', '', 70000, null);
    mouse = (await db.products()).single.read<String>('id');
    await db.openShop('opening', 'Shop', 5000000, []);
  });
  tearDown(() => db.close());
  Future<String> buy(String op, int q, int price, {int freight = 0}) =>
      db.postTrade(
        operationId: op,
        sale: false,
        lines: [TradeLine(mouse, q, price)],
        freight: freight,
      );
  Future<String> sell(
    String op,
    int q,
    int price, {
    bool acknowledge = false,
  }) => db.postTrade(
    operationId: op,
    sale: true,
    lines: [TradeLine(mouse, q, price)],
    acknowledgeLowPrice: acknowledge,
  );
  test('sample purchase/sale, immutable cost and idempotent retries', () async {
    await buy('buy', 20, 50000);
    final id = await sell('sale', 5, 70000);
    expect(await sell('sale', 5, 70000), id);
    expect(await db.cash(), 4350000);
    expect(await db.stock(), 750000);
    expect((await db.totals()).profit, 100000);
    expect((await db.products()).single.read<int>('quantity'), 15);
    await buy('later', 5, 90000);
    expect(
      (await db.transactionLines(id)).single.read<int>('cost_paisa'),
      250000,
    );
    expect((await db.history()).length, 4);
  });
  test('AT03 freight capitalizes the full payment into stock', () async {
    await db.postTrade(
      operationId: 'freight-acceptance',
      sale: false,
      freight: 50000,
      lines: [TradeLine(mouse, 10, 40000)],
    );
    expect(await db.cash(), 4550000);
    expect(await db.stock(), 450000);
    final row = (await db.products()).single;
    expect(row.read<int>('quantity'), 10);
    await sell('freight-cost-check', 1, 70000);
    expect(await db.stock(), 405000);
    expect((await db.totals()).profit, 25000);
    await db.verifyLedger();
  });
  test('weighted cost and exact full depletion', () async {
    await buy('a', 10, 40000);
    await buy('b', 10, 60000);
    await sell('s', 4, 70000);
    expect(await db.stock(), 800000);
    expect((await db.totals()).profit, 80000);
    await sell('all', 16, 70000);
    expect(await db.stock(), 0);
    expect((await db.products()).single.read<int>('quantity'), 0);
  });
  test(
    'overspending, overselling and archived products leave no partial writes',
    () async {
      await expectLater(buy('expensive', 100, 100000), throwsStateError);
      await buy('a', 2, 50000);
      await expectLater(sell('over', 3, 70000), throwsStateError);
      await db.archive(mouse);
      await expectLater(buy('archived', 1, 100), throwsStateError);
      expect((await db.history()).length, 2);
      expect(await db.cash(), 4900000);
      expect(await db.stock(), 100000);
    },
  );
  test(
    'low or zero prices require explicit acknowledgement and permit loss',
    () async {
      await buy('a', 2, 50000);
      await expectLater(sell('s', 1, 0), throwsA(isA<SalePriceWarning>()));
      expect((await db.history()).length, 2);
      await sell('s', 1, 0, acknowledge: true);
      expect((await db.totals()).profit, -50000);
      expect(await db.cash(), 4900000);
    },
  );
  test(
    'freight allocation is exact and repeated product quantities merge',
    () async {
      await db.addProduct('Cable', 'C', '', 100, null);
      final cable = (await db.products())
          .firstWhere((p) => p.read<String>('code') == 'C')
          .read<String>('id');
      final id = await db.postTrade(
        operationId: 'f',
        sale: false,
        freight: 1,
        lines: [
          TradeLine(mouse, 1, 100),
          TradeLine(mouse, 1, 100),
          TradeLine(cable, 1, 100),
        ],
      );
      final lines = await db.transactionLines(id);
      expect(lines.length, 2);
      expect(
        lines.fold<int>(
          0,
          (a, b) => a + b.read<int>('allocated_freight_paisa'),
        ),
        1,
      );
      expect(await db.stock(), 301);
      expect(await db.cash(), 4999699);
    },
  );
  test(
    'failure at cash write rolls stock and header back; same operation retries',
    () async {
      await db.customStatement(
        "CREATE TRIGGER fail_cash BEFORE INSERT ON cash_movements BEGIN SELECT RAISE(ABORT,'interrupted'); END",
      );
      await expectLater(buy('retry', 2, 50000), throwsA(anything));
      expect(await db.stock(), 0);
      expect((await db.history()).length, 1);
      await db.customStatement('DROP TRIGGER fail_cash');
      await buy('retry', 2, 50000);
      expect(await db.stock(), 100000);
    },
  );
}
