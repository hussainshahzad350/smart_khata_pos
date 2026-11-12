import 'dart:io';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/backup_page.dart';
import 'package:smart_khata_app/data/shop_database.dart';

class TestDocuments extends BackupDocuments {
  TestDocuments(this.saved);
  final File saved;
  bool cancelled = true;
  int shares = 0;
  @override
  Future<bool> share(File file) async {
    shares++;
    return false;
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
      await tester.pumpAndSettle();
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
    'backup actions and privacy notice fit at 360dp and doubled text',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: BackupPage(db: db, target: target, onReopen: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
