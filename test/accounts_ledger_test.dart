import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:smart_khata_app/data/backup_service.dart';
import 'package:smart_khata_app/data/shop_database.dart';
import 'package:smart_khata_app/data/trade.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory dir;
  late File dbFile;
  late ShopDatabase db;
  late String cableId;
  late String phoneId;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('smart_khata_b2_');
    dbFile = File(p.join(dir.path, 'smart_khata.sqlite'));
    db = ShopDatabase.testing(NativeDatabase(dbFile));
    await db.addProduct('USB-C Cable', 'CAB1', 'Cables', 100000, 2);
    await db.addProduct(
      'Demo Phone',
      'PHN1',
      'Phones',
      5000000,
      1,
      trackingMode: TrackingMode.imei,
    );
    final prods = await db.products();
    cableId = prods
        .firstWhere((r) => r.read<String>('code') == 'CAB1')
        .read('id');
    phoneId = prods
        .firstWhere((r) => r.read<String>('code') == 'PHN1')
        .read('id');
    // Opening: PKR 20,000 cash + 10 cables @ PKR 600 (PKR 6,000 stock).
    await db.openShop('op-open', 'Smart Khata Test Shop', 2000000, [
      OpeningLine(cableId, 10, 60000),
    ]);
  });

  tearDown(() async {
    await db.close();
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  });

  group('Account CRUD, opening balances, and overview', () {
    test(
      'creates accounts with/without phone, posts auditable opening balances without touching Profit or Cash, supports edit/archive/unarchive',
      () async {
        final startCash = await db.cash();
        final startStock = await db.stock();
        final startProfit = (await db.report()).profit;

        // Receivable opening balance (+PKR 5,000) with phone
        final aliId = await db.createAccount(
          name: '  Ali Traders  ',
          phone: ' 0300 1234567 ',
          note: ' Old ledger balance ',
          openingBalancePaisa: 500000,
          operationId: 'ao-ali',
        );
        // Retry with same operationId returns same account without double posting.
        final aliRetry = await db.createAccount(
          name: 'Ali Traders',
          openingBalancePaisa: 500000,
          operationId: 'ao-ali',
        );
        expect(aliRetry, aliId);

        // Payable opening balance (-PKR 3,000) without phone
        final bilalId = await db.createAccount(
          name: 'Bilal Wholesale',
          phone: '   ',
          openingBalancePaisa: -300000,
        );

        // Zero opening balance account
        final emptyId = await db.createAccount(name: 'Zero Walk-in');

        expect(await db.cash(), startCash);
        expect(await db.stock(), startStock);
        expect((await db.report()).profit, startProfit);
        expect(await db.accountBalance(aliId), 500000);
        expect(await db.accountBalance(bilalId), -300000);
        expect(await db.accountBalance(emptyId), 0);

        final ali = (await db.getAccount(aliId))!;
        expect(ali.name, 'Ali Traders');
        expect(ali.phone, '0300 1234567');
        expect(ali.note, 'Old ledger balance');
        expect(ali.active, isTrue);

        final bilal = (await db.getAccount(bilalId))!;
        expect(bilal.phone, isNull);

        final overview = await db.accountsOverview();
        expect(overview.accounts.length, 3);
        expect(overview.totalReceivablesPaisa, 500000);
        expect(overview.totalPayablesPaisa, 300000);
        expect(overview.netBalancePaisa, 200000);

        // Search by name and phone
        expect((await db.listAccounts(query: 'bilal')).single.id, bilalId);
        expect((await db.listAccounts(query: '1234567')).single.id, aliId);

        // Edit metadata leaves balance intact
        await db.updateAccount(
          id: aliId,
          name: 'Ali Mobile Hub',
          phone: '03219999999',
          note: 'Updated note',
        );
        final updatedAli = (await db.getAccount(aliId))!;
        expect(updatedAli.name, 'Ali Mobile Hub');
        expect(updatedAli.phone, '03219999999');
        expect(updatedAli.balancePaisa, 500000);

        // Archive returns warning flag when balance is non-zero, hides from default list,
        // still preserves totals in accountsOverview, and blocks new trades.
        final archAli = await db.archiveAccount(aliId);
        expect(archAli.hasBalanceWarning, isTrue);
        expect(archAli.balancePaisa, 500000);

        final archEmpty = await db.archiveAccount(emptyId);
        expect(archEmpty.hasBalanceWarning, isFalse);

        final activeList = await db.listAccounts();
        expect(activeList.map((a) => a.id), [bilalId]);
        expect((await db.listAccounts(includeArchived: true)).length, 3);
        expect((await db.accountsOverview()).totalReceivablesPaisa, 500000);

        await expectLater(
          db.postTrade(
            operationId: 'blocked-arch',
            sale: true,
            lines: [TradeLine(cableId, 1, 100000)],
            accountId: aliId,
            paidPaisa: 0,
          ),
          throwsStateError,
        );

        // Unarchive restores visibility
        await db.unarchiveAccount(aliId);
        expect((await db.listAccounts()).length, 2);
        await db.verifyLedger();
      },
    );

    test('rejects blank account names', () async {
      await expectLater(db.createAccount(name: '   '), throwsArgumentError);
    });
  });

  group('Udhaar trades (full cash, partial udhaar, full udhaar)', () {
    test(
      'Sell: full cash, partial udhaar, full udhaar recognize profit on trade date and move cash only by paidPaisa',
      () async {
        final aliId = await db.createAccount(name: 'Ali');
        final startCash = await db.cash(); // 2,000,000

        // 1. Account full cash: sell 2 @ PKR 1,000 (total 200,000, cost 120,000, profit 80,000)
        await db.postTrade(
          operationId: 's-full-cash',
          sale: true,
          lines: [TradeLine(cableId, 2, 100000)],
          accountId: aliId,
          paidPaisa: 200000,
        );
        expect(await db.cash(), startCash + 200000);
        expect(await db.accountBalance(aliId), 0);
        expect((await db.report()).profit, 80000);

        // 2. Account partial udhaar: sell 2 @ PKR 1,000, paid PKR 700 (70,000), credit 130,000
        await db.postTrade(
          operationId: 's-partial',
          sale: true,
          lines: [TradeLine(cableId, 2, 100000)],
          accountId: aliId,
          paidPaisa: 70000,
        );
        expect(await db.cash(), startCash + 270000);
        expect(await db.accountBalance(aliId), 130000);
        expect((await db.report()).profit, 160000);

        // 3. Account full udhaar: sell 1 @ PKR 1,000, paid 0, credit 100,000
        await db.postTrade(
          operationId: 's-full-udhaar',
          sale: true,
          lines: [TradeLine(cableId, 1, 100000)],
          accountId: aliId,
          paidPaisa: 0,
        );
        expect(await db.cash(), startCash + 270000);
        expect(await db.accountBalance(aliId), 230000);
        expect((await db.report()).profit, 200000);

        // Walk-in rejects partial payment
        await expectLater(
          db.postTrade(
            operationId: 'walkin-partial',
            sale: true,
            lines: [TradeLine(cableId, 1, 100000)],
            paidPaisa: 50000,
          ),
          throwsArgumentError,
        );

        // Rejects paidPaisa > total or < 0
        await expectLater(
          db.postTrade(
            operationId: 'over-paid',
            sale: true,
            lines: [TradeLine(cableId, 1, 100000)],
            accountId: aliId,
            paidPaisa: 100001,
          ),
          throwsArgumentError,
        );
        await expectLater(
          db.postTrade(
            operationId: 'neg-paid',
            sale: true,
            lines: [TradeLine(cableId, 1, 100000)],
            accountId: aliId,
            paidPaisa: -1,
          ),
          throwsArgumentError,
        );
        await db.verifyLedger();
      },
    );

    test(
      'Buy: validates cash only against paidPaisa (allows full udhaar buy with 0 drawer cash)',
      () async {
        final bilalId = await db.createAccount(name: 'Bilal Supplier');
        // Withdraw all cash so drawer = 0.
        await db.postCash(
          operationId: 'empty-drawer',
          kind: CashKind.withdrawal,
          amount: await db.cash(),
          category: 'Owner',
          reason: 'Clear drawer',
        );
        expect(await db.cash(), 0);

        // Full cash buy fails
        await expectLater(
          db.postTrade(
            operationId: 'b-fail',
            sale: false,
            lines: [TradeLine(cableId, 1, 60000)],
            accountId: bilalId,
            paidPaisa: 60000,
          ),
          throwsStateError,
        );

        // Full udhaar buy succeeds even with PKR 0 cash!
        await db.postTrade(
          operationId: 'b-full-udhaar',
          sale: false,
          lines: [TradeLine(cableId, 5, 60000)],
          accountId: bilalId,
          paidPaisa: 0,
        );
        expect(await db.cash(), 0);
        expect(await db.accountBalance(bilalId), -300000);
        expect((await db.report()).profit, 0);

        // Add PKR 1,000 cash, then partial udhaar buy of PKR 2,400 paying PKR 1,000
        await db.postCash(
          operationId: 'add-cash',
          kind: CashKind.investment,
          amount: 100000,
          category: 'Owner',
          reason: 'Cash in',
        );
        await db.postTrade(
          operationId: 'b-partial',
          sale: false,
          lines: [TradeLine(cableId, 4, 60000)],
          accountId: bilalId,
          paidPaisa: 100000,
        );
        expect(await db.cash(), 0);
        expect(await db.accountBalance(bilalId), -440000);
        expect((await db.report()).profit, 0);
        await db.verifyLedger();
      },
    );

    test(
      'IMEI-tracked udhaar purchase and sale stay linked to invoice, lines, and IMEIs in accountHistory',
      () async {
        final supplierId = await db.createAccount(name: 'Phone Hub');
        final customerId = await db.createAccount(name: 'Usman');
        const imei1 = '356938035643809';

        await db.postTrade(
          operationId: 'imei-buy',
          sale: false,
          lines: [
            TradeLine(
              phoneId,
              1,
              4000000,
              imeiUnits: const [ImeiUnitInput(imei1: imei1)],
            ),
          ],
          accountId: supplierId,
          paidPaisa: 1000000,
          reference: 'SUP-99',
        );
        final unitId = (await db.inStockImeiUnits(
          phoneId,
        )).single.read<String>('id');

        await db.postTrade(
          operationId: 'imei-sale',
          sale: true,
          lines: [
            TradeLine(phoneId, 1, 5000000, imeiUnitIds: [unitId]),
          ],
          accountId: customerId,
          paidPaisa: 0,
        );

        final hist = await db.accountHistory(customerId);
        expect(hist.length, 1);
        expect(hist.single.type, 'SALE');
        expect(hist.single.paidPaisa, 0);
        expect(hist.single.accountDeltaPaisa, 5000000);
        expect(hist.single.lines.length, 1);
        expect(hist.single.imeiUnits.single.read<String>('imei1'), imei1);
        expect(await db.accountBalance(supplierId), -3000000);
        expect(await db.accountBalance(customerId), 5000000);
        expect((await db.report()).profit, 1000000);
        await db.verifyLedger();
      },
    );
  });

  group('RECEIVE and PAY settlements', () {
    test(
      'RECEIVE allows customer overpayment advance with flag and zero Profit impact; PAY enforces drawer cash',
      () async {
        final aliId = await db.createAccount(name: 'Ali');
        final bilalId = await db.createAccount(name: 'Bilal');

        await db.postTrade(
          operationId: 's1',
          sale: true,
          lines: [TradeLine(cableId, 2, 100000)],
          accountId: aliId,
          paidPaisa: 0,
        );
        await db.postTrade(
          operationId: 'b1',
          sale: false,
          lines: [TradeLine(cableId, 2, 60000)],
          accountId: bilalId,
          paidPaisa: 0,
        );
        final profitBefore = (await db.report()).profit; // 80,000
        final cashBefore = await db.cash();

        // Partial receive (PKR 500)
        final r1 = await db.postReceive(
          operationId: 'rcv-1',
          accountId: aliId,
          amountPaisa: 50000,
          note: 'Cash installment',
        );
        expect(r1.previousBalancePaisa, 200000);
        expect(r1.newBalancePaisa, 150000);
        expect(r1.isAdvance, isFalse);
        expect(r1.crossedIntoAdvance, isFalse);
        expect(await db.cash(), cashBefore + 50000);

        // Overpayment receive (PKR 2,000 when PKR 1,500 owed -> -50,000 advance)
        final r2 = await db.postReceive(
          operationId: 'rcv-2',
          accountId: aliId,
          amountPaisa: 200000,
        );
        expect(r2.previousBalancePaisa, 150000);
        expect(r2.newBalancePaisa, -50000);
        expect(r2.isAdvance, isTrue);
        expect(r2.crossedIntoAdvance, isTrue);
        expect(await db.accountBalance(aliId), -50000);
        expect((await db.report()).profit, profitBefore);

        // Idempotent retry does not double-post
        final r2Retry = await db.postReceive(
          operationId: 'rcv-2',
          accountId: aliId,
          amountPaisa: 200000,
        );
        expect(r2Retry.transactionId, r2.transactionId);
        expect(r2Retry.replayed, isTrue);
        expect(await db.accountBalance(aliId), -50000);

        // PAY insufficient cash guard
        await expectLater(
          db.postPay(
            operationId: 'pay-too-big',
            accountId: bilalId,
            amountPaisa: (await db.cash()) + 1,
          ),
          throwsStateError,
        );

        // Valid PAY reduces payable (and zero Profit impact)
        final p1 = await db.postPay(
          operationId: 'pay-1',
          accountId: bilalId,
          amountPaisa: 120000,
        );
        expect(p1.previousBalancePaisa, -120000);
        expect(p1.newBalancePaisa, 0);
        expect(p1.isAdvance, isFalse);
        expect((await db.report()).profit, profitBefore);
        await db.verifyLedger();
      },
    );
  });

  group('2-option return settlement on account-linked trades', () {
    test(
      'Sale return supports adjustAccount and refundCash on udhaar and cash-paid account sales',
      () async {
        final aliId = await db.createAccount(name: 'Ali');

        // Udhaar sale: 4 @ PKR 1,000, paid 0
        final saleId = await db.postTrade(
          operationId: 'sr-sale',
          sale: true,
          lines: [TradeLine(cableId, 4, 100000)],
          accountId: aliId,
          paidPaisa: 0,
        );
        final lineId = (await db.transactionLines(
          saleId,
        )).single.read<String>('id');
        final cashAfterSale = await db.cash();

        // Missing settlement choice rejected on account-linked sale
        await expectLater(
          db.postSaleReturn(
            operationId: 'sr-missing',
            originalSaleId: saleId,
            lines: [SaleReturnLineInput(originalLineId: lineId, quantity: 1)],
            reason: 'Returned',
          ),
          throwsArgumentError,
        );

        // Option 1: adjustAccount -> balance drops 100,000, drawer cash untouched
        await db.postSaleReturn(
          operationId: 'sr-adj',
          originalSaleId: saleId,
          lines: [SaleReturnLineInput(originalLineId: lineId, quantity: 1)],
          reason: 'Adjust balance',
          settlement: ReturnSettlement.adjustAccount,
        );
        expect(await db.cash(), cashAfterSale);
        expect(await db.accountBalance(aliId), 300000);

        // Option 2: refundCash -> cash drops 100,000, balance untouched
        await db.postSaleReturn(
          operationId: 'sr-cash',
          originalSaleId: saleId,
          lines: [SaleReturnLineInput(originalLineId: lineId, quantity: 1)],
          reason: 'Cash back',
          settlement: ReturnSettlement.refundCash,
        );
        expect(await db.cash(), cashAfterSale - 100000);
        expect(await db.accountBalance(aliId), 300000);

        // Cash-paid account-linked sale: both adjustAccount (store credit) and refundCash work
        final cashPaidSaleId = await db.postTrade(
          operationId: 'sr-sale-cash',
          sale: true,
          lines: [TradeLine(cableId, 2, 100000)],
          accountId: aliId,
          paidPaisa: 200000,
        );
        final cashLineId = (await db.transactionLines(
          cashPaidSaleId,
        )).single.read<String>('id');
        final cashBefore = await db.cash();
        final balBefore = await db.accountBalance(aliId);

        await db.postSaleReturn(
          operationId: 'sr-cp-adj',
          originalSaleId: cashPaidSaleId,
          lines: [SaleReturnLineInput(originalLineId: cashLineId, quantity: 1)],
          reason: 'Store credit',
          settlement: ReturnSettlement.adjustAccount,
        );
        expect(await db.cash(), cashBefore);
        expect(await db.accountBalance(aliId), balBefore - 100000);

        await db.postSaleReturn(
          operationId: 'sr-cp-cash',
          originalSaleId: cashPaidSaleId,
          lines: [SaleReturnLineInput(originalLineId: cashLineId, quantity: 1)],
          reason: 'Cash refund',
          settlement: ReturnSettlement.refundCash,
        );
        expect(await db.cash(), cashBefore - 100000);
        expect(await db.accountBalance(aliId), balBefore - 100000);

        // Walk-in sale rejects adjustAccount
        final walkinId = await db.postTrade(
          operationId: 'walkin-sale',
          sale: true,
          lines: [TradeLine(cableId, 1, 100000)],
        );
        final walkinLineId = (await db.transactionLines(
          walkinId,
        )).single.read<String>('id');
        await expectLater(
          db.postSaleReturn(
            operationId: 'walkin-adj-fail',
            originalSaleId: walkinId,
            lines: [
              SaleReturnLineInput(originalLineId: walkinLineId, quantity: 1),
            ],
            reason: 'No account',
            settlement: ReturnSettlement.adjustAccount,
          ),
          throwsArgumentError,
        );
        await db.verifyLedger();
      },
    );

    test(
      'Purchase return supports adjustAccount and refundCash on udhaar and cash-paid account purchases',
      () async {
        final bilalId = await db.createAccount(name: 'Bilal');

        final buyId = await db.postTrade(
          operationId: 'pr-buy',
          sale: false,
          lines: [TradeLine(cableId, 4, 60000)],
          accountId: bilalId,
          paidPaisa: 0,
        );
        final lineId = (await db.transactionLines(
          buyId,
        )).single.read<String>('id');
        final cashAfterBuy = await db.cash();

        // Option 1: adjustAccount -> payable drops by 60,000, cash untouched
        await db.postPurchaseReturn(
          operationId: 'pr-adj',
          originalPurchaseId: buyId,
          lines: [PurchaseReturnLineInput(originalLineId: lineId, quantity: 1)],
          reason: 'Defective',
          settlement: ReturnSettlement.adjustAccount,
        );
        expect(await db.cash(), cashAfterBuy);
        expect(await db.accountBalance(bilalId), -180000);

        // Option 2: refundCash -> cash increases by 60,000, payable untouched
        await db.postPurchaseReturn(
          operationId: 'pr-cash',
          originalPurchaseId: buyId,
          lines: [PurchaseReturnLineInput(originalLineId: lineId, quantity: 1)],
          reason: 'Supplier cash refund',
          settlement: ReturnSettlement.refundCash,
        );
        expect(await db.cash(), cashAfterBuy + 60000);
        expect(await db.accountBalance(bilalId), -180000);

        await db.verifyLedger();
      },
    );
  });

  group('Reversals and v3 backup compatibility', () {
    test(
      'reverses ACCOUNT_OPENING, RECEIVE, PAY, udhaar SALE/PURCHASE, and round-trips through backup',
      () async {
        final startCash = await db.cash();
        final startStock = await db.stock();

        final aliId = await db.createAccount(
          name: 'Ali',
          openingBalancePaisa: 40000,
          operationId: 'ao-1',
        );
        final aoTxId = (await db.accountHistory(aliId)).single.id;

        final saleId = await db.postTrade(
          operationId: 'u-sale',
          sale: true,
          lines: [TradeLine(cableId, 2, 100000)],
          accountId: aliId,
          paidPaisa: 50000,
        );
        // Cancel latest udhaar SALE
        await db.cancelLatest(
          operationId: 'rev-sale',
          originalId: saleId,
          reason: 'Wrong customer',
        );
        expect(await db.cash(), startCash);
        expect(await db.stock(), startStock);
        expect(await db.accountBalance(aliId), 40000);
        expect((await db.report()).profit, 0);

        // RECEIVE and PAY reversed out-of-order via reverseEntry
        final rcv = await db.postReceive(
          operationId: 'rcv-rev',
          accountId: aliId,
          amountPaisa: 40000,
        );
        final pay = await db.postPay(
          operationId: 'pay-rev',
          accountId: aliId,
          amountPaisa: 20000,
        );
        await db.reverseEntry(
          operationId: 'rev-rcv',
          originalId: rcv.transactionId,
          reason: 'Bounced',
        );
        await db.reverseEntry(
          operationId: 'rev-pay',
          originalId: pay.transactionId,
          reason: 'Mistake',
        );
        expect(await db.accountBalance(aliId), 40000);

        // Reverse ACCOUNT_OPENING -> balance back to zero, cash/stock/profit untouched
        await db.reverseEntry(
          operationId: 'rev-ao',
          originalId: aoTxId,
          reason: 'Entered in error',
        );
        expect(await db.accountBalance(aliId), 0);
        expect(await db.cash(), startCash);
        expect(await db.stock(), startStock);
        expect((await db.report()).profit, 0);

        // Verify full backup round-trip validation passes on all posted/reversed B2 entries.
        final service = BackupService(db, dbFile);
        final artifact = await service.createBackup();
        final preview = await service.inspect(artifact.file);
        expect(preview.cash, startCash);
        expect(preview.stock, startStock);
        await db.verifyLedger();
      },
    );
  });
}
