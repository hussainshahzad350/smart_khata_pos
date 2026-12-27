import 'dart:io';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sql;
import 'package:smart_khata_app/app/redesign_models.dart';
import 'package:smart_khata_app/core/imei.dart';
import 'package:smart_khata_app/data/backup_service.dart';
import 'package:smart_khata_app/data/shop_database.dart';
import 'package:smart_khata_app/data/trade.dart';

/// Deterministic valid 15-digit Luhn IMEI generator for tests.
String validImei(int seed) =>
    buildImeiWithLuhn('35693803${seed.toString().padLeft(6, '0')}');

/// Deterministic 15-digit IMEI guaranteed to fail Mod-10 Luhn.
String invalidLuhnImei(int seed) {
  final good = validImei(seed);
  final last = int.parse(good[14]);
  return '${good.substring(0, 14)}${(last + 1) % 10}';
}

void main() {
  group('IMEI core validation (lib/core/imei.dart)', () {
    test(
      'normalizeImei, isValidImeiDigits, and Mod-10 Luhn checksum work accurately',
      () {
        expect(normalizeImei(' 356938-035643-809 '), '356938035643809');
        expect(isValidImeiDigits('356938035643809'), true);
        expect(isValidImeiDigits('35693803564380'), false); // 14 digits
        expect(isValidImeiDigits('3569380356438091'), false); // 16 digits
        expect(isValidImeiDigits('35693803564380A'), false);
        expect(isValidImeiDigits('356938-035643809'), false);

        expect(isValidLuhn('356938035643809'), true);
        expect(isValidLuhn('490154203237518'), true);
        expect(isValidLuhn('356938035643808'), false);
        expect(isValidLuhn(validImei(42)), true);
        expect(isValidLuhn(invalidLuhnImei(42)), false);

        final info = inspectImei('356938-035643 809');
        expect(info.normalized, '356938035643809');
        expect(info.validDigits, true);
        expect(info.validLuhn, true);
      },
    );

    test(
      'Box Pack hard-blocks invalid Luhn (even with override) and forbids PTA status',
      () {
        final bad = invalidLuhnImei(1);
        expect(
          () => validateImeiInput(
            ImeiUnitInput(
              imei1: bad,
              condition: ImeiCondition.boxPack,
              allowLuhnOverride: false,
            ),
          ),
          throwsArgumentError,
        );
        expect(
          () => validateImeiInput(
            ImeiUnitInput(
              imei1: bad,
              condition: ImeiCondition.boxPack,
              allowLuhnOverride: true,
            ),
          ),
          throwsArgumentError,
        );
        expect(
          () => validateImeiInput(
            ImeiUnitInput(
              imei1: validImei(1),
              condition: ImeiCondition.boxPack,
              ptaStatus: PtaStatus.pta,
            ),
          ),
          throwsArgumentError,
        );
      },
    );

    test(
      'Used/Patch raises ImeiLuhnWarning unless allowLuhnOverride is true',
      () {
        final bad = invalidLuhnImei(2);
        expect(
          () => validateImeiInput(
            ImeiUnitInput(
              imei1: bad,
              condition: ImeiCondition.used,
              ptaStatus: PtaStatus.patch,
            ),
          ),
          throwsA(
            isA<ImeiLuhnWarning>().having(
              (w) => w.invalidImeis,
              'invalidImeis',
              [bad],
            ),
          ),
        );

        final accepted = validateImeiInput(
          ImeiUnitInput(
            imei1: ' ${bad.substring(0, 6)}-${bad.substring(6)} ',
            condition: ImeiCondition.used,
            ptaStatus: PtaStatus.patch,
            notes: '  Patched IMEI  ',
            allowLuhnOverride: true,
          ),
        );
        expect(accepted.imei1, bad);
        expect(accepted.ptaStatus, PtaStatus.patch);
        expect(accepted.notes, 'Patched IMEI');
      },
    );

    test(
      'rejects imei2 == imei1 and cross-column duplicates within a batch',
      () {
        final i1 = validImei(10);
        final i2 = validImei(11);
        final i3 = validImei(12);
        expect(
          () => validateImeiInput(
            ImeiUnitInput(
              imei1: i1,
              imei2: '${i1.substring(0, 5)}-${i1.substring(5)}',
            ),
          ),
          throwsArgumentError,
        );
        expect(
          () => validateImeiBatch([
            ImeiUnitInput(imei1: i1, imei2: i2),
            ImeiUnitInput(imei1: i2, imei2: i3),
          ]),
          throwsArgumentError,
        );
      },
    );
  });

  group('IMEI database, ledger, receipts, search & backup', () {
    late ShopDatabase db;
    late RedesignQueries queries;
    late String iphoneId;
    late String samsungId;
    late String cableId;

    setUp(() async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      db = ShopDatabase.testing(NativeDatabase.memory());
      queries = RedesignQueries(db);
      await db.addProduct(
        'iPhone 15 Pro',
        'IP15P',
        'Phones',
        32000000,
        2,
        trackingMode: TrackingMode.imei,
      );
      await db.addProduct(
        'Galaxy S24',
        'S24',
        'Phones',
        22000000,
        2,
        trackingMode: TrackingMode.imei,
      );
      await db.addProduct('USB-C Cable', 'CBL1', 'Accessories', 150000, 5);
      final prods = await db.products();
      iphoneId = prods
          .singleWhere((p) => p.read<String>('name') == 'iPhone 15 Pro')
          .read<String>('id');
      samsungId = prods
          .singleWhere((p) => p.read<String>('name') == 'Galaxy S24')
          .read<String>('id');
      cableId = prods
          .singleWhere((p) => p.read<String>('name') == 'USB-C Cable')
          .read<String>('id');
      await db.openShop('open-1', 'Al-Fajar Mobiles', 2000000000, []);
    });

    tearDown(() => db.close());

    test(
      'tracking_mode defaults to QUANTITY, switches before movements, and locks after first movement',
      () async {
        final prods = await db.products();
        expect(
          prods
              .singleWhere((p) => p.read<String>('id') == cableId)
              .read<String>('tracking_mode'),
          'QUANTITY',
        );
        expect(
          prods
              .singleWhere((p) => p.read<String>('id') == iphoneId)
              .read<String>('tracking_mode'),
          'IMEI',
        );

        expect(await db.hasProductMovements(iphoneId), false);
        // Switching before any movements succeeds.
        await db.updateProduct(
          id: iphoneId,
          name: 'iPhone 15 Pro',
          code: 'IP15P',
          category: 'Phones',
          price: 32000000,
          threshold: 2,
          trackingMode: TrackingMode.quantity,
        );
        await db.updateProduct(
          id: iphoneId,
          name: 'iPhone 15 Pro',
          code: 'IP15P',
          category: 'Phones',
          price: 32000000,
          threshold: 2,
          trackingMode: TrackingMode.imei,
        );

        // Buy 1 IMEI unit and then sell it out to 0 stock.
        await db.postTrade(
          operationId: 'buy-lock',
          sale: false,
          lines: [
            TradeLine(
              iphoneId,
              1,
              25000000,
              imeiUnits: [ImeiUnitInput(imei1: validImei(100))],
            ),
          ],
        );
        expect(await db.hasProductMovements(iphoneId), true);
        final unitId = (await queries.inStockImeiUnits(iphoneId)).single.id;
        await db.postTrade(
          operationId: 'sell-lock',
          sale: true,
          lines: [
            TradeLine(iphoneId, 1, 28000000, imeiUnitIds: [unitId]),
          ],
        );

        // Even at 0 stock, tracking_mode stays locked because movements & imei_units exist.
        await expectLater(
          db.updateProduct(
            id: iphoneId,
            name: 'iPhone 15 Pro',
            code: 'IP15P',
            category: 'Phones',
            price: 32000000,
            threshold: 2,
            trackingMode: TrackingMode.quantity,
          ),
          throwsStateError,
        );
        // Editing non-tracking fields still works fine.
        await db.updateProduct(
          id: iphoneId,
          name: 'iPhone 15 Pro Max',
          code: 'IP15PM',
          category: 'Phones',
          price: 35000000,
          threshold: 2,
        );
      },
    );

    test(
      'active cross-column duplicate guard rejects imei1/imei2 collisions, while SOLD -> Used buyback succeeds',
      () async {
        final sim1 = validImei(201);
        final sim2 = validImei(202);
        final sim3 = validImei(203);

        await db.postTrade(
          operationId: 'buy-dual',
          sale: false,
          lines: [
            TradeLine(
              iphoneId,
              1,
              25000000,
              imeiUnits: [ImeiUnitInput(imei1: sim1, imei2: sim2)],
            ),
          ],
        );

        // Direct duplicate on imei1 rejected.
        await expectLater(
          db.postTrade(
            operationId: 'dup-1',
            sale: false,
            lines: [
              TradeLine(
                samsungId,
                1,
                15000000,
                imeiUnits: [ImeiUnitInput(imei1: sim1)],
              ),
            ],
          ),
          throwsStateError,
        );

        // Cross-column collision: incoming imei1 == active imei2 rejected!
        await expectLater(
          db.postTrade(
            operationId: 'dup-cross-1',
            sale: false,
            lines: [
              TradeLine(
                samsungId,
                1,
                15000000,
                imeiUnits: [ImeiUnitInput(imei1: sim2)],
              ),
            ],
          ),
          throwsStateError,
        );

        // Cross-column collision: incoming imei2 == active imei1 rejected!
        await expectLater(
          db.postTrade(
            operationId: 'dup-cross-2',
            sale: false,
            lines: [
              TradeLine(
                samsungId,
                1,
                15000000,
                imeiUnits: [ImeiUnitInput(imei1: sim3, imei2: sim1)],
              ),
            ],
          ),
          throwsStateError,
        );

        // Sell the original dual-SIM phone.
        final origUnit = (await queries.inStockImeiUnits(iphoneId)).single;
        await db.postTrade(
          operationId: 'sell-dual',
          sale: true,
          lines: [
            TradeLine(iphoneId, 1, 29000000, imeiUnitIds: [origUnit.id]),
          ],
        );
        expect(await queries.inStockImeiUnits(iphoneId), isEmpty);

        // Buy back the EXACT SAME phone later as Used · PTA (with same imei1 & imei2)!
        await db.postTrade(
          operationId: 'buyback-used',
          sale: false,
          lines: [
            TradeLine(
              iphoneId,
              1,
              21000000,
              imeiUnits: [
                ImeiUnitInput(
                  imei1: sim1,
                  imei2: sim2,
                  condition: ImeiCondition.used,
                  ptaStatus: PtaStatus.pta,
                  notes: 'Customer buyback 9/10',
                ),
              ],
            ),
          ],
        );
        final active = await queries.inStockImeiUnits(iphoneId);
        expect(active.length, 1);
        expect(active.single.id, isNot(origUnit.id));
        expect(active.single.condition, ImeiCondition.used);
        expect(active.single.ptaStatus, PtaStatus.pta);
        expect(active.single.costPaisa, 21000000);
        await db.verifyLedger();
      },
    );

    test(
      '12-phone unlimited batch purchase allocates freight to exact paisa across units',
      () async {
        final batch = [
          for (var i = 1; i <= 12; i++)
            ImeiUnitInput(imei1: validImei(300 + i)),
        ];
        // 12 phones @ 5,000,000 paisa + 10,000 paisa freight (10000 / 12 = 833 rem 4).
        await db.postTrade(
          operationId: 'buy-12',
          sale: false,
          lines: [TradeLine(samsungId, 12, 5000000, imeiUnits: batch)],
          freight: 10000,
        );

        final units = await queries.inStockImeiUnits(samsungId);
        expect(units.length, 12);
        final sumCost = units.fold<int>(0, (s, u) => s + u.costPaisa);
        expect(sumCost, 12 * 5000000 + 10000);
        expect(units.where((u) => u.costPaisa == 5000834).length, 4);
        expect(units.where((u) => u.costPaisa == 5000833).length, 8);
        expect(await db.stock(), 60010000);
        await db.verifyLedger();
      },
    );

    test(
      'multi-cost same-model sales use exact per-unit COGS & profit with ZERO weighted-average blending',
      () async {
        // Unit A: Box Pack @ 300,000 PKR (30,000,000 paisa)
        await db.postTrade(
          operationId: 'buy-a',
          sale: false,
          lines: [
            TradeLine(
              iphoneId,
              1,
              30000000,
              imeiUnits: [ImeiUnitInput(imei1: validImei(401))],
            ),
          ],
        );
        // Unit B: Used Non-PTA @ 180,000 PKR (18,000,000 paisa)
        await db.postTrade(
          operationId: 'buy-b',
          sale: false,
          lines: [
            TradeLine(
              iphoneId,
              1,
              18000000,
              imeiUnits: [
                ImeiUnitInput(
                  imei1: validImei(402),
                  condition: ImeiCondition.used,
                  ptaStatus: PtaStatus.nonPta,
                ),
              ],
            ),
          ],
        );
        // Unit C: Used PTA @ 240,000 PKR (24,000,000 paisa)
        await db.postTrade(
          operationId: 'buy-c',
          sale: false,
          lines: [
            TradeLine(
              iphoneId,
              1,
              24000000,
              imeiUnits: [
                ImeiUnitInput(
                  imei1: validImei(403),
                  condition: ImeiCondition.used,
                  ptaStatus: PtaStatus.pta,
                ),
              ],
            ),
          ],
        );

        final units = await queries.inStockImeiUnits(iphoneId);
        final unitA = units.singleWhere((u) => u.costPaisa == 30000000);
        final unitB = units.singleWhere((u) => u.costPaisa == 18000000);
        final unitC = units.singleWhere((u) => u.costPaisa == 24000000);

        // Owner-only profit helper matches exact unit cost.
        final summaryB = ImeiLineProfitSummary.compute(
          units: [unitB],
          unitSalePricePaisa: 21000000,
        );
        expect(summaryB.totalCostPaisa, 18000000);
        expect(summaryB.profitPaisa, 3000000);
        expect(summaryB.isBelowCost, false);

        // Sell Unit B @ 210,000 PKR (weighted avg would be 240k -> would falsely warn!).
        final saleB = await db.postTrade(
          operationId: 'sell-b',
          sale: true,
          lines: [
            TradeLine(iphoneId, 1, 21000000, imeiUnitIds: [unitB.id]),
          ],
        );
        final detailB = await queries.detail(saleB);
        expect(detailB.saleProfitPaisa, 3000000);
        expect(detailB.itemCosts, [18000000]);
        expect(detailB.itemImeiUnits.single.single.id, unitB.id);
        expect(await db.stock(), 30000000 + 24000000);

        // Attempt to sell Unit A (cost 300k) @ 250k -> below exact unit cost -> MUST throw SalePriceWarning!
        await expectLater(
          db.postTrade(
            operationId: 'sell-a-warn',
            sale: true,
            lines: [
              TradeLine(iphoneId, 1, 25000000, imeiUnitIds: [unitA.id]),
            ],
          ),
          throwsA(isA<SalePriceWarning>()),
        );
        // Acknowledge below-cost warning and complete sale.
        final saleA = await db.postTrade(
          operationId: 'sell-a-ok',
          sale: true,
          lines: [
            TradeLine(iphoneId, 1, 25000000, imeiUnitIds: [unitA.id]),
          ],
          acknowledgeLowPrice: true,
        );
        final detailA = await queries.detail(saleA);
        expect(detailA.saleProfitPaisa, -5000000);
        expect(await db.stock(), unitC.costPaisa);
        await db.verifyLedger();
      },
    );

    test(
      'IMEI SALE_RETURN (RESTOCK & DAMAGED_LOSS) restores exact cost and preserves original sale receipt IMEIs even after resale',
      () async {
        await db.postTrade(
          operationId: 'buy-r1',
          sale: false,
          lines: [
            TradeLine(
              iphoneId,
              1,
              10000000,
              imeiUnits: [ImeiUnitInput(imei1: validImei(501))],
            ),
          ],
        );
        await db.postTrade(
          operationId: 'buy-r2',
          sale: false,
          lines: [
            TradeLine(
              iphoneId,
              1,
              15000000,
              imeiUnits: [ImeiUnitInput(imei1: validImei(502))],
            ),
          ],
        );
        final units = await queries.inStockImeiUnits(iphoneId);
        final u1 = units.singleWhere((u) => u.imei1 == validImei(501));
        final u2 = units.singleWhere((u) => u.imei1 == validImei(502));

        // Sell both units together @ 160,000 PKR each (total 320k, exact COGS 250k).
        final sale1 = await db.postTrade(
          operationId: 'sale-both',
          sale: true,
          lines: [
            TradeLine(iphoneId, 2, 16000000, imeiUnitIds: [u1.id, u2.id]),
          ],
        );
        final saleLineId = (await db.transactionLines(
          sale1,
        )).single.read<String>('id');

        final retLinesBefore = await queries.returnableLines(sale1);
        expect(retLinesBefore.single.isImeiTracked, true);
        expect(retLinesBefore.single.returnableImeiUnits.length, 2);

        // 1. Partial SALE_RETURN of u1 as RESTOCK (exact cost 100k restored).
        final srRestock = await ReturnApplication(db).postSaleReturn(
          operationId: 'sr-restock',
          originalSaleId: sale1,
          lines: [
            SaleReturnLineInput(
              originalLineId: saleLineId,
              quantity: 1,
              damagedLoss: false,
              imeiUnitIds: [u1.id],
            ),
          ],
          reason: 'Customer changed mind',
        );
        expect(srRestock, isNotEmpty);
        expect(await db.stock(), 10000000);
        final backInStock = await queries.inStockImeiUnits(iphoneId);
        expect(backInStock.single.id, u1.id);
        expect(backInStock.single.saleTxId, isNull);

        // Resell u1 on a brand-new sale S002!
        await db.postTrade(
          operationId: 'sale-resell-u1',
          sale: true,
          lines: [
            TradeLine(iphoneId, 1, 16500000, imeiUnitIds: [u1.id]),
          ],
        );

        // Original sale S001 receipt MUST still retain BOTH u1 and u2 IMEIs!
        final origReceipt = await queries.receipt(sale1);
        expect(
          origReceipt.items.single.imeiUnits.map((e) => e.imei1).toList(),
          [u1.imei1, u2.imei1],
        );
        expect(origReceipt.returnStatus, ReceiptReturnStatus.partial);

        // Only u2 remains returnable on sale1 now.
        final retLinesMid = await queries.returnableLines(sale1);
        expect(
          retLinesMid.single.returnableImeiUnits.map((u) => u.id).toList(),
          [u2.id],
        );

        // Re-returning u1 on sale1 is blocked!
        await expectLater(
          db.postSaleReturn(
            operationId: 'sr-dup-u1',
            originalSaleId: sale1,
            lines: [
              SaleReturnLineInput(
                originalLineId: saleLineId,
                quantity: 1,
                imeiUnitIds: [u1.id],
              ),
            ],
            reason: 'Already returned',
          ),
          throwsStateError,
        );

        // 2. Partial SALE_RETURN of u2 as DAMAGED_LOSS (0 stock restored, 150k booked to stock_loss_paisa).
        await db.postSaleReturn(
          operationId: 'sr-damaged',
          originalSaleId: sale1,
          lines: [
            SaleReturnLineInput(
              originalLineId: saleLineId,
              quantity: 1,
              damagedLoss: true,
              imeiUnitIds: [u2.id],
            ),
          ],
          reason: 'Broken display',
        );
        expect(await db.stock(), 0);
        final rep = await db.report();
        expect(rep.amounts['stock_loss_paisa'], 15000000);
        expect(
          (await queries.receipt(sale1)).returnStatus,
          ReceiptReturnStatus.full,
        );
        await db.verifyLedger();
      },
    );

    test(
      'IMEI PURCHASE_RETURN blocks sold units with clear in-stock count and books freight variance to cogs_paisa',
      () async {
        final purchaseId = await db.postTrade(
          operationId: 'buy-pr',
          sale: false,
          lines: [
            TradeLine(
              samsungId,
              3,
              10000000,
              imeiUnits: [
                ImeiUnitInput(imei1: validImei(601)),
                ImeiUnitInput(imei1: validImei(602)),
                ImeiUnitInput(imei1: validImei(603)),
              ],
            ),
          ],
          freight:
              300000, // +100,000 paisa per phone -> 10,100,000 landed cost each
        );
        final pLineId = (await db.transactionLines(
          purchaseId,
        )).single.read<String>('id');
        final units = await queries.inStockImeiUnits(samsungId);
        final u1 = units[0];
        final u2 = units[1];
        final u3 = units[2];
        expect(u1.costPaisa, 10100000);

        // Sell u1.
        await db.postTrade(
          operationId: 'sell-pr-u1',
          sale: true,
          lines: [
            TradeLine(samsungId, 1, 12000000, imeiUnitIds: [u1.id]),
          ],
        );

        final retLines = await queries.returnableLines(purchaseId);
        expect(retLines.single.maxPurchaseReturnQty, 2);
        expect(retLines.single.returnableImeiUnits.map((u) => u.id).toList(), [
          u2.id,
          u3.id,
        ]);

        // Attempting to return sold unit u1 fails with exact in-stock count (2).
        await expectLater(
          db.postPurchaseReturn(
            operationId: 'pr-sold-block',
            originalPurchaseId: purchaseId,
            lines: [
              PurchaseReturnLineInput(
                originalLineId: pLineId,
                quantity: 1,
                imeiUnitIds: [u1.id],
              ),
            ],
            reason: 'Wrong batch',
          ),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains('Only 2 units'),
            ),
          ),
        );

        // Return unsold unit u2: cash refund = 10,000,000, stock removed = 10,100,000, variance = +100,000 in cogs_paisa.
        final cashBefore = await db.cash();
        final prTxId = await ReturnApplication(db).postPurchaseReturn(
          operationId: 'pr-u2',
          originalPurchaseId: purchaseId,
          lines: [
            PurchaseReturnLineInput(
              originalLineId: pLineId,
              quantity: 1,
              imeiUnitIds: [u2.id],
            ),
          ],
          reason: 'Supplier defect',
        );
        expect(await db.cash(), cashBefore + 10000000);
        expect(await db.stock(), 10100000); // Only u3 remains in stock
        final prHeader = await db.transactionHeader(prTxId);
        expect(prHeader.read<int>('cogs_paisa'), 100000);
        await db.verifyLedger();

        // Cancel that PURCHASE_RETURN via cancelLatest -> restores u2 to IN_STOCK!
        await db.cancelLatest(
          operationId: 'cancel-pr-u2',
          originalId: prTxId,
          reason: 'Supplier replaced on spot',
        );
        expect((await queries.inStockImeiUnits(samsungId)).length, 2);
        expect(await db.stock(), 20200000);
        await db.verifyLedger();
      },
    );

    test(
      'IMEI Existing Stock, Stock Loss, cancelLatest, and reverseEntry work cleanly',
      () async {
        // Existing stock investment with 2 IMEI units.
        final invId = await db.postExistingStock(
          operationId: 'inv-imei',
          productId: iphoneId,
          quantity: 2,
          unitCost: 20000000,
          note: 'Owner stock',
          imeiUnits: [
            ImeiUnitInput(imei1: validImei(701)),
            ImeiUnitInput(
              imei1: validImei(702),
              condition: ImeiCondition.used,
              ptaStatus: PtaStatus.jv,
            ),
          ],
        );
        final units = await queries.inStockImeiUnits(iphoneId);
        expect(units.length, 2);

        // Stock loss on 1 unit.
        final lossId = await db.postStockLoss(
          operationId: 'loss-imei',
          productId: iphoneId,
          quantity: 1,
          reason: 'Dropped in shop',
          imeiUnitIds: [units[0].id],
        );
        expect((await queries.inStockImeiUnits(iphoneId)).length, 1);
        expect(await db.stock(), 20000000);

        // Older existing-stock reversal is blocked while one of its units is LOST!
        final invDetailBlocked = await queries.detail(invId);
        expect(invDetailBlocked.reverseBlockedReason, contains('Only 1 unit'));
        await expectLater(
          db.reverseEntry(
            operationId: 'rev-inv-blocked',
            originalId: invId,
            reason: 'Wrong entry',
          ),
          throwsStateError,
        );

        // Cancel the stock loss -> unit 0 returns to IN_STOCK.
        await db.cancelLatest(
          operationId: 'cancel-loss',
          originalId: lossId,
          reason: 'Found phone',
        );
        expect((await queries.inStockImeiUnits(iphoneId)).length, 2);

        // Post an unrelated expense so invId is no longer latest, then reverseEntry(invId) succeeds!
        await db.postCash(
          operationId: 'exp-1',
          kind: CashKind.expense,
          amount: 50000,
          category: 'Tea',
          reason: 'Tea',
        );
        final invDetailOk = await queries.detail(invId);
        expect(invDetailOk.reverseBlockedReason, isNull);
        await db.reverseEntry(
          operationId: 'rev-inv-ok',
          originalId: invId,
          reason: 'Entered twice',
        );
        expect(await queries.inStockImeiUnits(iphoneId), isEmpty);
        expect(await db.stock(), 0);

        // Cancel a purchase and a sale + sale return via cancelLatest.
        final pId = await db.postTrade(
          operationId: 'p-cancel',
          sale: false,
          lines: [
            TradeLine(
              iphoneId,
              1,
              21000000,
              imeiUnits: [ImeiUnitInput(imei1: validImei(703))],
            ),
          ],
        );
        final u3 = (await queries.inStockImeiUnits(iphoneId)).single;
        final sId = await db.postTrade(
          operationId: 's-cancel',
          sale: true,
          lines: [
            TradeLine(iphoneId, 1, 23000000, imeiUnitIds: [u3.id]),
          ],
        );
        final sLineId = (await db.transactionLines(
          sId,
        )).single.read<String>('id');
        final srId = await db.postSaleReturn(
          operationId: 'sr-cancel',
          originalSaleId: sId,
          lines: [
            SaleReturnLineInput(
              originalLineId: sLineId,
              quantity: 1,
              damagedLoss: true,
              imeiUnitIds: [u3.id],
            ),
          ],
          reason: 'Defective',
        );
        // Cancel DAMAGED_LOSS sale return -> unit goes back to SOLD on sId.
        await db.cancelLatest(
          operationId: 'undo-sr',
          originalId: srId,
          reason: 'False alarm',
        );
        // Now cancel the sale -> unit goes back to IN_STOCK.
        await db.cancelLatest(
          operationId: 'undo-s',
          originalId: sId,
          reason: 'Cancelled order',
        );
        expect((await queries.inStockImeiUnits(iphoneId)).single.id, u3.id);
        // Now cancel the purchase -> unit becomes RETURNED and stock = 0.
        await db.cancelLatest(
          operationId: 'undo-p',
          originalId: pId,
          reason: 'Wrong supplier',
        );
        expect(await queries.inStockImeiUnits(iphoneId), isEmpty);
        expect(await db.stock(), 0);
        await db.verifyLedger();
      },
    );

    test(
      'search matches partial/full imei1 and imei2 as well as model name/code, and TradeApplication works end-to-end',
      () async {
        final tradeApp = TradeApplication(db);
        final pixelRow = await tradeApp.createProduct(
          name: 'Pixel 9 Pro',
          code: 'PX9P',
          category: 'Phones',
          price: '260000',
          trackingMode: TrackingMode.imei,
        );
        final pixelId = pixelRow.read<String>('id');
        expect(pixelRow.read<String>('tracking_mode'), 'IMEI');

        final imei1 = validImei(811);
        final imei2 = validImei(812);

        // mapDraft rejects IMEI purchase without matching imeiUnits count.
        final badDraft = mapDraft(
          inputs: [
            DraftInput(
              pixelId,
              'Pixel 9 Pro',
              '1',
              '220000',
              0,
              trackingMode: TrackingMode.imei,
            ),
          ],
          sale: false,
          freight: '',
          cash: await db.cash(),
        );
        expect(badDraft.issue, isNotNull);

        await tradeApp.post(
          operation: 'app-buy-px',
          sale: false,
          inputs: [
            DraftInput(
              pixelId,
              'Pixel 9 Pro',
              '1',
              '220000',
              0,
              trackingMode: TrackingMode.imei,
              imeiUnits: [ImeiUnitInput(imei1: imei1, imei2: imei2)],
            ),
          ],
          freight: '0',
          note: '',
          reference: '',
        );

        // Full lookup on both imei1 and imei2 (with hyphen formatting too).
        final found1 = await queries.findActiveImeiUnit(imei1);
        final found2 = await queries.findActiveImeiUnit(
          '${imei2.substring(0, 6)}-${imei2.substring(6)}',
        );
        expect(found1?.productId, pixelId);
        expect(found2?.id, found1?.id);

        // Partial substring search on imei1 and imei2.
        expect(
          await queries.searchProductIdsMatchingImei(imei1.substring(8, 13)),
          {pixelId},
        );
        expect(
          await queries.searchProductIdsMatchingImei(imei2.substring(8, 13)),
          {pixelId},
        );
        expect(
          (await queries.searchProducts(
            imei2.substring(9, 14),
          )).map((r) => r.read<String>('id')).toList(),
          [pixelId],
        );
        expect(
          (await queries.searchProducts(
            'PX9P',
          )).map((r) => r.read<String>('id')).toList(),
          [pixelId],
        );

        // Sell via TradeApplication -> no longer matched as IN_STOCK!
        await tradeApp.post(
          operation: 'app-sell-px',
          sale: true,
          inputs: [
            DraftInput(
              pixelId,
              'Pixel 9 Pro',
              '1',
              '260000',
              1,
              trackingMode: TrackingMode.imei,
              imeiUnitIds: [found1!.id],
            ),
          ],
          freight: '',
          note: '',
          reference: '',
        );
        expect(await queries.findActiveImeiUnit(imei1), isNull);
        expect(await queries.searchProductIdsMatchingImei(imei2), isEmpty);
        await db.verifyLedger();
      },
    );

    test(
      'ReceiptData prints IMEI1/IMEI2 + Used PTA status ONLY when Used and NEVER leaks cost, profit, notes, or unit IDs',
      () async {
        final boxImei1 = validImei(901);
        final boxImei2 = validImei(902);
        final usedPtaImei = validImei(903);
        final usedNoPtaImei = validImei(904);

        await db.postTrade(
          operationId: 'buy-priv',
          sale: false,
          lines: [
            TradeLine(
              iphoneId,
              3,
              12345600, // distinctive cost 123,456 PKR
              imeiUnits: [
                ImeiUnitInput(
                  imei1: boxImei1,
                  imei2: boxImei2,
                  condition: ImeiCondition.boxPack,
                  notes: 'SECRET-BOX-NOTE',
                ),
                ImeiUnitInput(
                  imei1: usedPtaImei,
                  condition: ImeiCondition.used,
                  ptaStatus: PtaStatus.pta,
                  notes: 'SECRET-USED-NOTE',
                ),
                ImeiUnitInput(
                  imei1: usedNoPtaImei,
                  condition: ImeiCondition.used,
                  ptaStatus: null,
                  notes: 'SECRET-NULLPTA-NOTE',
                ),
              ],
            ),
          ],
          freight: 78900,
        );

        final units = await queries.inStockImeiUnits(iphoneId);
        final saleId = await db.postTrade(
          operationId: 'sell-priv',
          sale: true,
          lines: [
            TradeLine(
              iphoneId,
              3,
              15000000,
              imeiUnitIds: [for (final u in units) u.id],
            ),
          ],
          note: 'SECRET-TX-NOTE',
          reference: 'SECRET-INV-REF',
        );

        final receipt = await queries.receipt(saleId);
        final text = receipt.text;

        // Allowed customer-facing details:
        expect(text, contains('IMEI: $boxImei1'));
        expect(text, contains('IMEI 2: $boxImei2'));
        expect(text, contains('IMEI: $usedPtaImei'));
        expect(text, contains('Used · PTA'));
        expect(text, contains('IMEI: $usedNoPtaImei'));

        // Box Pack and Used-with-null-PTA must NOT print Box Pack or dangling "Used ·".
        expect(text, isNot(contains('Box Pack')));
        expect(RegExp(r'Used ·').allMatches(text).length, 1);

        // Strict privacy: ZERO cost, profit, freight, notes, or internal unit/tx IDs!
        expect(text, isNot(contains('123,456')));
        expect(text, isNot(contains('123456')));
        expect(text, isNot(contains('789')));
        expect(text, isNot(contains('78,843')));
        expect(text, isNot(contains('Profit')));
        expect(text, isNot(contains('Cost')));
        expect(text, isNot(contains('SECRET-BOX-NOTE')));
        expect(text, isNot(contains('SECRET-USED-NOTE')));
        expect(text, isNot(contains('SECRET-NULLPTA-NOTE')));
        expect(text, isNot(contains('SECRET-TX-NOTE')));
        expect(text, isNot(contains('SECRET-INV-REF')));
        expect(text, isNot(contains(saleId)));
        for (final u in units) {
          expect(text, isNot(contains(u.id)));
        }
      },
    );

    test(
      'postTrade Used Luhn override, buyback restock collision guard, and openShop IMEI guard',
      () async {
        // 1. Used/Patch Luhn warning in postTrade -> override succeeds.
        final badPatchImei = invalidLuhnImei(920);
        await expectLater(
          db.postTrade(
            operationId: 'buy-patch-warn',
            sale: false,
            lines: [
              TradeLine(
                iphoneId,
                1,
                14000000,
                imeiUnits: [
                  ImeiUnitInput(
                    imei1: badPatchImei,
                    condition: ImeiCondition.used,
                    ptaStatus: PtaStatus.patch,
                  ),
                ],
              ),
            ],
          ),
          throwsA(isA<ImeiLuhnWarning>()),
        );
        await db.postTrade(
          operationId: 'buy-patch-ok',
          sale: false,
          lines: [
            TradeLine(
              iphoneId,
              1,
              14000000,
              imeiUnits: [
                ImeiUnitInput(
                  imei1: badPatchImei,
                  condition: ImeiCondition.used,
                  ptaStatus: PtaStatus.patch,
                  allowLuhnOverride: true,
                ),
              ],
            ),
          ],
        );

        // 2. Sell -> buy back same IMEI -> trying to RESTOCK-return original sold unit is blocked!
        final origUnit = (await queries.inStockImeiUnits(iphoneId)).single;
        final saleId = await db.postTrade(
          operationId: 'sell-bb-guard',
          sale: true,
          lines: [
            TradeLine(iphoneId, 1, 16000000, imeiUnitIds: [origUnit.id]),
          ],
        );
        final saleLineId = (await db.transactionLines(
          saleId,
        )).single.read<String>('id');
        await db.postTrade(
          operationId: 'buyback-bb-guard',
          sale: false,
          lines: [
            TradeLine(
              iphoneId,
              1,
              13000000,
              imeiUnits: [
                ImeiUnitInput(
                  imei1: badPatchImei,
                  condition: ImeiCondition.used,
                  ptaStatus: PtaStatus.patch,
                  allowLuhnOverride: true,
                ),
              ],
            ),
          ],
        );
        await expectLater(
          db.postSaleReturn(
            operationId: 'sr-bb-collision',
            originalSaleId: saleId,
            lines: [
              SaleReturnLineInput(
                originalLineId: saleLineId,
                quantity: 1,
                damagedLoss: false,
                imeiUnitIds: [origUnit.id],
              ),
            ],
            reason: 'Collision test',
          ),
          throwsStateError,
        );
        await db.verifyLedger();

        // 3. openShop rejects IMEI products in OpeningLine.
        final fresh = ShopDatabase.testing(NativeDatabase.memory());
        addTearDown(() => fresh.close());
        await fresh.addProduct(
          'IMEI Phone',
          'IM1',
          'Phones',
          10000000,
          1,
          trackingMode: TrackingMode.imei,
        );
        final pid = (await fresh.products()).single.read<String>('id');
        await expectLater(
          fresh.openShop('open-imei-fail', 'Shop', 100000, [
            OpeningLine(pid, 1, 5000000),
          ]),
          throwsStateError,
        );
      },
    );

    test(
      'v2 backup/restore round-trip validates populated IMEI units across IN_STOCK, SOLD, LOST, RETURNED, buyback, and reversals',
      () async {
        final dir = await Directory.systemTemp.createTemp('khata-imei-bk-');
        addTearDown(() => dir.delete(recursive: true));
        final file = File('${dir.path}/shop.sqlite');
        final fileDb = ShopDatabase.testing(NativeDatabase(file));
        addTearDown(() => fileDb.close());
        final service = BackupService(fileDb, file);

        await fileDb.addProduct(
          'iPhone 16',
          'IP16',
          'Phones',
          35000000,
          1,
          trackingMode: TrackingMode.imei,
        );
        await fileDb.addProduct('Charger', 'CHG', 'Accessories', 400000, 5);
        final prods = await fileDb.products();
        final phoneId = prods
            .singleWhere((p) => p.read<String>('name') == 'iPhone 16')
            .read<String>('id');
        final chgId = prods
            .singleWhere((p) => p.read<String>('name') == 'Charger')
            .read<String>('id');
        await fileDb.openShop('open-bk', 'Mobile Hub', 1000000000, []);

        // Buy 4 phones + 2 chargers with freight.
        final p1 = await fileDb.postTrade(
          operationId: 'bk-p1',
          sale: false,
          lines: [
            TradeLine(
              phoneId,
              4,
              20000000,
              imeiUnits: [
                ImeiUnitInput(imei1: validImei(951), imei2: validImei(952)),
                ImeiUnitInput(imei1: validImei(953)),
                ImeiUnitInput(imei1: validImei(954)),
                ImeiUnitInput(imei1: validImei(955)),
              ],
            ),
            TradeLine(chgId, 2, 200000),
          ],
          freight: 100000,
        );
        final p1PhoneLine = (await fileDb.transactionLines(
          p1,
        )).singleWhere((l) => l.read<String>('product_id') == phoneId);
        final units = await RedesignQueries(fileDb).inStockImeiUnits(phoneId);

        // 1) SOLD (unit 0) + buyback as USED (same IMEI1/IMEI2 -> IN_STOCK!)
        await fileDb.postTrade(
          operationId: 'bk-s1',
          sale: true,
          lines: [
            TradeLine(phoneId, 1, 25000000, imeiUnitIds: [units[0].id]),
          ],
        );
        await fileDb.postTrade(
          operationId: 'bk-buyback',
          sale: false,
          lines: [
            TradeLine(
              phoneId,
              1,
              18000000,
              imeiUnits: [
                ImeiUnitInput(
                  imei1: validImei(951),
                  imei2: validImei(952),
                  condition: ImeiCondition.used,
                  ptaStatus: PtaStatus.pta,
                ),
              ],
            ),
          ],
        );
        // 2) LOST (unit 1)
        await fileDb.postStockLoss(
          operationId: 'bk-loss',
          productId: phoneId,
          quantity: 1,
          reason: 'Lost display unit',
          imeiUnitIds: [units[1].id],
        );
        // 3) RETURNED to supplier (unit 2)
        await fileDb.postPurchaseReturn(
          operationId: 'bk-pr',
          originalPurchaseId: p1,
          lines: [
            PurchaseReturnLineInput(
              originalLineId: p1PhoneLine.read<String>('id'),
              quantity: 1,
              imeiUnitIds: [units[2].id],
            ),
          ],
          reason: 'Box damaged',
        );
        // 4) Cancelled sale (unit 3 stays IN_STOCK with REVERSAL link)
        final sCancel = await fileDb.postTrade(
          operationId: 'bk-s-cancel',
          sale: true,
          lines: [
            TradeLine(phoneId, 1, 25000000, imeiUnitIds: [units[3].id]),
          ],
        );
        await fileDb.cancelLatest(
          operationId: 'bk-undo-s',
          originalId: sCancel,
          reason: 'Customer cancelled',
        );

        final origCash = await fileDb.cash();
        final origStock = await fileDb.stock();
        final artifact = await service.createBackup();
        final preview = await service.inspect(artifact.file);
        expect(preview.cash, origCash);
        expect(preview.stock, origStock);

        // Restore into a fresh database and verify every status & invariant.
        final freshFile = File('${dir.path}/restored.sqlite');
        final freshDb = ShopDatabase.testing(NativeDatabase(freshFile));
        await freshDb.isOpen();
        final freshService = BackupService(freshDb, freshFile);
        await freshService.restore(preview, (_) async => true);
        await freshDb.close();

        final reopened = ShopDatabase.testing(NativeDatabase(freshFile));
        addTearDown(() => reopened.close());
        await reopened.verifyLedger();
        expect(await reopened.cash(), origCash);
        expect(await reopened.stock(), origStock);

        final allRows = await reopened
            .customSelect(
              'SELECT status, COUNT(*) AS n FROM imei_units GROUP BY status',
            )
            .get();
        final counts = {
          for (final r in allRows) r.read<String>('status'): r.read<int>('n'),
        };
        expect(counts, {'IN_STOCK': 2, 'SOLD': 1, 'LOST': 1, 'RETURNED': 1});

        // Tampering with an IN_STOCK unit's cost breaks validateDatabase.
        final tampered = File('${dir.path}/tampered.sqlite');
        await freshFile.copy(tampered.path);
        final raw = sql.sqlite3.open(tampered.path);
        raw.execute(
          "UPDATE imei_units SET cost_paisa = cost_paisa + 100 WHERE status='IN_STOCK'",
        );
        raw.close();
        await expectLater(
          BackupService.validateDatabase(tampered, expectedSchemaVersion: 2),
          throwsFormatException,
        );
      },
    );
  });
}
