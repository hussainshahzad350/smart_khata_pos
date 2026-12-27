import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/shop_database.dart';
import 'redesign_models.dart';
import 'ledger_events.dart';

final redesignQueriesProvider = Provider.family<RedesignQueries, ShopDatabase>(
  (ref, db) => RedesignQueries(db),
);
typedef RecordKey = ({ShopDatabase db, String id});
final receiptDataProvider = FutureProvider.autoDispose
    .family<ReceiptData, RecordKey>((ref, key) {
      void changed() => ref.invalidateSelf();
      ledgerRevision.addListener(changed);
      ref.onDispose(() => ledgerRevision.removeListener(changed));
      return ref.watch(redesignQueriesProvider(key.db)).receipt(key.id);
    });
final transactionDetailProvider = FutureProvider.autoDispose
    .family<TransactionDetail, RecordKey>((ref, key) {
      void changed() => ref.invalidateSelf();
      ledgerRevision.addListener(changed);
      ref.onDispose(() => ledgerRevision.removeListener(changed));
      return ref.watch(redesignQueriesProvider(key.db)).detail(key.id);
    });

final productInStockImeisProvider = FutureProvider.autoDispose
    .family<List<ImeiUnitView>, RecordKey>((ref, key) {
      void changed() => ref.invalidateSelf();
      ledgerRevision.addListener(changed);
      ref.onDispose(() => ledgerRevision.removeListener(changed));
      return ref
          .watch(redesignQueriesProvider(key.db))
          .inStockImeiUnits(key.id);
    });

final allInStockImeisProvider = FutureProvider.autoDispose
    .family<List<ImeiUnitView>, ShopDatabase>((ref, db) {
      void changed() => ref.invalidateSelf();
      ledgerRevision.addListener(changed);
      ref.onDispose(() => ledgerRevision.removeListener(changed));
      return ref.watch(redesignQueriesProvider(db)).allInStockImeiUnits();
    });

final tradeApplicationProvider =
    Provider.family<TradeApplication, ShopDatabase>(
      (ref, db) => TradeApplication(db),
    );

final cancellationApplicationProvider =
    Provider.family<CancellationApplication, ShopDatabase>(
      (ref, db) => CancellationApplication(db),
    );

final returnApplicationProvider =
    Provider.family<ReturnApplication, ShopDatabase>(
      (ref, db) => ReturnApplication(db),
    );

/// A completed trade's Done action returns the existing root to Home.
final homeNavigationProvider = NotifierProvider<HomeNavigation, int>(
  HomeNavigation.new,
);

class HomeNavigation extends Notifier<int> {
  @override
  int build() => 0;
  void request() => state++;
}
