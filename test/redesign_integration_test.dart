import 'dart:io';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/home_redesign.dart';
import 'package:smart_khata_app/app/redesign_models.dart';
import 'package:smart_khata_app/data/shop_database.dart';
import 'package:smart_khata_app/data/trade.dart';

class FileVisibility extends ProfitVisibilityStore {
  FileVisibility(this.target);
  final File target;
  @override
  Future<File> get file async => target;
}

void main() {
  test('profit visibility survives a new store instance on disk', () async {
    final dir = await Directory.systemTemp.createTemp('khata-preference-test');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/visibility.txt');
    expect(await FileVisibility(file).read(), isTrue);
    await FileVisibility(file).write(false);
    expect(await FileVisibility(file).read(), isFalse);
    await FileVisibility(file).write(true);
    expect(await FileVisibility(file).read(), isTrue);
  });
  test(
    'in-memory buy, sell, expense, withdrawal and reverse map Home to Reports',
    () async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.addProduct('Cable', 'C', '', 20000, null);
      final id = (await db.products()).single.read<String>('id');
      await db.openShop('open', 'Shop', 1000000, [OpeningLine(id, 2, 10000)]);
      final q = RedesignQueries(db);
      Future<void> check(int cash, int stock, int sales, int profit) async {
        final s = HomeSnapshot.map(
          cash: await db.cash(),
          stock: await db.stock(),
          headers: await db.history(),
          activity: await q.activity(),
          now: DateTime.now(),
        );
        expect(s.cash, cash);
        expect(s.stock, stock);
        expect(s.sales, sales);
        expect(s.profit, profit);
        expect((await db.report()).profit, profit);
        await db.verifyLedger();
      }

      await check(1000000, 20000, 0, 0);
      final buy = await db.postTrade(
        operationId: 'buy',
        sale: false,
        lines: [TradeLine(id, 2, 10000)],
      );
      await check(980000, 40000, 0, 0);
      final sale = await db.postTrade(
        operationId: 'sale',
        sale: true,
        lines: [TradeLine(id, 1, 20000)],
      );
      await check(1000000, 30000, 20000, 10000);
      final expense = await db.postCash(
        operationId: 'expense',
        kind: CashKind.expense,
        amount: 5000,
        category: 'Transport',
        reason: 'Delivery',
      );
      await check(995000, 30000, 20000, 5000);
      final withdrawal = await db.postCash(
        operationId: 'withdrawal',
        kind: CashKind.withdrawal,
        amount: 2000,
        category: 'Owner',
        reason: 'Personal',
      );
      await check(993000, 30000, 20000, 5000);
      await db.cancelLatest(
        operationId: 'cancel-withdrawal',
        originalId: withdrawal,
        reason: 'Wrong amount',
      );
      await check(995000, 30000, 20000, 5000);
      await db.cancelLatest(
        operationId: 'cancel-expense',
        originalId: expense,
        reason: 'Wrong entry',
      );
      await check(1000000, 30000, 20000, 10000);
      await db.cancelLatest(
        operationId: 'cancel-sale',
        originalId: sale,
        reason: 'Wrong sale',
      );
      await check(980000, 40000, 0, 0);
      await db.cancelLatest(
        operationId: 'cancel-buy',
        originalId: buy,
        reason: 'Wrong purchase',
      );
      await check(1000000, 20000, 0, 0);
    },
  );
  test(
    'concurrent application submissions share one operation and retry returns the original',
    () async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.addProduct('Cable', 'C', '', 20000, null);
      final id = (await db.products()).single.read<String>('id');
      await db.openShop('open', 'Shop', 100000, []);
      final app = TradeApplication(db);
      final inputs = [DraftInput(id, 'Cable', '1', '1000', 0)];
      Future<String> submit() => app.post(
        operation: 'same',
        sale: false,
        inputs: inputs,
        freight: '0',
        note: '',
        reference: '',
      );
      final ids = await Future.wait([submit(), submit()]);
      expect(ids.toSet().length, 1);
      expect(await db.cash(), 0);
      expect(await submit(), ids.first);
      expect((await db.history()).length, 2);
      await db.verifyLedger();
    },
  );
  test('overflow is a validation issue rather than a build exception', () {
    final d = mapDraft(
      inputs: [
        const DraftInput('id', 'Cable', '9223372036854775807', '999999', 1),
      ],
      sale: false,
      freight: '0',
      cash: 100000,
    );
    expect(d.issue, 'Enter amounts within the supported range');
  });
}
