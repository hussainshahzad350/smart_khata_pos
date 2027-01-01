import '../core/display_dates.dart';
import '../core/finance.dart' show money;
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
      builder: (context) {
        final p = context.khata;
        final radius = BorderRadius.circular(16);
        return SizedBox(
          width: AppTokens.receiptWidth,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              color: p.surface,
              boxShadow: [
                BoxShadow(
                  color: p.ink.withValues(alpha: VisualTokens.receiptShadow),
                  offset: const Offset(0, 2),
                  blurRadius: 12,
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                VisualTokens.receiptBandInset,
                24,
                VisualTokens.receiptBandInset,
                16,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    data.shop,
                    textAlign: TextAlign.center,
                    style: VisualTokens.receiptBusiness.copyWith(color: p.ink),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${R.receiptTitle(data.number)} · ${readableDate(data.date)}, ${data.time}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: AppTokens.caption,
                      color: p.grey,
                      fontWeight: AppTokens.weightRegular,
                    ),
                  ),
                  if (data.accountName != null &&
                      data.accountName!.trim().isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      data.accountName!.trim(),
                      textAlign: TextAlign.center,
                      style: VisualTokens.title15.copyWith(color: p.ink),
                    ),
                  ],
                  const Padding(
                    padding: EdgeInsetsDirectional.symmetric(vertical: 16),
                    child: Padding(
                      padding: EdgeInsetsDirectional.symmetric(horizontal: 14),
                      child: ReceiptRule(),
                    ),
                  ),
                  for (var index = 0; index < data.items.length; index++) ...[
                    if (index > 0) const SizedBox(height: 12),
                    Padding(
                      padding: const EdgeInsetsDirectional.symmetric(
                        horizontal: 14,
                      ),
                      child: _ReceiptLineView(item: data.items[index]),
                    ),
                  ],
                  const SizedBox(height: 16),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: p.info,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Padding(
                      padding: const EdgeInsetsDirectional.symmetric(
                        vertical: 12,
                        horizontal: 14,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              R.total.toUpperCase(),
                              style: VisualTokens.micro.copyWith(color: p.grey),
                            ),
                          ),
                          Expanded(
                            child: AmountText(
                              data.total,
                              numberStyle: VisualTokens.receiptTotal,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (!data.isFullCash) ...[
                    const SizedBox(height: 10),
                    Padding(
                      padding: const EdgeInsetsDirectional.symmetric(
                        horizontal: 14,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Paid',
                              style: TextStyle(
                                fontSize: AppTokens.caption,
                                color: p.grey,
                              ),
                            ),
                          ),
                          Text(
                            money(data.effectivePaidPaisa),
                            style: TextStyle(
                              fontSize: AppTokens.caption,
                              fontWeight: AppTokens.weightMedium,
                              color: p.ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Padding(
                      padding: const EdgeInsetsDirectional.symmetric(
                        horizontal: 14,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Balance due',
                              style: TextStyle(
                                fontSize: AppTokens.caption,
                                fontWeight: AppTokens.weightMedium,
                                color: p.amber,
                              ),
                            ),
                          ),
                          Text(
                            money(data.balanceDuePaisa),
                            style: TextStyle(
                              fontSize: AppTokens.caption,
                              fontWeight: AppTokens.weightBold,
                              color: p.amber,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  if (!data.cancelled &&
                      data.returnStatus != ReceiptReturnStatus.none)
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: AppTokens.innerGap,
                      runSpacing: AppTokens.innerGap,
                      children: [
                        _ReceiptPill(
                          label: data.paymentBadgeLabel,
                          background: data.isFullCash
                              ? p.greenTint
                              : p.amberTint,
                          foreground: data.isFullCash ? p.green : p.amber,
                        ),
                        _ReceiptPill(
                          label: data.returnStatus == ReceiptReturnStatus.full
                              ? R.returned
                              : R.partiallyReturned,
                          background:
                              data.returnStatus == ReceiptReturnStatus.full
                              ? p.errorTint
                              : p.amberTint,
                          foreground:
                              data.returnStatus == ReceiptReturnStatus.full
                              ? p.error
                              : p.amber,
                        ),
                      ],
                    )
                  else
                    _ReceiptPill(
                      label: data.cancelled
                          ? R.cancelled
                          : data.paymentBadgeLabel,
                      background: data.cancelled
                          ? p.errorTint
                          : data.isFullCash
                          ? p.greenTint
                          : p.amberTint,
                      foreground: data.cancelled
                          ? p.error
                          : data.isFullCash
                          ? p.green
                          : p.amber,
                    ),
                  const SizedBox(height: 14),
                  Text(
                    R.thankYou,
                    style: VisualTokens.title15.copyWith(color: p.ink),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const BrandMark(size: 14),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'Receipt by Smart Khata',
                          style: TextStyle(
                            fontSize: VisualTokens.micro.fontSize,
                            color: p.grey,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

class _ReceiptPill extends StatelessWidget {
  const _ReceiptPill({
    required this.label,
    required this.background,
    required this.foreground,
  });
  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(
      color: background,
      shape: const StadiumBorder(),
    ),
    child: Padding(
      padding: const EdgeInsetsDirectional.symmetric(
        vertical: 5,
        horizontal: 12,
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: AppTokens.caption,
          fontWeight: AppTokens.weightMedium,
          color: foreground,
        ),
      ),
    ),
  );
}

class _ReceiptLineView extends StatelessWidget {
  const _ReceiptLineView({required this.item});
  final ReceiptLine item;

  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    final header = Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Expanded(
          flex: VisualTokens.receiptNameFlex,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.name,
                style: VisualTokens.title15.copyWith(color: p.ink),
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  '${item.quantity} × ${money(item.unitPrice).replaceFirst('PKR ', '')}',
                  softWrap: false,
                  style: TextStyle(
                    fontSize: AppTokens.caption,
                    color: p.grey,
                    fontWeight: AppTokens.weightRegular,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: AmountText(
            item.amount,
            numberStyle: VisualTokens.numRow,
            rowCurrency: true,
          ),
        ),
      ],
    );
    if (item.imeiUnits.isEmpty) return header;
    final imeiStyle = TextStyle(
      fontSize: AppTokens.caption,
      color: p.grey,
      fontWeight: AppTokens.weightRegular,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        const SizedBox(height: AppTokens.fieldInset),
        for (var i = 0; i < item.imeiUnits.length; i++) ...[
          if (i > 0) const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              'IMEI: ${item.imeiUnits[i].imei1}',
              softWrap: false,
              style: imeiStyle.copyWith(color: p.ink),
            ),
          ),
          if (item.imeiUnits[i].imei2 != null)
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                'IMEI 2: ${item.imeiUnits[i].imei2}',
                softWrap: false,
                style: imeiStyle,
              ),
            ),
          if (item.imeiUnits[i].usedPtaLabel != null)
            Text(
              item.imeiUnits[i].usedPtaLabel!,
              style: imeiStyle.copyWith(fontWeight: AppTokens.weightMedium),
            ),
        ],
      ],
    );
  }
}

class ReceiptPreview extends StatelessWidget {
  const ReceiptPreview({
    super.key,
    required this.receipt,
    required this.captureKey,
    required this.capture,
  });
  final ReceiptData receipt;
  final GlobalKey captureKey;
  final bool capture;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) => Stack(
      clipBehavior: Clip.none,
      children: [
        // The export is painted at a fixed width behind the opaque preview.
        if (capture)
          PositionedDirectional(
            top: 0,
            start: 0,
            width: AppTokens.receiptWidth + 24 + 24,
            child: ExcludeSemantics(
              child: RepaintBoundary(
                key: captureKey,
                child: ColoredBox(
                  color: VisualTokens.receiptExportBackground,
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: ReceiptCard(data: receipt),
                  ),
                ),
              ),
            ),
          ),
        Positioned.fill(
          child: ColoredBox(
            color: context.khata.canvas,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Align(
                alignment: Alignment.topCenter,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.topCenter,
                  child: ReceiptCard(data: receipt),
                ),
              ),
            ),
          ),
        ),
        SizedBox(width: bounds.maxWidth, height: bounds.maxHeight),
      ],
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

Future<String?> shareReceiptAction({
  required WidgetRef ref,
  required ShopDatabase db,
  required String transactionId,
  required GlobalKey boundaryKey,
  required bool asText,
  required bool Function() isMounted,
}) async {
  File? file;
  ui.Image? captured;
  try {
    final current = await ref
        .read(redesignQueriesProvider(db))
        .receipt(transactionId);
    if (!isMounted()) return null;
    if (current.cancelled) {
      ref.invalidate(receiptDataProvider((db: db, id: transactionId)));
      return null;
    }
    final service = ref.read(receiptShareProvider);
    if (asText) {
      await service.text(current.text);
      return null;
    }
    await WidgetsBinding.instance.endOfFrame;
    if (!isMounted()) return null;
    final renderObject = boundaryKey.currentContext?.findRenderObject();
    if (renderObject is! RenderRepaintBoundary) {
      return R.shareError;
    }
    captured = await renderObject.toImage(pixelRatio: AppTokens.receiptRatio);
    final bytes = await captured.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) {
      return R.shareError;
    }
    file = await service.temporaryPng(bytes.buffer.asUint8List());
    if (!isMounted()) return null;
    await service.image(file);
    return null;
  } catch (_) {
    return R.shareError;
  } finally {
    captured?.dispose();
    if (file != null && await file.exists()) await file.delete();
  }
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
    final result = await shareReceiptAction(
      ref: ref,
      db: widget.db,
      transactionId: widget.id,
      boundaryKey: boundaryKey,
      asText: asText,
      isMounted: () => mounted,
    );
    if (mounted) {
      setState(() {
        error = result;
        sharing = false;
      });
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
        compactBack: true,
        titleWidget: const Text(R.receipt, style: VisualTokens.tradeTitle),
        footerPadding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 24),
        footer: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (error != null) InfoBanner(error!, error: true),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: AppTokens.touch),
              child: FilledButton(
                onPressed: sharing || receipt == null || receipt.cancelled
                    ? null
                    : share,
                style: FilledButton.styleFrom(
                  textStyle: VisualTokens.actionText,
                ),
                child: const Text(R.shareReceipt),
              ),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: AppTokens.touch),
              child: TextButton(
                onPressed: sharing || receipt == null || receipt.cancelled
                    ? null
                    : () => share(asText: true),
                style: TextButton.styleFrom(
                  minimumSize: const Size(AppTokens.touch, AppTokens.touch),
                  textStyle: VisualTokens.title15,
                ),
                child: const Text(R.shareAsText),
              ),
            ),
          ],
        ),
        body: data.when(
          loading: () => const LoadingSkeleton(),
          error: (_, _) => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(R.receiptLoadError),
                TextButton(
                  onPressed: () => ref.invalidate(receiptDataProvider(record)),
                  child: const Text(R.retry),
                ),
              ],
            ),
          ),
          data: (value) => ReceiptPreview(
            receipt: value,
            captureKey: boundaryKey,
            capture: sharing,
          ),
        ),
      ),
    );
  }
}
