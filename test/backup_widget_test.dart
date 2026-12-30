import 'dart:io';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/backup_page.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/data/backup_service.dart';
import 'package:smart_khata_app/data/shop_database.dart';

class TestDocuments extends BackupDocuments {
  TestDocuments(this.saved);
  final File saved;
  bool cancelled = true;
  bool shareResult = false;
  bool failShare = false;
  int shares = 0;
  @override
  Future<bool> share(File file) async {
    shares++;
    if (failShare) throw const FileSystemException('share failed');
    return shareResult;
  }

  @override
  Future<bool> save(File file) async {
    if (cancelled) return false;
    await file.copy(saved.path);
    return true;
  }
}

void main() {
  late Directory directory;
  late ShopDatabase db;
  late File target;
  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    directory = await Directory.systemTemp.createTemp('khata-backup-ui-');
    target = File('${directory.path}/shop.sqlite');
    db = ShopDatabase.testing(NativeDatabase(target));
    await db.openShop('open', 'Shop', 5000000, []);
  });
  tearDown(() async {
    await db.close();
    directory.deleteSync(recursive: true);
  });
  Future<void> waitFor(WidgetTester tester, String text) async {
    for (var i = 0; i < 150; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      if (find.text(text).evaluate().isNotEmpty &&
          find
              .widgetWithText(FilledButton, 'Create backup')
              .evaluate()
              .isNotEmpty &&
          tester
                  .widget<FilledButton>(
                    find.widgetWithText(FilledButton, 'Create backup'),
                  )
                  .onPressed !=
              null) {
        await tester.pumpAndSettle();
        return;
      }
    }
    fail('Timed out waiting for backup UI: $text');
  }

  testWidgets(
    'cancelled export keeps date; completed export records date and saved ZIP',
    (tester) async {
      final documents = TestDocuments(File('${directory.path}/saved.zip'));
      await tester.pumpWidget(
        MaterialApp(
          home: BackupPage(
            db: db,
            target: target,
            onReopen: () {},
            documents: documents,
          ),
        ),
      );
      // Initial frame shows Checking... instead of flashing Not yet.
      expect(find.text('Checking…'), findsOneWidget);
      expect(find.text('Not yet'), findsNothing);
      await tester.pumpAndSettle();
      expect(find.text('Not yet'), findsOneWidget);
      expect(
        find.textContaining(
          'Backup due: save a copy now, then at least every 3 days.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Create backup'));
      await waitFor(
        tester,
        'Export cancelled. Last successful export is unchanged.',
      );

      expect(await db.lastBackupAt(), isNull);
      expect(documents.shares, 0);
      documents.cancelled = false;
      await tester.tap(find.text('Create backup'));
      await waitFor(
        tester,
        'Backup exported. Keep a trusted copy away from this phone.',
      );

      expect(await db.lastBackupAt(), isNotNull);
      expect(
        documents.shares,
        1,
      ); // A cancelled chooser never claims another save.
      expect(documents.saved.existsSync(), true);
      expect(await db.cash(), 5000000);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'standalone Share backup opens chooser without updating last backup date and reports errors explicitly',
    (tester) async {
      final documents = TestDocuments(File('${directory.path}/saved.zip'))
        ..shareResult = true;
      await tester.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: BackupPage(
            db: db,
            target: target,
            onReopen: () {},
            documents: documents,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Share backup'));
      await waitFor(
        tester,
        'Android share chooser opened. Last backup date updates only when you save a copy with Create backup.',
      );
      expect(documents.shares, 1);
      expect(await db.lastBackupAt(), isNull);
      expect(
        tester.widget<InfoBanner>(find.byType(InfoBanner).first).error,
        isFalse,
      );

      documents.failShare = true;
      await tester.tap(find.text('Share backup'));
      await waitFor(
        tester,
        'Backup could not be shared. Check free space and try again. Current records are unchanged.',
      );
      expect(
        tester.widget<InfoBanner>(find.byType(InfoBanner).first).error,
        isTrue,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('3-day backup cadence toggles reminder on BackupPage', (
    tester,
  ) async {
    final twoDaysAgo = DateTime.now()
        .toUtc()
        .subtract(const Duration(days: 2))
        .toIso8601String();
    await db.customStatement('UPDATE settings SET last_backup_at_utc=?', [
      twoDaysAgo,
    ]);
    await tester.pumpWidget(
      MaterialApp(
        theme: khataLightTheme(),
        home: BackupPage(db: db, target: target, onReopen: () {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining(
        'Backup due: save a copy now, then at least every 3 days.',
      ),
      findsNothing,
    );
    await tester.pumpWidget(const SizedBox());

    final threeDaysAgo = DateTime.now()
        .toUtc()
        .subtract(const Duration(days: 3))
        .toIso8601String();
    await db.customStatement('UPDATE settings SET last_backup_at_utc=?', [
      threeDaysAgo,
    ]);
    await tester.pumpWidget(
      MaterialApp(
        theme: khataLightTheme(),
        home: BackupPage(db: db, target: target, onReopen: () {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining(
        'Backup due: save a copy now, then at least every 3 days.',
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });

  for (final dark in [false, true]) {
    testWidgets(
      'RestoreReviewPage compares current phone vs backup, warns on older/smaller backup, and keeps high-contrast destructive button (dark=$dark)',
      (tester) async {
        tester.view.physicalSize = const Size(320, 800);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        final preview = RestorePreview(
          File('${directory.path}/staged.sqlite'),
          '2026-12-20T10:00:00Z',
          'Backup Shop',
          100000,
          50000,
          3,
        );
        final current = CurrentShopSummary(
          open: true,
          business: 'Phone Shop',
          entries: 5,
          cash: 250000,
          stock: 120000,
          latestEntryAt: DateTime.utc(2026, 12, 22, 10),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? khataDarkTheme() : khataLightTheme(),
            home: RestoreReviewPage(preview: preview, current: current),
          ),
        );
        await tester.pumpAndSettle();
        final listScroll = find.byType(Scrollable).first;
        expect(find.textContaining('3 vs 5'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Selected backup'),
          150,
          scrollable: listScroll,
        );
        expect(find.text('Selected backup'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Backup Shop'),
          150,
          scrollable: listScroll,
        );
        expect(find.text('Backup Shop'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Current records on this phone'),
          150,
          scrollable: listScroll,
        );
        expect(find.text('Current records on this phone'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Phone Shop'),
          150,
          scrollable: listScroll,
        );
        expect(find.text('Phone Shop'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Stock at cost').last,
          150,
          scrollable: listScroll,
        );
        expect(find.text('Stock at cost'), findsAtLeastNWidgets(1));

        final button = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Restore and replace'),
        );
        final expectedBg = KhataPalette(dark: dark).error;
        final expectedFg = dark ? AppTokens.ink : VisualTokens.onHero;
        expect(button.style?.backgroundColor?.resolve({}), expectedBg);
        expect(button.style?.foregroundColor?.resolve({}), expectedFg);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'RestoreReviewPage handles unopened phone cleanly without false overwrite warning',
    (tester) async {
      final preview = RestorePreview(
        File('${directory.path}/staged.sqlite'),
        '2026-12-20T10:00:00Z',
        'Backup Shop',
        100000,
        50000,
        3,
      );
      const current = CurrentShopSummary(
        open: false,
        business: 'Not set up yet',
        entries: 0,
        cash: 0,
        stock: 0,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: RestoreReviewPage(preview: preview, current: current),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Current records on this phone'), findsOneWidget);
      expect(find.text('Shop not set up yet'), findsOneWidget);
      expect(find.textContaining('replace newer records'), findsNothing);
      expect(find.textContaining('fewer entries'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'backup actions, safety backups dialog and privacy notice fit at 320dp and doubled text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: khataLightTheme(),
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: BackupPage(db: db, target: target, onReopen: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.text('Safety backups'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Safety backups'));
      for (var i = 0; i < 50; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
        if (find
            .text('No pre-restore safety backups yet.')
            .evaluate()
            .isNotEmpty) {
          break;
        }
      }
      await tester.pumpAndSettle();
      expect(find.text('No pre-restore safety backups yet.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    },
  );
}
