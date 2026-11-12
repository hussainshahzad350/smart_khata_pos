import '../core/display_dates.dart';
import '../l10n/redesign_strings.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../data/shop_database.dart';
import '../core/finance.dart';
import 'design.dart';
import 'redesign_models.dart';
import 'redesign_providers.dart';
import 'redesign_widgets.dart';

/// Customer-only rendering. A local light theme fixes the exported appearance.
class ReceiptCard extends StatelessWidget {
  const ReceiptCard({super.key, required this.data});
  final ReceiptData data;
  @override
  Widget build(BuildContext context) => Theme(
    data: khataLightTheme(),
    child: Builder(
      builder: (context) => SizedBox(
        width: AppTokens.receiptWidth,
        child: Material(
          color: AppTokens.surface,
          child: Padding(
            padding: const EdgeInsetsDirectional.all(AppTokens.gap),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  data.shop,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                Text(
                  R.receiptTitle(data.number),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(
                  '${readableDate(data.date)} · ${data.time}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (data.cancelled)
                  const StatusChip(
                    label: R.cancelled,
                    icon: Icons.cancel_outlined,
                    tone: StatusTone.caution,
                  ),
                const Divider(height: AppTokens.gap),
                for (final item in data.items) ...[
                  MoneyRow(label: item.name, amount: item.amount),
                  Text(
                    R.quantityPrice(item.quantity, money(item.unitPrice)),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: AppTokens.innerGap),
                ],
                const Divider(height: AppTokens.compactGap),
                MoneyRow(label: R.total, amount: data.total),
                const SizedBox(height: AppTokens.innerGap),
                const Text(R.paidInCash),
                const SizedBox(height: AppTokens.gap),
                const Text(R.thankYou, textAlign: TextAlign.center),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Reuses Android's existing FileProvider and system share-sheet mechanism.
class ReceiptShare {
  static const channel = MethodChannel('smart_khata/receipt_share');
  Future<bool> image(File file) async =>
      await channel.invokeMethod<bool>('image', {'path': file.path}) ?? false;
  Future<void> text(String text) async =>
      channel.invokeMethod<void>('text', {'text': text});
  Future<File> temporaryPng(List<int> bytes) async {
    final directory = Directory(
      '${(await getTemporaryDirectory()).path}/receipt-share',
    );
    await directory.create(recursive: true);
    return File(
      '${directory.path}/receipt-${const Uuid().v4()}.png',
    ).writeAsBytes(bytes, flush: true);
  }
}

final receiptShareProvider = Provider((ref) => ReceiptShare());

class ReceiptScreen extends StatelessWidget {
  const ReceiptScreen({
    super.key,
    required this.db,
    required this.transactionId,
  });
  final ShopDatabase db;
  final String transactionId;
  @override
  Widget build(BuildContext context) => ProviderScope(
    child: _ReceiptView(db: db, id: transactionId),
  );
}

class _ReceiptView extends ConsumerStatefulWidget {
  const _ReceiptView({required this.db, required this.id});
  final ShopDatabase db;
  final String id;
  @override
  ConsumerState<_ReceiptView> createState() => _ReceiptViewState();
}

class _ReceiptViewState extends ConsumerState<_ReceiptView> {
  final boundaryKey = GlobalKey();
  bool sharing = false;
  String? error;
  RecordKey get record => (db: widget.db, id: widget.id);
  Future<void> share({bool asText = false}) async {
    if (sharing) return;
    setState(() {
      sharing = true;
      error = null;
    });
    File? file;
    ui.Image? captured;
    try {
      final current = await ref
          .read(redesignQueriesProvider(widget.db))
          .receipt(widget.id);
      if (current.cancelled) {
        ref.invalidate(receiptDataProvider(record));
        return;
      }
      final service = ref.read(receiptShareProvider);
      if (asText) {
        await service.text(current.text);
      } else {
        await WidgetsBinding.instance.endOfFrame;
        final boundary =
            boundaryKey.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        captured = await boundary.toImage(pixelRatio: AppTokens.receiptRatio);
        final bytes = await captured.toByteData(format: ui.ImageByteFormat.png);
        file = await service.temporaryPng(bytes!.buffer.asUint8List());
        await service.image(file);
      }
    } catch (_) {
      if (mounted) setState(() => error = R.shareError);
    } finally {
      captured?.dispose();
      if (file != null && await file.exists()) await file.delete();
      if (mounted) setState(() => sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(receiptDataProvider(record));
    final receipt = data.asData?.value;
    return PopScope(
      canPop: !sharing,
      child: KhataScaffold(
        title: R.receipt,
        footer: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (error != null) InfoBanner(error!, error: true),
            FilledButton(
              onPressed: sharing || receipt == null || receipt.cancelled
                  ? null
                  : share,
              child: const Text(R.share),
            ),
            TextButton(
              onPressed: sharing || receipt == null || receipt.cancelled
                  ? null
                  : () => share(asText: true),
              child: const Text(R.shareAsText),
            ),
          ],
        ),
        body: data.when(
          loading: () => const LoadingSkeleton(),
          error: (_, _) => Center(
            child: TextButton(
              onPressed: () => ref.invalidate(receiptDataProvider(record)),
              child: const Text(R.receiptError),
            ),
          ),
          data: (value) => SingleChildScrollView(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: MediaQuery.sizeOf(context).width,
                ),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: RepaintBoundary(
                    key: boundaryKey,
                    child: ReceiptCard(data: value),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
