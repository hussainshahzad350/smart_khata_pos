import 'dart:async';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/app.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/redesign_models.dart';
import 'package:smart_khata_app/app/welcome_page.dart';
import 'package:smart_khata_app/data/shop_database.dart';

void main() {
  testWidgets('splash lasts only until the first snapshot completes', (
    t,
  ) async {
    final ready = Completer<void>();
    final db = ShopDatabase.testing(NativeDatabase.memory());
    addTearDown(db.close);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          snapshotProvider.overrideWith((ref) async {
            await ready.future;
            return (
              home: await RedesignQueries(db).home(DateTime.utc(2024, 11, 11)),
              open: false,
              products: await db.products(),
              cash: 0,
              stock: 0,
              clockWarning: null,
              lastBackup: null,
              business: null,
              accountsOverview: await db.accountsOverview(
                includeArchived: true,
              ),
            );
          }),
        ],
        child: const SmartKhataApp(),
      ),
    );
    await t.pump();
    expect(find.byType(BrandSplash), findsOneWidget);
    ready.complete();
    await t.pumpAndSettle();
    expect(find.byType(BrandSplash), findsNothing);
    expect(find.byType(WelcomePage), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
