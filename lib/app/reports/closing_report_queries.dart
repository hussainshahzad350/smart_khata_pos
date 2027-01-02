import 'package:drift/drift.dart' show Variable;

import '../../core/finance.dart';
import '../../data/shop_database.dart';
import 'closing_report_models.dart';

/// Read-only queries for the Monthly / Yearly Closing Report.
///
/// Kept outside protected `lib/data/**` following the `RedesignQueries` pattern.
class ClosingReportQueries {
  const ClosingReportQueries(this.db);

  final ShopDatabase db;

  /// Loads exact integer-paisa closing metrics for the inclusive Asia/Karachi
  /// day range `[from, to]` (or all dates when `null`).
  Future<ClosingReportData> load({String? from, String? to}) async {
    final report = await db.report(from: from, to: to);

    // Split SALE and SALE_RETURN (including their REVERSALs) by product
    // tracking_mode ('IMEI' = Mobiles, 'QUANTITY' = Accessories).
    // Do NOT filter by p.active = 1 so archived products remain attributed.
    final splitRows = await db
        .customSelect(
          'SELECT '
          '  p.tracking_mode AS tracking_mode, '
          '  COALESCE(SUM('
          '    CASE '
          "      WHEN COALESCE(orig.type, t.type) = 'SALE' THEN "
          "        CASE WHEN t.type = 'REVERSAL' THEN -l.revenue_paisa ELSE l.revenue_paisa END "
          "      WHEN COALESCE(orig.type, t.type) = 'SALE_RETURN' THEN "
          "        CASE WHEN t.type = 'REVERSAL' THEN l.revenue_paisa ELSE -l.revenue_paisa END "
          '      ELSE 0 '
          '    END'
          '  ), 0) AS sales_paisa, '
          '  COALESCE(SUM('
          '    CASE '
          "      WHEN COALESCE(orig.type, t.type) = 'SALE_RETURN' THEN "
          "        CASE WHEN t.type = 'REVERSAL' THEN -l.revenue_paisa ELSE l.revenue_paisa END "
          '      ELSE 0 '
          '    END'
          '  ), 0) AS returns_paisa, '
          '  COALESCE(SUM('
          '    CASE '
          "      WHEN COALESCE(orig.type, t.type) = 'SALE' THEN "
          "        CASE WHEN t.type = 'REVERSAL' THEN -l.cost_paisa ELSE l.cost_paisa END "
          "      WHEN COALESCE(orig.type, t.type) = 'SALE_RETURN' THEN "
          "        CASE WHEN t.type = 'REVERSAL' THEN l.cost_paisa ELSE -l.cost_paisa END "
          '      ELSE 0 '
          '    END'
          '  ), 0) AS cost_paisa '
          'FROM transactions t '
          'LEFT JOIN transactions orig ON orig.id = t.reverses_id '
          'JOIN transaction_lines l ON l.transaction_id = COALESCE(t.reverses_id, t.id) '
          'JOIN products p ON p.id = l.product_id '
          "WHERE COALESCE(orig.type, t.type) IN ('SALE', 'SALE_RETURN') "
          '  AND (? IS NULL OR t.local_day >= ?) '
          '  AND (? IS NULL OR t.local_day <= ?) '
          'GROUP BY p.tracking_mode',
          variables: [
            Variable<String>(from),
            Variable<String>(from),
            Variable<String>(to),
            Variable<String>(to),
          ],
        )
        .get();

    var mobiles = const CategorySplitRow.zero();
    var accessories = const CategorySplitRow.zero();
    for (final row in splitRows) {
      final mode = row.read<String>('tracking_mode');
      final split = CategorySplitRow(
        salesPaisa: row.read<int>('sales_paisa'),
        returnsPaisa: row.read<int>('returns_paisa'),
        costPaisa: row.read<int>('cost_paisa'),
      );
      if (mode == 'IMEI') {
        mobiles = split;
      } else {
        accessories = split;
      }
    }

    // Residual cogs_paisa from PURCHASE_RETURN or stock-only INVESTMENT reversals.
    final costVariancePaisa = checkedSigned(
      BigInt.from(report.amounts['cogs_paisa']!) -
          BigInt.from(mobiles.costPaisa) -
          BigInt.from(accessories.costPaisa),
    );

    // Filter strictly by t.expense_paisa != 0 so WITHDRAWAL rows (which also
    // store category = 'Owner') are excluded while legacy 'Owner' expenses
    // and expense reversals are included accurately.
    final expenseRows = await db
        .customSelect(
          'SELECT m.category AS category, '
          '  SUM(-m.signed_amount_paisa) AS amount_paisa '
          'FROM cash_movements m '
          'JOIN transactions t ON t.id = m.transaction_id '
          'WHERE t.expense_paisa != 0 '
          '  AND (? IS NULL OR t.local_day >= ?) '
          '  AND (? IS NULL OR t.local_day <= ?) '
          'GROUP BY m.category '
          'HAVING SUM(-m.signed_amount_paisa) != 0 '
          'ORDER BY amount_paisa DESC, m.category ASC',
          variables: [
            Variable<String>(from),
            Variable<String>(from),
            Variable<String>(to),
            Variable<String>(to),
          ],
        )
        .get();

    final expensesByCategory = [
      for (final row in expenseRows)
        ExpenseBreakdownRow(
          category: row.read<String>('category'),
          amountPaisa: row.read<int>('amount_paisa'),
        ),
    ];

    final ownerStockPaisa = await db.contributedStock(from: from, to: to);
    final cashBalancePaisa = await db.cash();
    final stockBalancePaisa = await db.stock();
    final overview = await db.accountsOverview(includeArchived: true);
    final shopValuePaisa = checkedSigned(
      BigInt.from(cashBalancePaisa) +
          BigInt.from(stockBalancePaisa) +
          BigInt.from(overview.totalReceivablesPaisa) -
          BigInt.from(overview.totalPayablesPaisa),
    );

    return ClosingReportData(
      report: report,
      mobiles: mobiles,
      accessories: accessories,
      costVariancePaisa: costVariancePaisa,
      expensesByCategory: expensesByCategory,
      ownerStockPaisa: ownerStockPaisa,
      cashBalancePaisa: cashBalancePaisa,
      stockBalancePaisa: stockBalancePaisa,
      receivablesPaisa: overview.totalReceivablesPaisa,
      payablesPaisa: overview.totalPayablesPaisa,
      shopValuePaisa: shopValuePaisa,
    );
  }
}
