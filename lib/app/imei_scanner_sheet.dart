import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../core/imei.dart';
import '../l10n/redesign_strings.dart';
import 'design.dart';

/// Result of one scanned or manually entered IMEI from [ImeiScannerSheet].
class ScannedImei {
  const ScannedImei({required this.imei, this.luhnOverridden = false});

  final String imei;
  final bool luhnOverridden;
}

/// Optional camera widget builder for deterministic widget tests without hardware camera.
typedef ImeiCameraViewBuilder = Widget Function(
  BuildContext context,
  void Function(String rawValue) onRawCode,
  bool torchOn,
);

enum _FeedbackTone { positive, caution, error }

/// Full-screen offline 1D barcode scanner modal with continuous scan loop,
/// Luhn validation, duplicate guards, torch toggle, and manual 15-digit fallback.
class ImeiScannerSheet extends StatefulWidget {
  const ImeiScannerSheet({
    super.key,
    this.continuous = false,
    this.allowLookupAny15Digit = false,
    this.condition = ImeiCondition.boxPack,
    this.initialImeis = const {},
    this.isInStockChecker,
    this.title,
    this.cameraViewBuilder,
    this.clock,
  });

  /// Optional test hook so end-to-end widget tests can inject a mock camera surface.
  @visibleForTesting
  static ImeiCameraViewBuilder? testCameraViewBuilder;

  final bool continuous;
  final bool allowLookupAny15Digit;
  final ImeiCondition condition;
  final Set<String> initialImeis;
  final Future<bool> Function(String imei15)? isInStockChecker;
  final String? title;
  final ImeiCameraViewBuilder? cameraViewBuilder;
  final DateTime Function()? clock;

  /// Launches the full-screen scanner in continuous multi-scan mode (for `+ Buy`).
  static Future<List<ScannedImei>?> scanMultiple(
    BuildContext context, {
    ImeiCondition condition = ImeiCondition.boxPack,
    Set<String> initialImeis = const {},
    Future<bool> Function(String imei15)? isInStockChecker,
    String? title,
    ImeiCameraViewBuilder? cameraViewBuilder,
    DateTime Function()? clock,
  }) => Navigator.push<List<ScannedImei>>(
    context,
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => ImeiScannerSheet(
        continuous: true,
        condition: condition,
        initialImeis: initialImeis,
        isInStockChecker: isInStockChecker,
        title: title,
        cameraViewBuilder: cameraViewBuilder,
        clock: clock,
      ),
    ),
  );

  /// Launches the full-screen scanner in single-scan mode (for `+ Sell` & `Stock`).
  static Future<String?> scanSingle(
    BuildContext context, {
    bool allowLookupAny15Digit = true,
    ImeiCondition condition = ImeiCondition.boxPack,
    Set<String> initialImeis = const {},
    Future<bool> Function(String imei15)? isInStockChecker,
    String? title,
    ImeiCameraViewBuilder? cameraViewBuilder,
    DateTime Function()? clock,
  }) => Navigator.push<String>(
    context,
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => ImeiScannerSheet(
        continuous: false,
        allowLookupAny15Digit: allowLookupAny15Digit,
        condition: condition,
        initialImeis: initialImeis,
        isInStockChecker: isInStockChecker,
        title: title,
        cameraViewBuilder: cameraViewBuilder,
        clock: clock,
      ),
    ),
  );

  @override
  State<ImeiScannerSheet> createState() => _ImeiScannerSheetState();
}

class _ImeiScannerSheetState extends State<ImeiScannerSheet>
    with WidgetsBindingObserver {
  static const _cooldown = Duration(milliseconds: 1200);
  static const _allowed1DFormats = [
    BarcodeFormat.code128,
    BarcodeFormat.code39,
    BarcodeFormat.code93,
    BarcodeFormat.itf14,
  ];

  MobileScannerController? _controller;
  final _manualController = TextEditingController();
  final _collected = <ScannedImei>[];
  final _lastAcceptedAt = <String, DateTime>{};
  final _dualSimSuppressedAt = <String, DateTime>{};
  final _inFlight = <String>{};

  String? _activeFramePrimaryImei;
  bool _frameResetScheduled = false;
  bool _torchOn = false;
  bool _popping = false;
  String? _feedbackMessage;
  _FeedbackTone _feedbackTone = _FeedbackTone.positive;
  String? _pendingOverrideImei;
  bool _pendingOverrideFromCamera = false;

  ImeiCameraViewBuilder? get _effectiveCameraBuilder =>
      widget.cameraViewBuilder ?? ImeiScannerSheet.testCameraViewBuilder;

  DateTime _now() => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_effectiveCameraBuilder == null) {
      _controller = MobileScannerController(
        formats: _allowed1DFormats,
        detectionSpeed: DetectionSpeed.normal,
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    _manualController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _controller;
    if (controller == null) return;
    switch (state) {
      case AppLifecycleState.resumed:
        controller.start().catchError((_) {});
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        if (_torchOn && mounted) {
          setState(() => _torchOn = false);
        }
        controller.stop().catchError((_) {});
    }
  }

  Future<void> _toggleTorch() async {
    final controller = _controller;
    if (controller != null) {
      try {
        await controller.toggleTorch();
      } catch (_) {
        // Torch may be unavailable on emulators or front-only devices.
      }
      if (!mounted) return;
      setState(() {
        _torchOn = controller.value.torchState == TorchState.on;
      });
    } else {
      setState(() => _torchOn = !_torchOn);
    }
  }

  void _setFeedback(
    String message,
    _FeedbackTone tone, {
    String? overrideImei,
    bool overrideFromCamera = false,
  }) {
    if (!mounted) return;
    setState(() {
      _feedbackMessage = message;
      _feedbackTone = tone;
      _pendingOverrideImei = overrideImei;
      _pendingOverrideFromCamera = overrideFromCamera;
    });
  }

  bool _isSessionDuplicate(String normalized) =>
      widget.initialImeis.contains(normalized) ||
      _collected.any((item) => item.imei == normalized);

  void _pruneExpired(Map<String, DateTime> timestamps, DateTime now) {
    timestamps.removeWhere((_, seen) => now.difference(seen) >= _cooldown);
  }

  void _scheduleFrameReset() {
    if (_frameResetScheduled) return;
    _frameResetScheduled = true;
    Timer.run(() {
      _frameResetScheduled = false;
      _activeFramePrimaryImei = null;
    });
  }

  void _handleBarcodeFrame(Iterable<String?> rawValues) {
    final frameImeis = <String>[];
    for (final raw in rawValues) {
      if (raw == null || raw.isEmpty) continue;
      final normalized = normalizeImei(raw);
      if (isValidImeiDigits(normalized) && !frameImeis.contains(normalized)) {
        frameImeis.add(normalized);
      }
    }
    if (frameImeis.isEmpty) return;

    final now = _now();
    _pruneExpired(_dualSimSuppressedAt, now);
    if (widget.continuous && frameImeis.length > 1) {
      for (final sibling in frameImeis.skip(1)) {
        _dualSimSuppressedAt[sibling] = now;
      }
    }
    _handleRawScan(frameImeis.first);
  }

  Future<void> _handleRawScan(String rawValue) async {
    final normalized = normalizeImei(rawValue);
    // Silently ignore non-15-digit reads (e.g., EAN-13/SKU/serial barcodes on boxes).
    if (!isValidImeiDigits(normalized)) return;

    final now = _now();
    _pruneExpired(_lastAcceptedAt, now);
    _pruneExpired(_dualSimSuppressedAt, now);

    // Dual-SIM same-frame guard: if a different 15-digit IMEI was already
    // emitted in the same frame/tick, suppress the secondary barcode so
    // IMEI 1 & IMEI 2 on one box are never silently added as two phones.
    if (widget.continuous) {
      if (_activeFramePrimaryImei != null &&
          _activeFramePrimaryImei != normalized) {
        _dualSimSuppressedAt[normalized] = now;
        return;
      }
      final suppressedAt = _dualSimSuppressedAt[normalized];
      if (suppressedAt != null && now.difference(suppressedAt) < _cooldown) {
        return;
      }
    }

    final previousAccepted = _lastAcceptedAt[normalized];
    if (previousAccepted != null &&
        now.difference(previousAccepted) < _cooldown) {
      return;
    }

    if (widget.continuous && _activeFramePrimaryImei == null) {
      _activeFramePrimaryImei = normalized;
      _scheduleFrameReset();
    }
    await _processCandidate(normalized, fromCamera: true);
  }

  Future<void> _submitManual() async {
    final normalized = normalizeImei(_manualController.text);
    if (!isValidImeiDigits(normalized)) {
      _setFeedback(R.enterImeiManual, _FeedbackTone.error);
      return;
    }
    await _processCandidate(normalized, fromCamera: false);
  }

  Future<void> _processCandidate(
    String normalized, {
    required bool fromCamera,
    bool forceLuhnOverride = false,
  }) async {
    if (_popping || _inFlight.contains(normalized)) return;
    _inFlight.add(normalized);
    try {
      if (widget.allowLookupAny15Digit) {
        if (fromCamera) _lastAcceptedAt[normalized] = _now();
        HapticFeedback.lightImpact();
        _popSingle(normalized);
        return;
      }

      if (_isSessionDuplicate(normalized)) {
        _setFeedback(R.duplicateImeiSession, _FeedbackTone.caution);
        return;
      }

      if (widget.isInStockChecker != null) {
        final alreadyInStock = await widget.isInStockChecker!(normalized);
        if (!mounted) return;
        if (alreadyInStock) {
          _setFeedback(R.duplicateImeiInStock, _FeedbackTone.error);
          return;
        }
      }

      final validLuhn = isValidLuhn(normalized);
      if (!validLuhn) {
        if (widget.condition == ImeiCondition.boxPack) {
          _setFeedback(R.imeiInvalidBoxPack, _FeedbackTone.error);
          return;
        }
        if (!forceLuhnOverride) {
          _setFeedback(
            '${R.imeiInvalidUsedWarning} ($normalized)',
            _FeedbackTone.caution,
            overrideImei: normalized,
            overrideFromCamera: fromCamera,
          );
          return;
        }
      }

      if (fromCamera) {
        _lastAcceptedAt[normalized] = _now();
      }
      HapticFeedback.lightImpact();
      if (!widget.continuous) {
        _popSingle(normalized);
        return;
      }
      setState(() {
        _collected.add(
          ScannedImei(imei: normalized, luhnOverridden: !validLuhn),
        );
        _pendingOverrideImei = null;
        _pendingOverrideFromCamera = false;
        _feedbackMessage = validLuhn
            ? '${R.imeiValid} · $normalized'
            : 'Added · $normalized';
        _feedbackTone = validLuhn
            ? _FeedbackTone.positive
            : _FeedbackTone.caution;
        if (!fromCamera) {
          _manualController.clear();
        }
      });
    } finally {
      _inFlight.remove(normalized);
    }
  }

  void _popSingle(String imei) {
    if (_popping || !mounted) return;
    _popping = true;
    Navigator.pop(context, imei);
  }

  void _finishContinuous() {
    if (_popping || !mounted) return;
    _popping = true;
    Navigator.pop(context, List<ScannedImei>.unmodifiable(_collected));
  }

  Widget _buildCameraViewport(BuildContext context, KhataPalette p) {
    final customBuilder = _effectiveCameraBuilder;
    if (customBuilder != null) {
      return customBuilder(context, _handleRawScan, _torchOn);
    }
    final controller = _controller!;
    return MobileScanner(
      controller: controller,
      onDetect: (capture) =>
          _handleBarcodeFrame(capture.barcodes.map((b) => b.rawValue)),
      errorBuilder: (context, error) => ColoredBox(
        color: p.heroFill,
        child: Center(
          child: Padding(
            padding: const EdgeInsetsDirectional.all(AppTokens.gap),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.no_photography_outlined,
                  size: 40,
                  color: VisualTokens.onHero,
                ),
                const SizedBox(height: AppTokens.compactGap),
                const Text(
                  R.cameraUnavailable,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: AppTokens.body,
                    color: VisualTokens.onHero,
                    fontWeight: AppTokens.weightMedium,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFeedbackBanner(BuildContext context, KhataPalette p) {
    final message = _feedbackMessage;
    if (message == null) return const SizedBox.shrink();
    final (bg, fg, icon) = switch (_feedbackTone) {
      _FeedbackTone.positive => (
        p.greenTint,
        p.green,
        Icons.check_circle_outline,
      ),
      _FeedbackTone.caution => (
        p.amberTint,
        p.amber,
        Icons.warning_amber_rounded,
      ),
      _FeedbackTone.error => (p.errorTint, p.error, Icons.error_outline),
    };
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(AppTokens.radius),
      child: Padding(
        padding: const EdgeInsetsDirectional.symmetric(
          horizontal: AppTokens.compactGap,
          vertical: AppTokens.innerGap,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: fg, size: 18),
                const SizedBox(width: AppTokens.innerGap),
                Expanded(
                  child: Text(
                    message,
                    style: TextStyle(
                      fontSize: AppTokens.caption,
                      color: fg,
                      fontWeight: AppTokens.weightMedium,
                    ),
                  ),
                ),
              ],
            ),
            if (_pendingOverrideImei != null &&
                widget.condition == ImeiCondition.used) ...[
              const SizedBox(height: AppTokens.innerGap),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: fg,
                    side: BorderSide(color: fg),
                    minimumSize: const Size(AppTokens.touch, AppTokens.touch),
                  ),
                  onPressed: () {
                    final pending = _pendingOverrideImei;
                    final fromCamera = _pendingOverrideFromCamera;
                    if (pending != null) {
                      _processCandidate(
                        pending,
                        fromCamera: fromCamera,
                        forceLuhnOverride: true,
                      );
                    }
                  },
                  child: const Text(R.useAnyway),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    final large =
        MediaQuery.textScalerOf(context).scale(1) >
        AppTokens.largeTextThreshold;
    final manual = inspectImei(_manualController.text);
    final manualDigits = manual.normalized.length;
    final manualComplete = manual.validDigits;
    final manualLuhnValid = manual.validLuhn;

    return Scaffold(
      backgroundColor: p.canvas,
      body: Column(
        children: [
          Material(
            color: p.surface,
            child: SafeArea(
              bottom: false,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: p.border)),
                ),
                child: Padding(
                  padding: const EdgeInsetsDirectional.symmetric(
                    horizontal: AppTokens.innerGap,
                    vertical: AppTokens.fieldInset,
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Close',
                        constraints: const BoxConstraints.tightFor(
                          width: AppTokens.touch,
                          height: AppTokens.touch,
                        ),
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                      ),
                      const SizedBox(width: AppTokens.fieldInset),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.title ?? R.scanImei,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: VisualTokens.tradeTitle.copyWith(
                                color: p.ink,
                              ),
                            ),
                            if (widget.continuous)
                              Text(
                                R.imeiScannedCount(_collected.length),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: AppTokens.caption,
                                  color: _collected.isNotEmpty
                                      ? p.green
                                      : p.grey,
                                  fontWeight: AppTokens.weightMedium,
                                ),
                              ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: R.toggleFlash,
                        constraints: const BoxConstraints.tightFor(
                          width: AppTokens.touch,
                          height: AppTokens.touch,
                        ),
                        onPressed: _toggleTorch,
                        color: _torchOn ? p.amber : p.ink,
                        icon: Icon(
                          _torchOn ? Icons.flash_on : Icons.flash_off_outlined,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                _buildCameraViewport(context, p),
                IgnorePointer(
                  child: Center(
                    child: Container(
                      width: 240,
                      height: 96,
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: VisualTokens.onHero.withValues(alpha: 0.85),
                          width: 2,
                        ),
                        borderRadius: BorderRadius.circular(AppTokens.radius),
                      ),
                    ),
                  ),
                ),
                if (_feedbackMessage != null)
                  PositionedDirectional(
                    start: AppTokens.gap,
                    end: AppTokens.gap,
                    bottom: AppTokens.compactGap,
                    child: _buildFeedbackBanner(context, p),
                  ),
              ],
            ),
          ),
          Material(
            color: p.surface,
            child: SafeArea(
              top: false,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: p.border)),
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * 0.45,
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsetsDirectional.all(
                      AppTokens.compactGap,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                R.imeiDigitsCount(manualDigits),
                                style: TextStyle(
                                  fontSize: AppTokens.caption,
                                  color: manualComplete
                                      ? (manualLuhnValid ||
                                                widget.allowLookupAny15Digit
                                            ? p.green
                                            : widget.condition ==
                                                  ImeiCondition.boxPack
                                            ? p.error
                                            : p.amber)
                                      : p.grey,
                                  fontWeight: AppTokens.weightMedium,
                                ),
                              ),
                            ),
                            if (manualComplete &&
                                !widget.allowLookupAny15Digit) ...[
                              Icon(
                                manualLuhnValid
                                    ? Icons.check_circle_outline
                                    : Icons.warning_amber_rounded,
                                size: 16,
                                color: manualLuhnValid
                                    ? p.green
                                    : widget.condition == ImeiCondition.boxPack
                                    ? p.error
                                    : p.amber,
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  manualLuhnValid
                                      ? R.imeiValid
                                      : 'Check digits',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: AppTokens.caption,
                                    color: manualLuhnValid
                                        ? p.green
                                        : widget.condition ==
                                              ImeiCondition.boxPack
                                        ? p.error
                                        : p.amber,
                                    fontWeight: AppTokens.weightMedium,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: AppTokens.fieldInset),
                        TextField(
                          controller: _manualController,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(15),
                          ],
                          onChanged: (_) => setState(() {}),
                          onSubmitted: (_) => _submitManual(),
                          style: VisualTokens.numRow.copyWith(color: p.ink),
                          decoration: const InputDecoration(
                            labelText: R.enterImeiManual,
                          ),
                        ),
                        const SizedBox(height: AppTokens.innerGap),
                        if (large || !widget.continuous) ...[
                          ConstrainedBox(
                            constraints: const BoxConstraints(
                              minHeight: AppTokens.touch,
                            ),
                            child: widget.continuous
                                ? OutlinedButton(
                                    onPressed: manualComplete
                                        ? _submitManual
                                        : null,
                                    child: const Text(R.addImei),
                                  )
                                : FilledButton(
                                    onPressed: manualComplete
                                        ? _submitManual
                                        : null,
                                    child: const Text(R.done),
                                  ),
                          ),
                          if (widget.continuous) ...[
                            const SizedBox(height: AppTokens.innerGap),
                            ConstrainedBox(
                              constraints: const BoxConstraints(
                                minHeight: AppTokens.touch,
                              ),
                              child: FilledButton(
                                onPressed: _finishContinuous,
                                child: const Text(R.done),
                              ),
                            ),
                          ],
                        ] else
                          Row(
                            children: [
                              Expanded(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    minHeight: AppTokens.touch,
                                  ),
                                  child: OutlinedButton(
                                    onPressed: manualComplete
                                        ? _submitManual
                                        : null,
                                    child: const Text(R.addImei),
                                  ),
                                ),
                              ),
                              const SizedBox(width: AppTokens.innerGap),
                              Expanded(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    minHeight: AppTokens.touch,
                                  ),
                                  child: FilledButton(
                                    onPressed: _finishContinuous,
                                    child: const Text(R.done),
                                  ),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
