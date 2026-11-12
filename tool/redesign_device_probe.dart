// Isolated Android QA entry point; never targets the shop's application ID.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:smart_khata_app/app/app.dart';
import 'package:smart_khata_app/app/appearance.dart';
import 'package:smart_khata_app/app/home_redesign.dart';
import 'package:smart_khata_app/app/trade_page.dart';
import 'package:smart_khata_app/app/transaction_detail.dart';
import 'package:smart_khata_app/app/customer_receipt.dart';
import 'package:smart_khata_app/data/shop_database.dart';
import 'package:smart_khata_app/data/trade.dart';

class ProbeAppearance extends AppearanceStore {
  ThemeMode mode = ThemeMode.light;
  @override
  Future<ThemeMode> read() async => mode;
  @override
  Future<void> write(ThemeMode value) async {
    mode = value;
  }
}

class ProbeVisibility extends ProfitVisibilityStore {
  bool visible = true;
  @override
  Future<bool> read() async => visible;
  @override
  Future<void> write(bool value) async {
    visible = value;
  }
}

Iterable<Element> elements() sync* {
  final root = WidgetsBinding.instance.rootElement;
  if (root == null) return;
  final result = <Element>[];
  void visit(Element e) {
    result.add(e);
    e.visitChildren(visit);
  }

  visit(root);
  yield* result;
}

NavigatorState navigator() => elements()
    .whereType<StatefulElement>()
    .map((e) => e.state)
    .whereType<NavigatorState>()
    .first;
Future<void> settle() async {
  await Future<void>.delayed(const Duration(milliseconds: 800));
  await WidgetsBinding.instance.endOfFrame;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!const bool.fromEnvironment('REDESIGN_PROBE') || !kReleaseMode) {
    throw StateError('Isolated release probe required');
  }
  const channel = MethodChannel('smart_khata/backup_documents');
  if (await channel.invokeMethod<String>('applicationId') !=
      'com.smartkhata.smart_khata_app.verification') {
    throw StateError('Refusing the shop application ID');
  }
  final errors = <String>[];
  FlutterError.onError = (d) {
    errors.add(d.exceptionAsString());
    FlutterError.presentError(d);
  };
  final db = ShopDatabase(
    name: 'redesign_probe_${DateTime.now().microsecondsSinceEpoch}',
  );
  for (var i = 1; i <= 6; i++) {
    await db.addProduct('Cable model $i', 'C$i', 'Accessories', 20000, null);
  }
  final products = await db.products();
  await db.openShop('opening', 'Redesign verification', 5000000, [
    for (final p in products) OpeningLine(p.read<String>('id'), 20, 10000),
  ]);
  await db.customStatement('UPDATE settings SET last_backup_at_utc=?', [
    DateTime.now().toUtc().toIso8601String(),
  ]); // Fixture only; no export is claimed.
  await db.postTrade(
    operationId: 'buy',
    sale: false,
    lines: [TradeLine(products.first.read<String>('id'), 2, 12000)],
    freight: 300,
  );
  final sale = await db.postTrade(
    operationId: 'sale',
    sale: true,
    lines: [
      for (final p in products) TradeLine(p.read<String>('id'), 1, 20000),
    ],
    note: 'PRIVATE_NOTE',
    reference: 'PRIVATE_REF',
  );
  for (var i = 0; i < 4; i++) {
    await db.postTrade(
      operationId: 'sale$i',
      sale: true,
      lines: [TradeLine(products.first.read<String>('id'), 1, 20000)],
    );
  }
  await db.postCash(
    operationId: 'expense',
    kind: CashKind.expense,
    amount: 2000,
    category: 'Transport',
    reason: 'Delivery',
  );
  await db.postCash(
    operationId: 'withdrawal',
    kind: CashKind.withdrawal,
    amount: 3000,
    category: 'Owner',
    reason: 'Personal',
  );
  await db.verifyLedger();
  final container = ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(db),
      appearanceStoreProvider.overrideWithValue(ProbeAppearance()),
      profitVisibilityStoreProvider.overrideWithValue(ProbeVisibility()),
    ],
  );
  final scale = ValueNotifier(1.0), boundary = GlobalKey();
  runApp(
    UncontrolledProviderScope(
      container: container,
      child: SmartKhataApp(
        builder: (context, child) => ValueListenableBuilder<double>(
          valueListenable: scale,
          builder: (context, value, _) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(value)),
            child: RepaintBoundary(key: boundary, child: child!),
          ),
        ),
      ),
    ),
  );
  final directory = Directory(
    '${(await getExternalStorageDirectory())!.path}/redesign',
  );
  await directory.create(recursive: true);
  final screenshots = <String>[];
  Future<void> shot(String name) async {
    await settle();
    final image =
        await (boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary)
            .toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File(
      '${directory.path}/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
    screenshots.add(name);
  }

  final report = <String, Object?>{
    'startedAtUtc': DateTime.now().toUtc().toIso8601String(),
    'isolatedPackage': true,
    'screenshots': screenshots,
    'frameworkErrors': errors,
  };
  try {
    for (final dark in [false, true]) {
      for (final factor in [1.0, 2.0]) {
        scale.value = factor;
        await container
            .read(appearanceProvider.notifier)
            .choose(dark ? ThemeMode.dark : ThemeMode.light);
        await settle();
        final suffix = '${dark ? 'dark' : 'light'}-${factor.toInt()}';
        navigator().popUntil((r) => r.isFirst);
        await settle();
        final home =
            elements()
                    .whereType<StatefulElement>()
                    .firstWhere((e) => e.widget is ShopHome)
                    .state
                as dynamic;
        home.selectTab(0);
        await shot('home-$suffix');
        final current = await db.products();
        navigator().push<void>(
          MaterialPageRoute(
            builder: (_) => TradePage(
              db: db,
              sale: true,
              products: current,
              initialProduct: current.first,
            ),
          ),
        );
        await shot('sell-$suffix');
        final review = elements()
            .map((e) => e.widget)
            .whereType<FilledButton>()
            .firstWhere(
              (b) =>
                  b.child is Text && (b.child! as Text).data == 'Review sale',
            );
        review.onPressed!();
        await shot('confirm-sale-$suffix');
        navigator().pop();
        await settle();
        navigator().pop();
        await settle();
        navigator().push<void>(
          MaterialPageRoute(
            builder: (_) => TradePage(
              db: db,
              sale: false,
              products: current,
              initialProduct: current.first,
            ),
          ),
        );
        await shot('buy-$suffix');
        navigator().pop();
        await settle();
        home.selectTab(3);
        await shot('history-$suffix');
        home.selectTab(0);
        await settle();
        navigator().push<void>(
          MaterialPageRoute(
            builder: (_) => TransactionDetailScreen(db: db, id: sale),
          ),
        );
        await shot('detail-$suffix');
        navigator().pop();
        await settle();
        navigator().push<void>(
          MaterialPageRoute(
            builder: (_) => ReceiptScreen(db: db, transactionId: sale),
          ),
        );
        await shot('receipt-$suffix');
        navigator().pop();
        await settle();
      }
    }
    scale.value = 1;
    await container.read(appearanceProvider.notifier).choose(ThemeMode.light);
    await settle();
    navigator().push<void>(
      MaterialPageRoute(
        builder: (_) => ReceiptScreen(db: db, transactionId: sale),
      ),
    );
    await settle();
    report['passed'] = errors.isEmpty;
    report['completedAtUtc'] = DateTime.now().toUtc().toIso8601String();
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    report['logicalWidth'] = view.physicalSize.width / view.devicePixelRatio;
    report['logicalHeight'] = view.physicalSize.height / view.devicePixelRatio;
  } catch (e, stack) {
    report['passed'] = false;
    report['error'] = '$e';
    report['stack'] = '$stack';
  }
  await File(
    '${directory.path}/result.json',
  ).writeAsString(jsonEncode(report), flush: true);
  await channel.invokeMethod<bool>('verificationEvidence', {
    'json': jsonEncode(report),
  });
}
