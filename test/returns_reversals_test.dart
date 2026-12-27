import 'dart:io';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:smart_khata_app/app/entry_card.dart';
import 'package:smart_khata_app/app/ledger_view.dart';
import 'package:smart_khata_app/app/redesign_models.dart';
import 'package:smart_khata_app/data/backup_service.dart';
import 'package:smart_khata_app/data/shop_database.dart';
import 'package:smart_khata_app/data/trade.dart';

void main() {
  late ShopDatabase db;
  late String mouse;
  late String cable;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = ShopDatabase.testing(NativeDatabase.memory());
    await db.addProduct('USB Mouse', 'M1', 'Accessories', 70000, 3);
    await db.addProduct('Type-C Cable', 'C1', 'Cables', 30000, 5);
    final prods = await db.products();
    mouse = prods
        .singleWhere((r) => r.read<String>('name') == 'USB Mouse')
        .read<String>('id');
    cable = prods
        .singleWhere((r) => r.read<String>('name') == 'Type-C Cable')
        .read<String>('id');
    await db.openShop('open', 'Al-Fajar Mobiles', 5000000, []);
  });

  tearDown(() => db.close());

  test(
    'partial and full SALE_RETURN (RESTOCK and DAMAGED_LOSS) with exact cost snapshot depletion, over-return rejection, and cash guard',
    () async {
      // Buy 3 mice at total 10,000 paisa (100 PKR for 3 pcs -> uneven unit cost ~3,333.33).
      // Use freight=100 on 3 @ 3300 = 9900 + 100 = 10,000 exact!
      await db.postTrade(
        operationId: 'buy-uneven',
        sale: false,
        lines: [TradeLine(mouse, 3, 3300)],
        freight: 100,
      );
      expect(await db.stock(), 10000);

      // Sell all 3 mice at 6,000 paisa each (total 18,000, cost snapshot 10,000).
      final saleId = await db.postTrade(
        operationId: 'sale-3',
        sale: true,
        lines: [TradeLine(mouse, 3, 6000)],
        note: 'PRIVATE-NOTE',
        reference: 'INTERNAL-REF',
      );
      final saleLine = (await db.transactionLines(saleId)).single;
      final saleLineId = saleLine.read<String>('id');
      expect(saleLine.read<int>('cost_paisa'), 10000);
      expect(await db.stock(), 0);
      expect(await db.cash(), 5000000 - 10000 + 18000);

      // Return 1 piece to stock (RESTOCK): restored cost = stockCost(10000, 3, 1) = 3333.
      final sr1 = await db.postSaleReturn(
        operationId: 'sr-1',
        originalSaleId: saleId,
        lines: [SaleReturnLineInput(originalLineId: saleLineId, quantity: 1)],
        reason: 'Wrong color',
      );
      // Idempotent retry returns exact same ID without double-posting.
      expect(
        await db.postSaleReturn(
          operationId: 'sr-1',
          originalSaleId: saleId,
          lines: [SaleReturnLineInput(originalLineId: saleLineId, quantity: 1)],
          reason: 'Wrong color',
        ),
        sr1,
      );
      expect(await db.stock(), 3333);
      expect(await db.cash(), 5000000 - 10000 + 18000 - 6000);
      final r1 = await db.report();
      expect(r1.amounts['sales_paisa'], 12000);
      expect(r1.amounts['cogs_paisa'], 6667);
      expect(r1.amounts['stock_loss_paisa'], 0);
      await db.verifyLedger();

      // Return 1 piece as DAMAGED_LOSS: remainingCost=6667, remainingQty=2 -> stockCost(6667,2,1)=3334.
      final sr2 = await db.postSaleReturn(
        operationId: 'sr-2',
        originalSaleId: saleId,
        lines: [
          SaleReturnLineInput(
            originalLineId: saleLineId,
            quantity: 1,
            damagedLoss: true,
          ),
        ],
        reason: 'Dead on arrival',
      );
      expect(sr2, isNot(sr1));
      // Stock must NOT increase on DAMAGED_LOSS!
      expect(await db.stock(), 3333);
      expect(
        (await db.products())
            .singleWhere((p) => p.read<String>('id') == mouse)
            .read<int>('quantity'),
        1,
      );
      expect(await db.cash(), 5000000 - 10000 + 18000 - 12000);
      final r2 = await db.report();
      expect(r2.amounts['sales_paisa'], 6000);
      expect(r2.amounts['cogs_paisa'], 3333);
      expect(r2.amounts['stock_loss_paisa'], 3334);
      await db.verifyLedger();

      // Over-return (trying to return 2 when only 1 remains) is rejected.
      await expectLater(
        db.postSaleReturn(
          operationId: 'sr-over',
          originalSaleId: saleId,
          lines: [SaleReturnLineInput(originalLineId: saleLineId, quantity: 2)],
          reason: 'Too many',
        ),
        throwsStateError,
      );

      // Drain cash below 6000 to verify insufficient cash guard.
      final curCash = await db.cash();
      final drainId = await db.postCash(
        operationId: 'drain',
        kind: CashKind.withdrawal,
        amount: curCash - 5000,
        category: 'Owner',
        reason: 'Drain for test',
      );
      await expectLater(
        db.postSaleReturn(
          operationId: 'sr-no-cash',
          originalSaleId: saleId,
          lines: [SaleReturnLineInput(originalLineId: saleLineId, quantity: 1)],
          reason: 'Needs 6000',
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('Not enough cash'),
          ),
        ),
      );

      // Reverse the cash drain so we can finish returning the final piece.
      await db.cancelLatest(
        operationId: 'undo-drain',
        originalId: drainId,
        reason: 'Put cash back',
      );

      // Final piece return (RESTOCK): exact remainingCost depletion = 10000 - 3333 - 3334 = 3333!
      await db.postSaleReturn(
        operationId: 'sr-3',
        originalSaleId: saleId,
        lines: [SaleReturnLineInput(originalLineId: saleLineId, quantity: 1)],
        reason: 'Final piece returned',
      );
      // Total restored cost across all 3 returns: 3333 + 3334 + 3333 == 10000 exact!
      expect(await db.stock(), 6666); // 2 restocked pieces (3333 + 3333)
      final r3 = await db.report();
      expect(r3.amounts['sales_paisa'], 0);
      expect(r3.amounts['cogs_paisa'], 0);
      expect(r3.amounts['stock_loss_paisa'], 3334);
      // Net profit over full buy(10000)->sell(18000)->2 restock + 1 damaged return == -3334!
      expect(r3.profit, -3334);
      await db.verifyLedger();

      // Further return on fully returned sale rejected.
      await expectLater(
        db.postSaleReturn(
          operationId: 'sr-4',
          originalSaleId: saleId,
          lines: [SaleReturnLineInput(originalLineId: saleLineId, quantity: 1)],
          reason: 'Nothing left',
        ),
        throwsStateError,
      );
    },
  );

  test(
    'PURCHASE_RETURN enforces stock cap with exact count and reconciles both positive and negative cost/freight variance in cogs_paisa',
    () async {
      // Purchase 1: 4 mice @ 10,000 + freight 4,000 -> total 44,000 (avg 11,000/pc).
      final p1 = await db.postTrade(
        operationId: 'p1',
        sale: false,
        lines: [TradeLine(mouse, 4, 10000)],
        freight: 4000,
      );
      final p1LineId = (await db.transactionLines(
        p1,
      )).single.read<String>('id');

      // Sell 2 mice -> 2 remain in stock at value 22,000.
      await db.postTrade(
        operationId: 's1',
        sale: true,
        lines: [TradeLine(mouse, 2, 15000)],
      );

      // Attempting to return 3 mice (4 bought, only 2 in stock) fails with exact stock count.
      await expectLater(
        db.postPurchaseReturn(
          operationId: 'pr-over-stock',
          originalPurchaseId: p1,
          lines: [
            PurchaseReturnLineInput(originalLineId: p1LineId, quantity: 3),
          ],
          reason: 'Excess',
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('Only 2 pieces of USB Mouse currently in stock'),
          ),
        ),
      );

      // POSITIVE VARIANCE: return 1 mouse from p1.
      // Supplier refunds unit price 10,000; removed stock cost = 11,000 -> variance = +1,000 in cogs_paisa!
      final prPos = await db.postPurchaseReturn(
        operationId: 'pr-pos',
        originalPurchaseId: p1,
        lines: [PurchaseReturnLineInput(originalLineId: p1LineId, quantity: 1)],
        reason: 'Defective mouse',
      );
      // Idempotent retry returns exact same ID.
      expect(
        await db.postPurchaseReturn(
          operationId: 'pr-pos',
          originalPurchaseId: p1,
          lines: [
            PurchaseReturnLineInput(originalLineId: p1LineId, quantity: 1),
          ],
          reason: 'Defective mouse',
        ),
        prPos,
      );
      final prPosHeader = await db.transactionHeader(prPos);
      expect(prPosHeader.read<int>('total_paisa'), 10000);
      expect(prPosHeader.read<int>('cogs_paisa'), 1000);
      expect(await db.stock(), 11000);
      await db.verifyLedger();

      // NEGATIVE VARIANCE: buy 3 more mice cheaply at 5,000 (total 15,000, no freight).
      // Stock is now 4 pcs @ 26,000 (avg 6,500/pc).
      await db.postTrade(
        operationId: 'p2',
        sale: false,
        lines: [TradeLine(mouse, 3, 5000)],
      );
      expect(await db.stock(), 26000);

      // Return 1 more mouse from p1 (orig unit price 10,000 > current avg 6,500).
      // Supplier refunds 10,000; removed stock cost = 6,500 -> variance = -3,500 in cogs_paisa!
      final prNeg = await db.postPurchaseReturn(
        operationId: 'pr-neg',
        originalPurchaseId: p1,
        lines: [PurchaseReturnLineInput(originalLineId: p1LineId, quantity: 1)],
        reason: 'Old batch return',
      );
      final prNegHeader = await db.transactionHeader(prNeg);
      expect(prNegHeader.read<int>('total_paisa'), 10000);
      expect(prNegHeader.read<int>('cogs_paisa'), -3500);
      expect(await db.stock(), 19500);
      await db.verifyLedger();
    },
  );

  test(
    'reverseEntry reverses older cash ops with cash >= 0 guard and idempotency, and blocks non-reversible types',
    () async {
      final expId = await db.postCash(
        operationId: 'exp',
        kind: CashKind.expense,
        amount: 20000,
        category: 'Shop',
        reason: 'Rent',
      );
      final wdId = await db.postCash(
        operationId: 'wd',
        kind: CashKind.withdrawal,
        amount: 50000,
        category: 'Owner',
        reason: 'Draw',
      );
      final incId = await db.postCash(
        operationId: 'inc',
        kind: CashKind.income,
        amount: 300000,
        category: 'Repair',
        reason: 'Fix',
      );
      final invId = await db.postCash(
        operationId: 'inv',
        kind: CashKind.investment,
        amount: 400000,
        category: 'Capital',
        reason: 'Top up',
      );
      // Post a later entry so all four above are older non-latest entries.
      final adjId = await db.postCash(
        operationId: 'adj',
        kind: CashKind.adjustment,
        amount: 5600000,
        category: 'Other',
        reason: 'Count',
      );
      final buyId = await db.postTrade(
        operationId: 'buy-later',
        sale: false,
        lines: [TradeLine(cable, 1, 10000)],
      );

      // Reversing older EXPENSE and WITHDRAWAL (both increase cash) succeeds.
      final revExp = await db.reverseEntry(
        operationId: 'rev-exp',
        originalId: expId,
        reason: 'Duplicate rent',
      );
      expect(
        await db.reverseEntry(
          operationId: 'rev-exp',
          originalId: expId,
          reason: 'Duplicate rent',
        ),
        revExp,
      );
      await db.reverseEntry(
        operationId: 'rev-wd',
        originalId: wdId,
        reason: 'Cancelled draw',
      );
      await db.verifyLedger();

      // Double-reversing throws.
      await expectLater(
        db.reverseEntry(
          operationId: 'rev-exp-2',
          originalId: expId,
          reason: 'Again',
        ),
        throwsStateError,
      );

      // Drain cash below 300,000 to verify cash >= 0 guard on INCOME and INVESTMENT reversals.
      final curCash = await db.cash();
      final drain = await db.postCash(
        operationId: 'drain-2',
        kind: CashKind.withdrawal,
        amount: curCash - 100000,
        category: 'Owner',
        reason: 'Low cash',
      );
      await expectLater(
        db.reverseEntry(
          operationId: 'rev-inc-blocked',
          originalId: incId,
          reason: 'No cash',
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('Not enough cash'),
          ),
        ),
      );
      await expectLater(
        db.reverseEntry(
          operationId: 'rev-inv-blocked',
          originalId: invId,
          reason: 'No cash',
        ),
        throwsStateError,
      );

      // Restore cash and reverse both INCOME and cash INVESTMENT.
      await db.cancelLatest(
        operationId: 'undo-drain-2',
        originalId: drain,
        reason: 'Restore',
      );
      await db.reverseEntry(
        operationId: 'rev-inc',
        originalId: incId,
        reason: 'Mistake',
      );
      await db.reverseEntry(
        operationId: 'rev-inv',
        originalId: invId,
        reason: 'Mistake',
      );
      await db.verifyLedger();

      // Non-reversible types (OPENING, CASH_ADJUSTMENT, PURCHASE, REVERSAL) are rejected.
      final openingId = (await db.history()).last.read<String>('id');
      for (final badId in [openingId, adjId, buyId, revExp]) {
        await expectLater(
          db.reverseEntry(
            operationId: 'bad-$badId',
            originalId: badId,
            reason: 'Not allowed',
          ),
          throwsStateError,
        );
      }
    },
  );

  test(
    'reverseEntry on older Existing stock added enforces stock guard, handles shifted weighted cost variance, and passes backup validation',
    () async {
      final dir = await Directory.systemTemp.createTemp('khata-exstock-rev-');
      final file = File(p.join(dir.path, 'shop.sqlite'));
      final diskDb = ShopDatabase.testing(NativeDatabase(file));
      try {
        await diskDb.addProduct('USB Cable', 'C', '', 30000, null);
        final prod = (await diskDb.products()).single.read<String>('id');
        await diskDb.openShop('open', 'Shop', 500000, []);

        // Add 2 pieces existing stock @ 10,000 each (origValue = 20,000).
        final exId = await diskDb.postExistingStock(
          operationId: 'ex-1',
          productId: prod,
          quantity: 2,
          unitCost: 10000,
        );
        // Buy 2 more @ 15,000 each (4 pcs @ 50,000).
        await diskDb.postTrade(
          operationId: 'buy-1',
          sale: false,
          lines: [TradeLine(prod, 2, 15000)],
        );
        // Sell 3 pieces -> only 1 remains (less than addedQty=2).
        final s1 = await diskDb.postTrade(
          operationId: 'sell-3',
          sale: true,
          lines: [TradeLine(prod, 3, 25000)],
        );
        await expectLater(
          diskDb.reverseEntry(
            operationId: 'rev-ex-blocked',
            originalId: exId,
            reason: 'Not enough stock',
          ),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains('Only 1 piece of USB Cable currently in stock'),
            ),
          ),
        );

        // Return 1 piece from sale so currentQty == 2 == addedQty,
        // while currentValue = 25,000 != origValue (20,000)!
        final s1LineId = (await diskDb.transactionLines(
          s1,
        )).single.read<String>('id');
        await diskDb.postSaleReturn(
          operationId: 'sr-back-1',
          originalSaleId: s1,
          lines: [SaleReturnLineInput(originalLineId: s1LineId, quantity: 1)],
          reason: 'Return 1',
        );
        expect(await diskDb.stock(), 25000);

        // Now reverse older Existing stock added: removes 2 pcs @ 25,000,
        // books +5,000 variance to cogs_paisa, leaves product_balances at (0, 0)!
        final revEx = await diskDb.reverseEntry(
          operationId: 'rev-ex-ok',
          originalId: exId,
          reason: 'Already counted in opening',
        );
        final revHeader = await diskDb.transactionHeader(revEx);
        expect(revHeader.read<int>('investment_paisa'), -20000);
        expect(revHeader.read<int>('cogs_paisa'), 5000);
        expect(await diskDb.stock(), 0);
        await diskDb.verifyLedger();

        // Backup + validateDatabase must accept the cost-variance stock reversal!
        final service = BackupService(diskDb, file);
        final artifact = await service.createBackup();
        final preview = await service.inspect(artifact.file);
        expect(preview.stock, 0);
        await preview.file.delete();
      } finally {
        await diskDb.close();
        await dir.delete(recursive: true);
      }
    },
  );

  test(
    'cancelLatest works on latest return and guards cancelling original with unreversed returns',
    () async {
      await db.postTrade(
        operationId: 'buy',
        sale: false,
        lines: [TradeLine(mouse, 5, 40000)],
      );
      final saleId = await db.postTrade(
        operationId: 'sale',
        sale: true,
        lines: [TradeLine(mouse, 3, 70000)],
      );
      final lineId = (await db.transactionLines(
        saleId,
      )).single.read<String>('id');
      final srId = await db.postSaleReturn(
        operationId: 'sr',
        originalSaleId: saleId,
        lines: [SaleReturnLineInput(originalLineId: lineId, quantity: 1)],
        reason: 'Wrong item',
      );

      // Latest cancellable entry is SR001, not S001.
      expect(await db.cancellableId(), srId);
      await expectLater(
        db.cancelLatest(
          operationId: 'bad-cancel-sale',
          originalId: saleId,
          reason: 'Has return',
        ),
        throwsStateError,
      );

      // Cancel SR001 via cancelLatest -> restores S001's returnable qty to full 3!
      await db.cancelLatest(
        operationId: 'cancel-sr',
        originalId: srId,
        reason: 'Customer kept item',
      );
      await db.verifyLedger();
      expect(await db.cancellableId(), saleId);

      final q = RedesignQueries(db);
      final linesAfter = await q.returnableLines(saleId);
      expect(linesAfter.single.remainingReturnableQty, 3);
      expect(linesAfter.single.alreadyReturnedQty, 0);
      expect((await q.receipt(saleId)).returnStatus, ReceiptReturnStatus.none);

      // Now S001 can be cancelled via cancelLatest!
      await db.cancelLatest(
        operationId: 'cancel-sale',
        originalId: saleId,
        reason: 'Void sale',
      );
      await db.verifyLedger();
    },
  );

  test(
    'RedesignQueries, TransactionDetail, ReceiptData privacy, ReturnApplication, and history/entry helpers integrate cleanly',
    () async {
      final app = ReturnApplication(db);
      final q = RedesignQueries(db);

      final buyId = await db.postTrade(
        operationId: 'buy',
        sale: false,
        lines: [TradeLine(mouse, 5, 40000), TradeLine(cable, 4, 15000)],
        freight: 2000,
      );
      final saleId = await db.postTrade(
        operationId: 'sale',
        sale: true,
        lines: [TradeLine(mouse, 2, 70000), TradeLine(cable, 2, 30000)],
        note: 'OWNER-SECRET-NOTE',
        reference: 'OWNER-REF-99',
      );
      final expId = await db.postCash(
        operationId: 'exp',
        kind: CashKind.expense,
        amount: 5000,
        category: 'Tea',
        reason: 'Morning',
      );
      final buyLine = (await db.transactionLines(
        buyId,
      )).firstWhere((l) => l.read<String>('product_id') == mouse);
      final saleLines = await db.transactionLines(saleId);
      final saleMouseLine = saleLines.firstWhere(
        (l) => l.read<String>('product_id') == mouse,
      );
      final saleCableLine = saleLines.firstWhere(
        (l) => l.read<String>('product_id') == cable,
      );

      // Before returns: sale detail has canReturn=true, canCancel=false (exp is latest).
      final saleDetailBefore = await q.detail(saleId);
      expect(saleDetailBefore.canCancel, isFalse);
      expect(saleDetailBefore.canReverse, isFalse);
      expect(saleDetailBefore.canReturn, isTrue);
      expect(saleDetailBefore.returnStatus, ReceiptReturnStatus.none);
      expect(saleDetailBefore.returnableLines.length, 2);

      // Partial sale return via ReturnApplication.
      final sr1Id = await app.postSaleReturn(
        operationId: 'app-sr-1',
        originalSaleId: saleId,
        lines: [
          SaleReturnLineInput(
            originalLineId: saleMouseLine.read<String>('id'),
            quantity: 1,
            damagedLoss: true,
          ),
        ],
        reason: 'Cracked scroll wheel',
      );
      final pr1Id = await app.postPurchaseReturn(
        operationId: 'app-pr-1',
        originalPurchaseId: buyId,
        lines: [
          PurchaseReturnLineInput(
            originalLineId: buyLine.read<String>('id'),
            quantity: 1,
          ),
        ],
        reason: 'Damaged box from supplier',
      );

      // Older expense is now reversible via ReturnApplication.
      final expDetail = await q.detail(expId);
      expect(expDetail.canCancel, isFalse);
      expect(expDetail.canReverse, isTrue);
      expect(expDetail.reverseBlockedReason, isNull);
      expect(expDetail.reversalCashImpact, 5000);
      await app.reverseEntry(
        operationId: 'app-rev-exp',
        originalId: expId,
        reason: 'Duplicate tea entry',
      );

      // Verify numbering (SR001 / PR001) and bidirectional links.
      final srDetail = await q.detail(sr1Id);
      expect(srDetail.number, 'SR001');
      expect(srDetail.title, 'Sale return');
      expect(srDetail.linkedOriginalId, saleId);
      expect(srDetail.linkedOriginalNumber, 'S001');
      expect(srDetail.itemDispositions, ['DAMAGED_LOSS']);
      expect(srDetail.reason, 'Cracked scroll wheel');

      final prDetail = await q.detail(pr1Id);
      expect(prDetail.number, 'PR001');
      expect(prDetail.title, 'Purchase return');
      expect(prDetail.linkedOriginalId, buyId);
      expect(prDetail.linkedOriginalNumber, 'P001');

      final saleDetailMid = await q.detail(saleId);
      expect(saleDetailMid.returnStatus, ReceiptReturnStatus.partial);
      expect(saleDetailMid.linkedReturns.length, 1);
      expect(saleDetailMid.linkedReturns.single.number, 'SR001');
      expect(saleDetailMid.linkedReturns.single.id, sr1Id);

      // Receipt privacy & return status checks (partial).
      final partialReceipt = await q.receipt(saleId);
      expect(partialReceipt.returnStatus, ReceiptReturnStatus.partial);
      expect(partialReceipt.text, contains('Partially returned'));
      expect(partialReceipt.text, isNot(contains('OWNER-SECRET-NOTE')));
      expect(partialReceipt.text, isNot(contains('OWNER-REF-99')));
      expect(partialReceipt.text, isNot(contains('cost')));
      expect(partialReceipt.text, isNot(contains('profit')));
      expect(partialReceipt.text, isNot(contains('freight')));
      expect(partialReceipt.text, isNot(contains(saleId)));

      // Return remaining items -> receipt becomes Returned (full), canReturn becomes false.
      await app.postSaleReturn(
        operationId: 'app-sr-2',
        originalSaleId: saleId,
        lines: [
          SaleReturnLineInput(
            originalLineId: saleMouseLine.read<String>('id'),
            quantity: 1,
          ),
          SaleReturnLineInput(
            originalLineId: saleCableLine.read<String>('id'),
            quantity: 2,
          ),
        ],
        reason: 'Rest of order returned',
      );
      final fullReceipt = await q.receipt(saleId);
      expect(fullReceipt.returnStatus, ReceiptReturnStatus.full);
      expect(fullReceipt.text, contains('Returned'));
      expect(fullReceipt.text, isNot(contains('Partially returned')));
      expect((await q.detail(saleId)).canReturn, isFalse);

      // History filters: SALE includes SALE_RETURN; PURCHASE includes PURCHASE_RETURN.
      final salesFeed = await q.activity(filter: 'SALE');
      expect(
        salesFeed.map((a) => a.type),
        containsAll(['SALE', 'SALE_RETURN']),
      );
      expect(salesFeed.map((a) => a.type), isNot(contains('PURCHASE_RETURN')));
      final srItem = salesFeed.firstWhere((a) => a.id == sr1Id);
      expect(srItem.displayTitle, 'USB Mouse');
      expect(srItem.displaySubtitle, 'Sale return · ${srItem.postedTime}');
      expect(srItem.amount, -70000);

      final purchaseFeed = await q.activity(filter: 'PURCHASE');
      expect(
        purchaseFeed.map((a) => a.type),
        containsAll(['PURCHASE', 'PURCHASE_RETURN']),
      );
      expect(purchaseFeed.map((a) => a.type), isNot(contains('SALE_RETURN')));
      final prItem = purchaseFeed.firstWhere((a) => a.id == pr1Id);
      expect(prItem.displayTitle, 'USB Mouse');
      expect(prItem.displaySubtitle, 'Purchase return · ${prItem.postedTime}');
      expect(prItem.amount, 40000);

      // Label, icon, reference, and matchesHistoryType helpers.
      expect(recordLabel('SALE_RETURN'), 'Sale return');
      expect(recordLabel('PURCHASE_RETURN'), 'Purchase return');
      expect(entryLabel('SALE_RETURN'), 'Sale return');
      expect(entryLabel('PURCHASE_RETURN'), 'Purchase return');
      expect(entryIcon('SALE_RETURN'), isNotNull);
      expect(entryIcon('PURCHASE_RETURN'), isNotNull);
      expect(
        entryReference(await db.transactionHeader(sr1Id)),
        startsWith('SR'),
      );
      expect(
        entryReference(await db.transactionHeader(pr1Id)),
        startsWith('PR'),
      );
      expect(matchesHistoryType('SALE_RETURN', 'SALE'), isTrue);
      expect(matchesHistoryType('SALE_RETURN', 'PURCHASE'), isFalse);
      expect(matchesHistoryType('PURCHASE_RETURN', 'PURCHASE'), isTrue);
      expect(matchesHistoryType('PURCHASE_RETURN', 'SALE'), isFalse);
    },
  );
}
