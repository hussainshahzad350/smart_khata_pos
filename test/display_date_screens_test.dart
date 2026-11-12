import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/backup_page.dart';
import 'package:smart_khata_app/app/history_redesign.dart';
import 'package:smart_khata_app/app/transaction_detail.dart';
import 'package:smart_khata_app/data/shop_database.dart';

void main() {
  testWidgets(
    'detail, History filter and backup dates share readable formatting',
    (t) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.openShop('open', 'Shop', 100000, []);
      final id = (await db.history()).single.read<String>('id');
      await db.customStatement(
        "UPDATE transactions SET local_day='2026-11-11', posted_at_utc='2026-11-11T19:00:00Z'",
      );
      await db.customStatement(
        "UPDATE settings SET last_backup_at_utc='2026-11-11T19:00:00Z'",
      );
      await t.pumpWidget(
        MaterialApp(
          home: TransactionDetailScreen(db: db, id: id),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('11 Nov 2026 · 12:00 AM'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: HistoryRedesign(db: db, onEntry: (_) {}),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final history = t.state<HistoryRedesignState>(
        find.byType(HistoryRedesign),
      );
      history.range = DateTimeRange(
        start: DateTime(2026, 11, 11),
        end: DateTime(2026, 11, 12),
      );
      await history.fetch(reset: true);
      await t.pumpAndSettle();
      expect(find.text('11 Nov 2026 – 12 Nov 2026'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(
        MaterialApp(
          home: BackupPage(db: db, onReopen: () {}),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('12 Nov 2026 · 12:00 AM'), findsOneWidget);
      expect(
        (await db.transactionHeader(id)).read<String>('local_day'),
        '2026-11-11',
      );
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
}
