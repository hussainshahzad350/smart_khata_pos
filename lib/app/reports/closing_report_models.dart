import 'package:flutter/material.dart';

import '../../core/display_dates.dart';
import '../../core/finance.dart';
import '../../data/shop_database.dart';

/// Top-level period selector modes on the Reports screen.
enum ClosingPeriodMode { month, year, quick }

/// Month or Year closing window anchored to Asia/Karachi (UTC+05:00) days.
@immutable
class ClosingPeriod {
  const ClosingPeriod.month(this.year, this.month)
    : isYear = false,
      assert(month >= 1 && month <= 12);

  const ClosingPeriod.year(this.year) : month = 1, isYear = true;

  factory ClosingPeriod.currentMonth([DateTime? nowUtc]) {
    final day = karachiDay(nowUtc ?? DateTime.now().toUtc());
    return ClosingPeriod.month(
      int.parse(day.substring(0, 4)),
      int.parse(day.substring(5, 7)),
    );
  }

  factory ClosingPeriod.currentYear([DateTime? nowUtc]) {
    final day = karachiDay(nowUtc ?? DateTime.now().toUtc());
    return ClosingPeriod.year(int.parse(day.substring(0, 4)));
  }

  final int year;
  final int month;
  final bool isYear;

  static const _shortMonths = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static const _fullMonths = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  DateTimeRange toRange() {
    if (isYear) {
      return DateTimeRange(
        start: DateTime(year, 1, 1),
        end: DateTime(year, 12, 31),
      );
    }
    final lastDay = DateTime(year, month + 1, 0).day;
    return DateTimeRange(
      start: DateTime(year, month, 1),
      end: DateTime(year, month, lastDay),
    );
  }

  String get fromIso {
    if (isYear) return '${year.toString().padLeft(4, '0')}-01-01';
    return '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-01';
  }

  String get toIso {
    if (isYear) return '${year.toString().padLeft(4, '0')}-12-31';
    final lastDay = DateTime(year, month + 1, 0).day;
    return '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${lastDay.toString().padLeft(2, '0')}';
  }

  String get label => isYear ? '$year' : '${_shortMonths[month - 1]} $year';

  String get fullLabel =>
      isYear ? 'Year $year' : '${_fullMonths[month - 1]} $year';

  ClosingPeriod previous() {
    if (isYear) return ClosingPeriod.year(year - 1);
    if (month == 1) return ClosingPeriod.month(year - 1, 12);
    return ClosingPeriod.month(year, month - 1);
  }

  ClosingPeriod next() {
    if (isYear) return ClosingPeriod.year(year + 1);
    if (month == 12) return ClosingPeriod.month(year + 1, 1);
    return ClosingPeriod.month(year, month + 1);
  }

  /// False when already on the current (or a future) Asia/Karachi period.
  bool canGoNext([DateTime? nowUtc]) {
    final current = isYear
        ? ClosingPeriod.currentYear(nowUtc)
        : ClosingPeriod.currentMonth(nowUtc);
    if (year != current.year) return year < current.year;
    if (isYear) return false;
    return month < current.month;
  }

  /// True when the closing period ended strictly before today in Asia/Karachi.
  bool isPastPeriod([DateTime? nowUtc]) {
    final today = karachiDay(nowUtc ?? DateTime.now().toUtc());
    return toIso.compareTo(today) < 0;
  }

  @override
  bool operator ==(Object other) =>
      other is ClosingPeriod &&
      other.year == year &&
      other.month == month &&
      other.isYear == isYear;

  @override
  int get hashCode => Object.hash(year, month, isYear);
}

/// Net sales, informational returns, and cost split for Mobiles or Accessories.
@immutable
class CategorySplitRow {
  const CategorySplitRow({
    required this.salesPaisa,
    required this.returnsPaisa,
    required this.costPaisa,
  });

  const CategorySplitRow.zero()
    : salesPaisa = 0,
      returnsPaisa = 0,
      costPaisa = 0;

  /// Net sales after returns and reversals.
  final int salesPaisa;

  /// Net sale returns (informational only; already deducted from [salesPaisa]).
  final int returnsPaisa;

  /// Net cost of goods sold for this product tracking mode.
  final int costPaisa;

  int get profitPaisa =>
      checkedSigned(BigInt.from(salesPaisa) - BigInt.from(costPaisa));
}

/// Net operating expense total for one `cash_movements.category`.
@immutable
class ExpenseBreakdownRow {
  const ExpenseBreakdownRow({
    required this.category,
    required this.amountPaisa,
  });

  final String category;
  final int amountPaisa;
}

/// Computes profit margin in tenths of a percent using BigInt half-up rounding.
///
/// Returns `null` when [netSalesPaisa] is zero or negative.
int? computeMarginTenths(int profitPaisa, int netSalesPaisa) {
  if (netSalesPaisa <= 0) return null;
  final isNegative = profitPaisa < 0;
  final numerator = BigInt.from(profitPaisa).abs() * BigInt.from(1000);
  final denominator = BigInt.from(netSalesPaisa);
  final tenths =
      ((numerator * BigInt.two + denominator) ~/ (denominator * BigInt.two))
          .toInt();
  return isNegative && tenths != 0 ? -tenths : tenths;
}

/// Formats tenths of a percent (e.g. `142` -> `'14.2%'`).
String formatMarginTenths(int tenths) {
  final sign = tenths < 0 ? '\u2212' : '';
  final mag = tenths.abs();
  final whole = mag ~/ 10;
  final frac = mag % 10;
  return '$sign$whole.$frac%';
}

/// Complete read-only payload for the 4-card Monthly / Yearly Closing Report.
@immutable
class ClosingReportData {
  const ClosingReportData({
    required this.report,
    required this.mobiles,
    required this.accessories,
    required this.costVariancePaisa,
    required this.expensesByCategory,
    required this.ownerStockPaisa,
    required this.cashBalancePaisa,
    required this.stockBalancePaisa,
    required this.receivablesPaisa,
    required this.payablesPaisa,
    required this.shopValuePaisa,
  });

  final LedgerReport report;
  final CategorySplitRow mobiles;
  final CategorySplitRow accessories;

  /// Residual `cogs_paisa` not tied to `SALE` / `SALE_RETURN` lines
  /// (i.e. `PURCHASE_RETURN` or stock-only `INVESTMENT` reversal variances).
  final int costVariancePaisa;

  final List<ExpenseBreakdownRow> expensesByCategory;
  final int ownerStockPaisa;

  // Shop position ("As of today").
  final int cashBalancePaisa;
  final int stockBalancePaisa;
  final int receivablesPaisa;
  final int payablesPaisa;
  final int shopValuePaisa;

  int get netSalesPaisa => report.amounts['sales_paisa']!;

  int get totalReturnsPaisa => checkedSigned(
    BigInt.from(mobiles.returnsPaisa) + BigInt.from(accessories.returnsPaisa),
  );

  int get totalSplitCostPaisa => checkedSigned(
    BigInt.from(mobiles.costPaisa) + BigInt.from(accessories.costPaisa),
  );

  int get totalSplitProfitPaisa => checkedSigned(
    BigInt.from(mobiles.profitPaisa) + BigInt.from(accessories.profitPaisa),
  );

  int get grossProfitPaisa => report.gross;
  int get otherIncomePaisa => report.amounts['other_income_paisa']!;
  int get expensePaisa => report.amounts['expense_paisa']!;
  int get stockLossPaisa => report.amounts['stock_loss_paisa']!;
  int get cashAdjustmentPaisa => report.amounts['cash_adjustment_paisa']!;
  int get netProfitPaisa => report.profit;

  int get ownerInvestedPaisa => report.amounts['investment_paisa']!;
  int get ownerCashInvestedPaisa => checkedSigned(
    BigInt.from(ownerInvestedPaisa) - BigInt.from(ownerStockPaisa),
  );
  int get ownerWithdrewPaisa => report.amounts['withdrawal_paisa']!;

  bool get hasNoActivity => report.amounts.values.every((v) => v == 0);

  int? get marginTenths => computeMarginTenths(netProfitPaisa, netSalesPaisa);

  String? get marginLabel {
    final tenths = marginTenths;
    return tenths == null ? null : formatMarginTenths(tenths);
  }
}
