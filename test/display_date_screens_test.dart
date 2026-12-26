import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/app.dart';
import 'package:smart_khata_app/app/backup_page.dart';
import 'package:smart_khata_app/app/entry_card.dart';
import 'package:smart_khata_app/app/history_redesign.dart';
import 'package:smart_khata_app/app/trade_legacy.dart';
import 'package:smart_khata_app/app/transaction_detail.dart';
import 'package:smart_khata_app/core/app_info.dart';
import 'package:smart_khata_app/data/shop_database.dart';
import 'package:smart_khata_app/data/trade.dart';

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
      history.range = DateTimeRange(
        start: DateTime(2026, 11, 11),
        end: DateTime(2026, 11, 11),
      );
      await history.fetch(reset: true);
      await t.pumpAndSettle();
      expect(find.text('11 Nov 2026'), findsOneWidget);
      expect(find.text('11 Nov 2026 – 11 Nov 2026'), findsNothing);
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

  testWidgets(
    'More tab formats backup timestamp cleanly and About shows fullVersion',
    (t) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.openShop('open', 'Shop', 100000, []);
      await db.customStatement(
        "UPDATE settings SET last_backup_at_utc='2026-11-11T19:00:00Z'",
      );
      await t.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: const SmartKhataApp(),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(NavigationDestination, 'More'));
      await t.pumpAndSettle();
      expect(find.textContaining('12 Nov 2026 · 12:00 AM'), findsOneWidget);
      await t.tap(find.text('About Smart Khata'));
      await t.pumpAndSettle();
      expect(find.text(AppInfo.fullVersion), findsOneWidget);
      expect(find.textContaining('Acceptance testing'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'EntryCard uses 12-hour postingTime and LedgerDetailPage formats dates, pluralization and Retry',
    (t) async {
      final db = ShopDatabase.testing(NativeDatabase.memory());
      addTearDown(db.close);
      await db.addProduct('Cable', 'C', '', 20000, null);
      final p = (await db.products()).single.read<String>('id');
      await db.openShop('open', 'Shop', 100000, [OpeningLine(p, 5, 10000)]);
      await db.postTrade(
        operationId: 'sale',
        sale: true,
        lines: [TradeLine(p, 1, 20000)],
      );
      await db.customStatement(
        "UPDATE transactions SET local_day='2026-11-11', posted_at_utc='2026-11-11T13:55:00Z'",
      );
      final row = (await db.history()).first;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EntryCard(row: row, cash: 20000, onTap: () {}),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('6:55 PM'), findsOneWidget);
      expect(find.textContaining('18:55'), findsNothing);

      var attempts = 0;
      await t.pumpWidget(
        MaterialApp(
          home: LedgerDetailPage(
            title: 'Stock movements',
            product: true,
            load: () async {
              attempts++;
              if (attempts == 1) throw StateError('transient');
              return db.movements(p);
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Could not load records.'), findsOneWidget);
      await t.tap(find.text('Retry'));
      await t.pumpAndSettle();
      expect(attempts, 2);
      expect(find.text('Sale · 11 Nov 2026'), findsOneWidget);
      expect(find.textContaining('-1 piece ·'), findsOneWidget);
      expect(find.text('Opening stock · 11 Nov 2026'), findsOneWidget);
      expect(find.textContaining('+5 pieces ·'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
}
