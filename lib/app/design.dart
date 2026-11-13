import '../core/display_dates.dart';
import 'package:flutter/material.dart';
import 'ledger_events.dart';
import 'design/tokens.dart';
import 'design/components/cards.dart';
import 'design/components/buttons.dart';
import 'design/components/money.dart';
export 'glossary.dart';
export 'design/tokens.dart';
export 'design/theme.dart';
export 'design/components/cards.dart';
export 'design/components/buttons.dart';
export 'design/components/money.dart';
export 'design/components/chips_rows.dart';

/// Plain 56 dp chrome at normal text size; grows only when a title needs reflow.
class KhataScaffold extends StatelessWidget {
  const KhataScaffold({
    super.key,
    required this.title,
    required this.body,
    this.subtitle,
    this.tab = false,
    this.navigation,
    this.actions,
    this.headerTabs,
    this.footer,
    this.fab,
  });
  final String title;
  final String? subtitle;
  final Widget body;
  final bool tab;
  final Widget? navigation, headerTabs, footer, fab;
  final List<Widget>? actions;
  @override
  Widget build(BuildContext context) {
    final width =
        MediaQuery.sizeOf(context).width -
        (tab ? 32 : 88) -
        (actions?.length ?? 0) * AppTokens.touch;
    final painter = TextPainter(
      text: TextSpan(
        text: title,
        style:
            Theme.of(context).appBarTheme.titleTextStyle ??
            const TextStyle(fontSize: AppTokens.title),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 3,
    )..layout(maxWidth: width.clamp(80.0, double.infinity));
    final toolbarHeight = (painter.height + AppTokens.gap).clamp(
      AppTokens.appBar,
      double.infinity,
    );
    painter.dispose();
    return Scaffold(
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        key: const ValueKey('khata-appbar'),
        title: Text(title, maxLines: 3),
        toolbarHeight: toolbarHeight,
        titleSpacing: AppTokens.gap,
        automaticallyImplyLeading: !tab,
        actions: actions,
        shape: Border(bottom: BorderSide(color: context.khata.divider)),
      ),
      bottomNavigationBar:
          navigation ??
          (footer is StickySummaryBar
              ? footer
              : footer == null
              ? null
              : SafeArea(
                  top: false,
                  child: Container(
                    color: context.khata.surface,
                    padding: const EdgeInsets.all(AppTokens.gap),
                    child: footer,
                  ),
                )),
      floatingActionButton: fab,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (subtitle != null && subtitle!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppTokens.gap,
                AppTokens.innerGap,
                AppTokens.gap,
                AppTokens.innerGap,
              ),
              child: Text(
                subtitle!,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          if (headerTabs != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppTokens.gap),
              child: headerTabs!,
            ),
          Expanded(child: body),
        ],
      ),
    );
  }
}

class KhataHeaderTabs extends StatelessWidget {
  const KhataHeaderTabs({
    super.key,
    required this.labels,
    required this.selected,
    required this.onChanged,
  });
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) {
    final buttons = [
      for (var i = 0; i < labels.length; i++)
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: selected == i
                ? context.khata.violet
                : context.khata.grey,
            backgroundColor: selected == i
                ? context.khata.info
                : Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTokens.radius),
            ),
          ),
          onPressed: () => onChanged(i),
          child: Text(labels[i], textAlign: TextAlign.center, softWrap: false),
        ),
    ];
    if (MediaQuery.textScalerOf(context).scale(1) > 1.3 && labels.length > 2) {
      return Wrap(spacing: 8, runSpacing: 4, children: buttons);
    }
    return Row(
      children: [for (final button in buttons) Expanded(child: button)],
    );
  }
}

/// Summary values retain integer paisa until their display widget formats them.
class _SummaryValue extends StatelessWidget {
  const _SummaryValue(
    this.value, {
    this.size = AppTokens.body,
    this.textAlign = TextAlign.start,
  });
  final Object value;
  final double size;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) => value is int
      ? AmountText(value as int, size: size, textAlign: textAlign)
      : Text(
          value.toString(),
          textAlign: textAlign,
          style: TextStyle(
            fontSize: size,
            fontWeight: size == 20 ? FontWeight.w700 : FontWeight.w600,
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
        AmountText(amount, signed: true),
        const SizedBox(height: 4),
        Text(
          'For the selected dates and filters. Includes opening cash when shown.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

/// The shared review footer, ready for the Phase B purchase/sale screen migration.
class StickySummaryBar extends StatelessWidget {
  const StickySummaryBar({
    super.key,
    required this.total,
    required this.onReview,
    this.label = 'Total',
    this.reviewLabel = 'Review',
    this.helper,
  });
  final int total;
  final VoidCallback? onReview;
  final String label, reviewLabel;
  final String? helper;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.khata.surface,
      border: Border(top: BorderSide(color: context.khata.border)),
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.gap),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LayoutBuilder(
              builder: (context, b) {
                final summary = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: Theme.of(context).textTheme.bodySmall),
                    AmountText(total, size: AppTokens.heroAmount),
                  ],
                );
                final button = PrimaryButton(
                  onPressed: onReview,
                  child: Text(reviewLabel),
                );
                return MediaQuery.textScalerOf(context).scale(1) > 1.3
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          summary,
                          const SizedBox(height: AppTokens.innerGap),
                          button,
                        ],
                      )
                    : Row(
                        children: [
                          Expanded(child: summary),
                          const SizedBox(width: AppTokens.gap),
                          button,
                        ],
                      );
              },
            ),
            if (helper != null) ...[
              const SizedBox(height: AppTokens.innerGap),
              Text(helper!, style: Theme.of(context).textTheme.bodySmall),
            ],
          ],
        ),
      ),
    ),
  );
}

class InfoBanner extends StatelessWidget {
  const InfoBanner(
    this.message, {
    super.key,
    this.warning = false,
    this.error = false,
    this.content,
  });
  final String message;
  final Widget? content;
  final bool warning, error;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: error
          ? context.khata.errorTint
          : warning
          ? context.khata.amberTint
          : context.khata.info,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          error || warning ? Icons.warning_amber_rounded : Icons.info_outline,
          color: error
              ? context.khata.error
              : warning
              ? context.khata.amber
              : context.khata.violet,
        ),
        const SizedBox(width: 12),
        Expanded(child: content ?? Text(message)),
      ],
    ),
  );
}

class EmptyMessage extends StatelessWidget {
  const EmptyMessage({
    super.key,
    required this.title,
    required this.message,
    this.icon = Icons.search,
    this.action,
  });
  final String title, message;
  final IconData icon;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
    child: Column(
      children: [
        CircleAvatar(
          radius: 55,
          backgroundColor: context.khata.info,
          child: CircleAvatar(
            radius: 38,
            backgroundColor: context.khata.surface,
            child: Icon(icon, size: 40),
          ),
        ),
        const SizedBox(height: 24),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(color: context.khata.grey),
        ),
        ?action,
      ],
    ),
  );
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
    required this.before,
    required this.after,
    required this.onConfirm,
    this.note,
    this.noteContent,
    this.confirmLabel = 'Confirm',
    this.destructive = false,
  });
  final String title, amountLabel, confirmLabel;
  final int amount, before, after;
  final Map<String, Object> rows;
  final String? note;
  final Widget? noteContent;
  final bool destructive;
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
        setState(
          () => error =
              'Not saved. ${e.toString().replaceFirst('Bad state: ', '')} Your details are still here.',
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
                      backgroundColor: KhataTokens.error,
                      foregroundColor: Colors.white,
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
                    padding: const EdgeInsets.symmetric(vertical: 10),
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
                                _SummaryValue(row.value),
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
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: context.khata.info,
              borderRadius: BorderRadius.circular(14),
            ),
            child: MetricGrid(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Cash before'),
                    MoneyText(widget.before, size: 20),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Cash after'),
                    MoneyText(
                      widget.after,
                      size: 20,
                      color: context.khata.violet,
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (widget.note != null || widget.noteContent != null) ...[
            const SizedBox(height: 16),
            InfoBanner(widget.note ?? '', content: widget.noteContent),
          ],
          if (error != null) ...[
            const SizedBox(height: 16),
            InfoBanner(error!, error: true),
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
        children: [
          SizedBox(
            width: double.infinity,
            child: PrimaryButton(
              onPressed: () => home(context),
              child: const Text('Back to Home'),
            ),
          ),
          if (receipt.secondary != null)
            OutlinedButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: receipt.secondary!),
              ),
              child: Text(receipt.secondaryLabel ?? 'View in History'),
            ),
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
                    padding: const EdgeInsets.symmetric(vertical: 12),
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
