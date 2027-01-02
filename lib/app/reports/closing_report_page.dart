import 'package:flutter/material.dart';

import '../../core/display_dates.dart';
import '../../data/shop_database.dart';
import '../../l10n/redesign_strings.dart';
import '../design.dart';
import '../redesign_widgets.dart' show LoadingSkeleton;
import 'closing_report_cards.dart';
import 'closing_report_models.dart';
import 'closing_report_queries.dart';

/// Dedicated Monthly / Yearly Closing Report screen pushed from the Reports Hub.
class ClosingReportPage extends StatefulWidget {
  const ClosingReportPage({
    super.key,
    required this.db,
    required this.onOpenHistory,
  });

  final ShopDatabase db;
  final ValueChanged<DateTimeRange?> onOpenHistory;

  @override
  State<ClosingReportPage> createState() => _ClosingReportPageState();
}

enum _PillOption { month, year, today, sevenDays, thirtyDays, custom }

class _ClosingReportPageState extends State<ClosingReportPage> {
  _PillOption _selected = _PillOption.month;
  late ClosingPeriod _closingPeriod;
  DateTimeRange? _range;
  late Future<ClosingReportData> _future;

  @override
  void initState() {
    super.initState();
    _closingPeriod = ClosingPeriod.currentMonth();
    _range = _closingPeriod.toRange();
    _future = _load();
  }

  String _day(DateTime d) => d.toIso8601String().substring(0, 10);

  DateTime _karachiToday() {
    final now = DateTime.now().toUtc().add(const Duration(hours: 5));
    return DateTime(now.year, now.month, now.day);
  }

  Future<ClosingReportData> _load() {
    final from = _range == null ? null : _day(_range!.start);
    final to = _range == null ? null : _day(_range!.end);
    return ClosingReportQueries(widget.db).load(from: from, to: to);
  }

  void _refresh() => setState(() {
    _future = _load();
  });

  Future<void> _selectPill(_PillOption option) async {
    if (option == _PillOption.custom) {
      final picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2000),
        lastDate: DateTime(2100),
        initialDateRange: _range,
      );
      if (picked == null || !mounted) return;
      _range = picked;
      _selected = option;
      _refresh();
      return;
    }

    if (option == _PillOption.month) {
      final current = ClosingPeriod.currentMonth();
      _closingPeriod = _closingPeriod.year < current.year
          ? ClosingPeriod.month(_closingPeriod.year, 12)
          : current;
      _range = _closingPeriod.toRange();
    } else if (option == _PillOption.year) {
      _closingPeriod = ClosingPeriod.year(_closingPeriod.year);
      _range = _closingPeriod.toRange();
    } else {
      final end = _karachiToday();
      _range = switch (option) {
        _PillOption.today => DateTimeRange(start: end, end: end),
        _PillOption.sevenDays => DateTimeRange(
          start: end.subtract(const Duration(days: 6)),
          end: end,
        ),
        _PillOption.thirtyDays => DateTimeRange(
          start: end.subtract(const Duration(days: 29)),
          end: end,
        ),
        _ => _range,
      };
    }

    _selected = option;
    _refresh();
  }

  void _stepPeriod(int delta) {
    if (delta < 0) {
      _closingPeriod = _closingPeriod.previous();
    } else if (_closingPeriod.canGoNext()) {
      _closingPeriod = _closingPeriod.next();
    } else {
      return;
    }
    _range = _closingPeriod.toRange();
    _refresh();
  }

  bool get _isStepperVisible =>
      _selected == _PillOption.month || _selected == _PillOption.year;

  String get _periodLabel {
    if (_isStepperVisible) return _closingPeriod.fullLabel;
    return switch (_selected) {
      _PillOption.today => 'Today',
      _PillOption.sevenDays => 'Last 7 days',
      _PillOption.thirtyDays => 'Last 30 days',
      _PillOption.custom when _range != null =>
        _day(_range!.start) == _day(_range!.end)
            ? readableDate(_day(_range!.start))
            : '${readableDate(_day(_range!.start))} \u2013 ${readableDate(_day(_range!.end))}',
      _ => 'Custom',
    };
  }

  String get _shortPeriodLabel {
    if (_isStepperVisible) return _closingPeriod.label;
    return switch (_selected) {
      _PillOption.today => 'today',
      _PillOption.sevenDays => '7-day',
      _PillOption.thirtyDays => '30-day',
      _ => 'selected',
    };
  }

  bool get _isPastPeriod {
    if (_isStepperVisible) return _closingPeriod.isPastPeriod();
    if (_range == null) return false;
    return _day(_range!.end).compareTo(karachiDay(DateTime.now().toUtc())) < 0;
  }

  String _pillText(_PillOption option) => switch (option) {
    _PillOption.month => 'Month',
    _PillOption.year => 'Year',
    _PillOption.today => 'Today',
    _PillOption.sevenDays => '7 days',
    _PillOption.thirtyDays => '30 days',
    _PillOption.custom when _selected == _PillOption.custom && _range != null =>
      _day(_range!.start) == _day(_range!.end)
          ? readableDate(_day(_range!.start))
          : '${readableDate(_day(_range!.start))} \u2013 ${readableDate(_day(_range!.end))}',
    _PillOption.custom => 'Custom',
  };

  Widget _buildPillRow(BuildContext context) => HorizontalEdgeFade(
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsetsDirectional.only(end: 24),
      child: Row(
        children: [
          for (final option in _PillOption.values)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: Builder(
                builder: (chipContext) => ChoiceChip(
                  avatar: option == _PillOption.custom
                      ? const Icon(Icons.calendar_today_outlined, size: 16)
                      : null,
                  tooltip: option == _PillOption.custom ? R.dateRange : null,
                  label: Text(_pillText(option)),
                  labelPadding: const EdgeInsetsDirectional.symmetric(
                    horizontal: 6,
                  ),
                  visualDensity: VisualDensity.compact,
                  selected: _selected == option,
                  onSelected: (_) {
                    _selectPill(option);
                    Scrollable.ensureVisible(
                      chipContext,
                      alignment: 0.5,
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOut,
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _buildStepper(BuildContext context) {
    final palette = context.khata;
    final canGoNext = _closingPeriod.canGoNext();
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: palette.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Previous period',
              constraints: const BoxConstraints(
                minWidth: AppTokens.touch,
                minHeight: AppTokens.touch,
              ),
              icon: const Icon(Icons.navigate_before),
              onPressed: () => _stepPeriod(-1),
            ),
            Flexible(
              child: Padding(
                padding: const EdgeInsetsDirectional.symmetric(horizontal: 6),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _closingPeriod.label,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    softWrap: false,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: AppTokens.weightMedium,
                    ),
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Next period',
              constraints: const BoxConstraints(
                minWidth: AppTokens.touch,
                minHeight: AppTokens.touch,
              ),
              icon: const Icon(Icons.navigate_next),
              onPressed: canGoNext ? () => _stepPeriod(1) : null,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => KhataScaffold(
    title: 'Closing report',
    body: FutureBuilder<ClosingReportData>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return EmptyMessage(
            title: 'Could not load records',
            message: 'Your records are unchanged.',
            action: TextButton(onPressed: _refresh, child: const Text('Retry')),
          );
        }
        if (!snapshot.hasData) {
          return const LoadingSkeleton();
        }
        final data = snapshot.data!;
        final activeLabel = _periodLabel;
        final isPast = _isPastPeriod;

        return ListView(
          padding: const EdgeInsetsDirectional.all(AppTokens.gap),
          children: [
            _buildPillRow(context),
            if (_isStepperVisible) ...[
              const SizedBox(height: AppTokens.innerGap),
              _buildStepper(context),
            ],
            const SizedBox(height: AppTokens.gap),
            ClosingHeroCard(data: data, periodLabel: activeLabel),
            const SizedBox(height: AppTokens.sectionGap),
            if (data.hasNoActivity)
              const Padding(
                padding: EdgeInsetsDirectional.only(
                  bottom: AppTokens.sectionGap,
                ),
                child: Text('No activity in this date range.'),
              ),
            ClosingSalesSplitCard(data: data),
            const SizedBox(height: AppTokens.sectionGap),
            ClosingAdjustmentsCard(data: data),
            const SizedBox(height: AppTokens.sectionGap),
            ClosingShopPositionCard(
              data: data,
              isPastPeriod: isPast,
              periodLabel: activeLabel,
            ),
            const SizedBox(height: AppTokens.sectionGap),
            SectionCard(
              padding: EdgeInsetsDirectional.zero,
              child: ActionRow(
                icon: Icons.history,
                title: 'View $_shortPeriodLabel transactions',
                onTap: () => widget.onOpenHistory(_range),
              ),
            ),
          ],
        );
      },
    ),
  );
}
