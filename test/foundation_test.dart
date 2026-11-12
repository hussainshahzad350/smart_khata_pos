import 'dart:io';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/core/finance.dart';
import 'package:smart_khata_app/data/shop_database.dart';

void main() {
  test('signed money preserves the sign of sub-rupee losses', () {
    expect(money(-50), 'PKR -0.50');
    expect(money(-12345), 'PKR -123.45');
    expect(money(0), 'PKR 0');
    expect(money(5000000), 'PKR 50,000');
    expect(money(125000), 'PKR 1,250');
    expect(money(125050), 'PKR 1,250.50');
    expect(money(125001), 'PKR 1,250.01');
    expect(money(-9223372036854775807 - 1), 'PKR -92,233,720,368,547,758.08');
  });
  test(
    'failure after cash insert rolls back the entire opening commit',
    () async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      try {
        await db.isOpen();
        await db.customStatement(
          "CREATE TRIGGER fail_settings BEFORE INSERT ON settings BEGIN SELECT RAISE(ABORT, 'simulated failure'); END",
        );
        await expectLater(
          db.openShop('interrupted', 'Shop', 5000000, []),
          throwsA(anything),
        );
        expect(await db.cash(), 0);
        expect(await db.history(), isEmpty);
        expect(await db.isOpen(), false);
        await db.customStatement('DROP TRIGGER fail_settings');
        await db.openShop('interrupted', 'Shop', 5000000, []);
        expect(await db.cash(), 5000000);
        expect((await db.history()).length, 1);
      } finally {
        await db.close();
      }
    },
  );
  test('money retains paisa and rejects invalid and overflowing amounts', () {
    expect(parseMoney('500.01'), 50001);
    for (final s in ['-1', '1.001', 'NaN', '92233720368547758.08']) {
      expect(() => parseMoney(s), throwsFormatException);
    }
  });
  test('weighted costs retain exact depletion and deterministic freight', () {
    expect(stockCost(1000000, 20, 4), 200000);
    expect(stockCost(100, 3, 1), 33);
    expect(stockCost(67, 2, 2), 67);
    expect(allocateFreight([100, 100, 100], 2), [1, 1, 0]);
    expect(allocateFreight([400000], 50000), [50000]);
  });
  test(
    'existing shop opening survives restart and retry without duplication',
    () async {
      final dir = await Directory.systemTemp.createTemp('khata_test');
      final file = File('${dir.path}/shop.sqlite');
      var db = ShopDatabase.testing(NativeDatabase(file));
      try {
        await db.addProduct('USB Mouse', 'M01', 'Accessories', 70000, 2);
        final id = (await db.products()).single.read<String>('id');
        await db.openShop('opening-1', 'Shop', 4000000, [
          OpeningLine(id, 20, 50000),
        ]);
        await db.openShop('opening-1', 'Shop', 4000000, [
          OpeningLine(id, 20, 50000),
        ]);
        expect(await db.cash(), 4000000);
        expect(await db.stock(), 1000000);
        expect((await db.history()).length, 1);
        await expectLater(
          db.openShop('opening-2', 'Shop', 0, []),
          throwsStateError,
        );
        await db.close();
        db = ShopDatabase.testing(NativeDatabase(file));
        expect(await db.isOpen(), true);
        expect(await db.cash() + await db.stock(), 5000000);
        expect((await db.products()).single.read<int>('quantity'), 20);
      } finally {
        await db.close();
        await dir.delete(recursive: true);
      }
    },
  );
  test(
    'invalid stock rolls back every opening record and allows corrected retry',
    () async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      try {
        await expectLater(
          db.openShop('retry', 'Shop', 5000000, [
            const OpeningLine('missing', 1, 100),
          ]),
          throwsStateError,
        );
        expect(await db.isOpen(), false);
        expect(await db.cash(), 0);
        expect(await db.history(), isEmpty);
        await db.openShop('retry', 'Shop', 0, []);
        expect(await db.isOpen(), true);
      } finally {
        await db.close();
      }
    },
  );
  test('duplicate codes blocked and archive preserves stock', () async {
    final db = ShopDatabase.testing(NativeDatabase.memory());
    try {
      await db.addProduct('Mouse', 'm1', '', 0, null);
      await expectLater(
        db.addProduct('Other', 'M1', '', 0, null),
        throwsA(anything),
      );
      final id = (await db.products()).single.read<String>('id');
      await db.openShop('open', 'Shop', 0, [OpeningLine(id, 2, 10000)]);
      await db.archive(id);
      expect(await db.stock(), 20000);
      expect((await db.products()).single.read<int>('active'), 0);
    } finally {
      await db.close();
    }
  });
}
