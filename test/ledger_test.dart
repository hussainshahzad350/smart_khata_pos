import 'dart:math';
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
    await db.openShop('open', 'Shop', 5000000, []);
  });
  tearDown(() => db.close());
  Future<String> cash(String op, CashKind kind, int amount) => db.postCash(
    operationId: op,
    kind: kind,
    amount: amount,
    category: 'Shop',
    reason: 'Test reason',
  );
  Future<String> buy() => db.postTrade(
    operationId: 'buy',
    sale: false,
    lines: [TradeLine(mouse, 20, 50000)],
  );
  Future<String> sell() => db.postTrade(
    operationId: 'sale',
    sale: true,
    lines: [TradeLine(mouse, 5, 70000)],
  );
  test('complete sample separates withdrawals and expenses', () async {
    await buy();
    await sell();
    await cash('expense', CashKind.expense, 20000);
    await cash('owner', CashKind.withdrawal, 50000);
    expect(await db.cash(), 4280000);
    expect(await db.stock(), 750000);
    final report = await db.report();
    expect(report.gross, 100000);
    expect(report.profit, 80000);
    expect(report.amounts['expense_paisa'], 20000);
    expect(report.amounts['withdrawal_paisa'], 50000);
    await db.verifyLedger();
  });
  test(
    'income, capital, cash counts and losses reconcile with signed profit',
    () async {
      await buy();
      await cash('capital', CashKind.investment, 100000);
      await cash('income', CashKind.income, 25000);
      await cash('short', CashKind.adjustment, 4100000);
      await db.postStockLoss(
        operationId: 'loss',
        productId: mouse,
        quantity: 3,
        reason: 'Damaged',
      );
      final report = await db.report();
      expect(report.amounts['cash_adjustment_paisa'], -25000);
      expect(report.amounts['stock_loss_paisa'], 150000);
      expect(report.profit, -150000);
      expect(await db.stock(), 850000);
      expect(await db.cash(), 4100000);
      await db.verifyLedger();
      await cash('surplus', CashKind.adjustment, 4110000);
      expect((await db.report()).amounts['cash_adjustment_paisa'], -15000);
    },
  );
  test(
    'latest-effective cancellation walks backwards across reversals',
    () async {
      final purchase = await buy();
      final sale = await sell();
      await expectLater(
        db.cancelLatest(
          operationId: 'wrong',
          originalId: purchase,
          reason: 'Mistake',
        ),
        throwsStateError,
      );
      final reversal = await db.cancelLatest(
        operationId: 'undo-sale',
        originalId: sale,
        reason: 'Mistake',
      );
      expect(
        await db.cancelLatest(
          operationId: 'undo-sale',
          originalId: sale,
          reason: 'Mistake',
        ),
        reversal,
      );
      expect(await db.cash(), 4000000);
      expect(await db.stock(), 1000000);
      expect((await db.transactionLines(reversal)), isEmpty);
      expect(await db.cancellableId(), purchase);
      await expectLater(
        db.cancelLatest(
          operationId: 'twice',
          originalId: sale,
          reason: 'Mistake',
        ),
        throwsStateError,
      );
      await expectLater(
        db.cancelLatest(
          operationId: 'reverse-reversal',
          originalId: reversal,
          reason: 'Mistake',
        ),
        throwsStateError,
      );
      await db.cancelLatest(
        operationId: 'undo-buy',
        originalId: purchase,
        reason: 'Mistake',
      );
      expect(await db.cash(), 5000000);
      expect(await db.stock(), 0);
      expect((await db.report()).profit, 0);
      expect(await db.cancellableId(), isNull);
      final opening = (await db.history()).last.read<String>('id');
      await expectLater(
        db.cancelLatest(
          operationId: 'opening',
          originalId: opening,
          reason: 'Mistake',
        ),
        throwsStateError,
      );
      expect((await db.history()).length, 5);
    },
  );
  test(
    'loss cancellation restores exact historical cost, even archived',
    () async {
      await buy();
      final loss = await db.postStockLoss(
        operationId: 'loss',
        productId: mouse,
        quantity: 7,
        reason: 'Missing',
      );
      await db.archive(mouse);
      await db.cancelLatest(
        operationId: 'undo',
        originalId: loss,
        reason: 'Found',
      );
      expect(await db.stock(), 1000000);
      expect((await db.products()).single.read<int>('quantity'), 20);
      expect((await db.report()).profit, 0);
      await db.verifyLedger();
    },
  );
  test(
    'reversal reports on its posting day with inclusive ranges and product filters',
    () async {
      await buy();
      final sale = await sell();
      await db.customStatement(
        "UPDATE transactions SET local_day='2026-01-01' WHERE type!='OPENING'",
      );
      await db.cancelLatest(
        operationId: 'undo',
        originalId: sale,
        reason: 'Correction',
      );
      final today = (await db.history()).first.read<String>('local_day');
      expect(
        (await db.report(from: '2026-01-01', to: '2026-01-01')).profit,
        100000,
      );
      final reversed = await db.report(from: today, to: today);
      expect(reversed.amounts['sales_paisa'], -350000);
      expect(reversed.profit, -100000);
      expect((await db.totals()).sales, -350000);
      expect(
        (await db.filteredHistory(type: 'REVERSAL', product: mouse)).length,
        1,
      );
      expect((await db.report(from: '2000-01-01', to: '2000-01-01')).profit, 0);
    },
  );
  test('invalid commands and insufficient funds leave ledger intact', () async {
    await expectLater(
      cash('excess', CashKind.expense, 5000001),
      throwsStateError,
    );
    await expectLater(
      cash('same', CashKind.adjustment, 5000000),
      throwsStateError,
    );
    await expectLater(
      db.postStockLoss(
        operationId: 'loss',
        productId: mouse,
        quantity: 1,
        reason: 'Missing',
      ),
      throwsStateError,
    );
    await expectLater(
      db.postCash(
        operationId: 'blank',
        kind: CashKind.income,
        amount: 1,
        category: '',
        reason: '',
      ),
      throwsArgumentError,
    );
    expect((await db.history()).length, 1);
    await cash('zero', CashKind.adjustment, 0);
    expect(await db.cash(), 0);
    expect((await db.report()).profit, -5000000);
  });
  test(
    'cancellation failure rolls back every inverse and corrected retry works',
    () async {
      await buy();
      final sale = await sell();
      await db.customStatement(
        "CREATE TRIGGER interrupt BEFORE UPDATE ON product_balances BEGIN SELECT RAISE(ABORT,'interrupted'); END",
      );
      await expectLater(
        db.cancelLatest(
          operationId: 'undo',
          originalId: sale,
          reason: 'Mistake',
        ),
        throwsA(anything),
      );
      expect((await db.history()).length, 3);
      expect(await db.cash(), 4350000);
      expect(await db.stock(), 750000);
      await db.customStatement('DROP TRIGGER interrupt');
      await db.cancelLatest(
        operationId: 'undo',
        originalId: sale,
        reason: 'Mistake',
      );
      expect(await db.cash(), 4000000);
      expect(await db.stock(), 1000000);
    },
  );
  test(
    'seeded mixed commands and reverse traversal preserve exact invariants',
    () async {
      await buy();
      final random = Random(42);
      for (var i = 0; i < 35; i++) {
        final kind = [
          CashKind.income,
          CashKind.expense,
          CashKind.investment,
          CashKind.withdrawal,
        ][random.nextInt(4)];
        await cash('mixed-$i', kind, random.nextInt(20000) + 1);
        await db.verifyLedger();
      }
      while (await db.cancellableId() != null) {
        final id = (await db.cancellableId())!;
        await db.cancelLatest(
          operationId: 'undo-$id',
          originalId: id,
          reason: 'Test unwind',
        );
        await db.verifyLedger();
      }
      expect(await db.cash(), 5000000);
      expect(await db.stock(), 0);
      expect((await db.report()).profit, 0);
    },
  );
}
