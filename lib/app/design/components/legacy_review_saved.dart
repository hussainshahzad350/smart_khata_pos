import 'package:flutter/material.dart';

import '../../../core/display_dates.dart';
import '../../ledger_events.dart';
import '../tokens.dart';
import 'bars_banners.dart';
import 'buttons.dart';
import 'cards.dart';
import 'money.dart';
import 'scaffold_tabs.dart';

/// Summary values retain integer paisa until their display widget formats them.
class _SummaryValue extends StatelessWidget {
  const _SummaryValue(
    this.value, {
    this.size = AppTokens.body,
    this.textAlign = TextAlign.start,
    this.wholeRupees = false,
  });
  final Object value;
  final double size;
  final TextAlign textAlign;
  final bool wholeRupees;

  @override
  Widget build(BuildContext context) => value is int
      ? AmountText(
          value as int,
          size: size,
          textAlign: textAlign,
          wholeRupees: wholeRupees,
        )
      : Text(
          value.toString(),
          textAlign: textAlign,
          style: TextStyle(
            fontSize: size,
            fontWeight: size == 20
                ? AppTokens.weightBold
                : AppTokens.weightMedium,
          ),
        );
}

/// Cash movement and its active date range, independent of the current balance.
class HistoryCashSummary extends StatelessWidget {
  const HistoryCashSummary({super.key, required this.amount, this.range});
  final int amount;
  final DateTimeRange? range;

  @override
  Widget build(BuildContext context) {
    final dates = range;
    final period = dates == null
        ? 'All dates'
        : dates.start == dates.end
        ? readableDate(dates.start.toIso8601String())
        : '${readableDate(dates.start.toIso8601String())} – ${readableDate(dates.end.toIso8601String())}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Cash change · $period',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 4),
        AmountText(amount, signed: true, textAlign: TextAlign.start),
        const SizedBox(height: 4),
        Text(
          'For the selected dates and filters. Includes opening cash when shown.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

bool isUserSafeLedgerMessage(String message) {
  final trimmed = message.trim();
  if (trimmed.isEmpty) return false;
  const blockedFragments = [
    'Missing operation ID',
    'Missing original ',
    'Unsupported IMEI link event',
    'Duplicate return line',
    'Line does not belong',
    'Selected IMEI unit does not belong',
    'Selected IMEI unit is not returnable',
    'Each selected IMEI unit must be unique',
    'Each returned IMEI unit must be unique',
    'IMEI units are only allowed',
    'IMEI unit IDs are only allowed',
    'Ledger reconciliation failed',
    'Negative ledger balance',
    'Stock ledger does not match',
    'IMEI unit inventory does not match',
    'IMEI units found for non-IMEI',
    'This entry type cannot be reversed directly',
    'Sale returns can only be posted',
    'Purchase returns can only be posted',
    'SqliteException',
    'SQLITE_',
    'Foreign key',
  ];
  for (final fragment in blockedFragments) {
    if (trimmed.contains(fragment)) return false;
  }
  const allowedPrefixes = [
    'Not enough cash',
    'Only ',
    'Complete opening setup first',
    'Select ',
    'Enter ',
    'Cannot return a cancelled',
    'Original sale not found',
    'Original purchase not found',
    'Entry not found',
    'Entry is already cancelled',
    'Reversal entries cannot be cancelled',
    'Opening balance cannot be cancelled',
    'IMEI is already in stock',
    'Invalid IMEI checksum for Box Pack',
    'Product ',
    'That product code',
    'Existing stock ',
    'Use a ',
    'Amount is ',
    'Count matches ',
  ];
  return allowedPrefixes.any(trimmed.startsWith);
}

/// Maps domain/validation errors to clean user-facing copy without `.toString()`.
String? extractCleanLedgerError(Object error) {
  String? raw;
  if (error is FormatException) {
    raw = error.message;
  } else if (error is StateError) {
    raw = error.message;
  } else if (error is ArgumentError) {
    final msg = error.message;
    if (msg is String) raw = msg;
  }
  if (raw == null) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  if (trimmed.contains('Active IMEI duplicate')) {
    return 'IMEI is already in stock.';
  }
  if (trimmed.startsWith('Invalid IMEI checksum for Box Pack')) {
    return 'Invalid IMEI digits for Box Pack.';
  }
  return isUserSafeLedgerMessage(trimmed) ? trimmed : null;
}

/// Responsive metric grid, reflowing at narrow widths or large text.
class MetricGrid extends StatelessWidget {
  const MetricGrid({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (c, b) {
      final columns =
          b.maxWidth < 280 || MediaQuery.textScalerOf(c).scale(1) > 1.3 ? 1 : 2;
      return Wrap(
        spacing: 16,
        runSpacing: 16,
        children: [
          for (final child in children)
            SizedBox(
              width: columns == 1 ? b.maxWidth : (b.maxWidth - 16) / 2,
              child: child,
            ),
        ],
      );
    },
  );
}

/// A common receipt, atomic confirmation and completed-save route.
class ReviewPage extends StatefulWidget {
  const ReviewPage({
    super.key,
    required this.title,
    required this.amountLabel,
    required this.amount,
    required this.rows,
    this.before,
    this.after,
    required this.onConfirm,
    this.note,
    this.noteContent,
    this.confirmLabel = 'Confirm',
    this.destructive = false,
    this.wholeRupeeRows = const {},
  });
  final String title, amountLabel, confirmLabel;
  final int amount;
  final int? before, after;
  final Map<String, Object> rows;
  final String? note;
  final Widget? noteContent;
  final bool destructive;
  final Set<String> wholeRupeeRows;
  final Future<SavedReceipt> Function() onConfirm;
  @override
  State<ReviewPage> createState() => _ReviewPageState();
}

class _ReviewPageState extends State<ReviewPage> {
  bool saving = false;
  String? error;
  Future<void> confirm() async {
    if (saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final saved = await widget.onConfirm();
      notifyLedgerChanged();
      if (mounted) {
        Navigator.pushReplacement<void, void>(
          context,
          MaterialPageRoute(builder: (_) => SavedPage(receipt: saved)),
        );
      }
    } catch (e) {
      if (mounted) {
        final detail = extractCleanLedgerError(e);
        setState(
          () => error = detail == null
              ? 'Not saved. Your details are still here. Please retry.'
              : 'Not saved. $detail Your details are still here.',
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: KhataScaffold(
      title: widget.title,
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (error != null) ...[
            InfoBanner(error!, error: true),
            const SizedBox(height: 12),
          ],
          SizedBox(
            width: double.infinity,
            child: PrimaryButton(
              style: widget.destructive
                  ? FilledButton.styleFrom(
                      backgroundColor: context.khata.error,
                      foregroundColor: context.khata.dark
                          ? AppTokens.ink
                          : VisualTokens.onHero,
                    )
                  : null,
              onPressed: saving ? null : confirm,
              child: Text(saving ? 'Saving…' : widget.confirmLabel),
            ),
          ),
          TextButton(
            onPressed: saving ? null : () => Navigator.pop(context),
            child: const Text('Back to edit'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SurfaceCard(
            child: Column(
              children: [
                Text(
                  widget.amountLabel,
                  style: TextStyle(color: context.khata.grey),
                ),
                const SizedBox(height: 12),
                MoneyText(widget.amount, size: 36),
                const Divider(height: 32),
                for (final row in widget.rows.entries)
                  Padding(
                    padding: const EdgeInsetsDirectional.symmetric(
                      vertical: 10,
                    ),
                    child: LayoutBuilder(
                      builder: (c, b) =>
                          b.maxWidth < 300 ||
                              MediaQuery.textScalerOf(c).scale(1) > 1.3
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  row.key,
                                  style: TextStyle(color: context.khata.grey),
                                ),
                                _SummaryValue(
                                  row.value,
                                  wholeRupees: widget.wholeRupeeRows.contains(
                                    row.key,
                                  ),
                                ),
                              ],
                            )
                          : Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text(
                                    row.key,
                                    style: TextStyle(color: context.khata.grey),
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: _SummaryValue(
                                    row.value,
                                    textAlign: TextAlign.end,
                                    wholeRupees: widget.wholeRupeeRows.contains(
                                      row.key,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
              ],
            ),
          ),
          if (widget.before != null && widget.after != null) ...[
            const SizedBox(height: AppTokens.gap),
            Container(
              padding: const EdgeInsetsDirectional.all(AppTokens.gap),
              decoration: BoxDecoration(
                color: context.khata.info,
                borderRadius: BorderRadius.circular(AppTokens.radius),
              ),
              child: MetricGrid(
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Cash before'),
                      MoneyText(widget.before!, size: 20),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Cash after'),
                      MoneyText(
                        widget.after!,
                        size: 20,
                        color: context.khata.violet,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          if (widget.note != null || widget.noteContent != null) ...[
            const SizedBox(height: 16),
            InfoBanner(widget.note ?? '', content: widget.noteContent),
          ],
        ],
      ),
    ),
  );
}

class SavedReceipt {
  const SavedReceipt(
    this.title,
    this.summary,
    this.rows, {
    this.secondaryLabel,
    this.secondary,
  });
  final String title, summary;
  final Map<String, Object> rows;
  final String? secondaryLabel;
  final WidgetBuilder? secondary;
}

class SavedPage extends StatelessWidget {
  const SavedPage({super.key, required this.receipt});
  final SavedReceipt receipt;
  void home(BuildContext c) => Navigator.popUntil(c, (route) => route.isFirst);
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) home(context);
    },
    child: KhataScaffold(
      title: receipt.title,
      subtitle: receipt.summary,
      tab: true,
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PrimaryButton(
            onPressed: () => home(context),
            child: const Text('Back to Home'),
          ),
          if (receipt.secondary != null) ...[
            const SizedBox(height: AppTokens.innerGap),
            OutlinedButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: receipt.secondary!),
              ),
              child: Text(receipt.secondaryLabel ?? 'View in History'),
            ),
          ],
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: CircleAvatar(
                    radius: 36,
                    backgroundColor: context.khata.greenTint,
                    child: Icon(
                      Icons.check_rounded,
                      color: context.khata.green,
                      size: 44,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                for (final e in receipt.rows.entries)
                  Padding(
                    padding: const EdgeInsetsDirectional.symmetric(
                      vertical: 12,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          e.key,
                          style: TextStyle(color: context.khata.grey),
                        ),
                        const SizedBox(height: 4),
                        _SummaryValue(e.value, size: 20),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
