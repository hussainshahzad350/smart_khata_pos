import 'package:flutter/material.dart';

import '../../core/finance.dart';
import '../design.dart';
import 'closing_report_models.dart';

/// Compact label + tabular amount row with optional `currency` (empty string
/// omits repeated `PKR` inside cards that declare `PKR` once in the header).
class _PlainMoneyRow extends StatelessWidget {
  const _PlainMoneyRow({
    required this.label,
    required this.amount,
    this.size = AppTokens.listAmount,
    this.signed = false,
    this.color,
    this.labelStyle,
    this.numberStyle,
  });

  final String label;
  final int amount;
  final double size;
  final bool signed;
  final Color? color;
  final TextStyle? labelStyle;
  final TextStyle? numberStyle;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final value = AmountText(
        amount,
        size: size,
        currency: '',
        signed: signed,
        color: color,
        numberStyle: numberStyle,
        wholeRupees: true,
        textAlign: TextAlign.end,
      );
      final labelWidget = Text(label, style: labelStyle);
      return Padding(
        padding: const EdgeInsetsDirectional.symmetric(vertical: 4),
        child:
            MediaQuery.textScalerOf(context).scale(1) > 1.3 ||
                bounds.maxWidth < 280
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [labelWidget, value],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: labelWidget),
                  const SizedBox(width: AppTokens.innerGap),
                  Expanded(flex: 2, child: value),
                ],
              ),
      );
    },
  );
}

/// Subtle top-right `PKR` unit header used on Cards 2 & 3.
class _CardUnitHeader extends StatelessWidget {
  const _CardUnitHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: AppTokens.innerGap,
    runSpacing: 2,
    children: [
      Text(title, style: Theme.of(context).textTheme.titleMedium),
      Text(
        'PKR',
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: context.khata.grey),
      ),
    ],
  );
}

/// Card 1: Hero Net Profit with integer-rounded Margin % pill.
class ClosingHeroCard extends StatelessWidget {
  const ClosingHeroCard({
    super.key,
    required this.data,
    required this.periodLabel,
  });

  final ClosingReportData data;
  final String periodLabel;

  @override
  Widget build(BuildContext context) {
    final palette = context.khata;
    final margin = data.marginLabel;
    final isNegative = data.netProfitPaisa < 0;

    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppTokens.innerGap,
            runSpacing: 4,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Net profit',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(
                    periodLabel,
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: palette.grey),
                  ),
                ],
              ),
              if (margin != null)
                Container(
                  padding: const EdgeInsetsDirectional.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: isNegative ? palette.errorTint : palette.info,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$margin margin',
                    softWrap: false,
                    style: TextStyle(
                      fontSize: AppTokens.caption,
                      fontWeight: AppTokens.weightMedium,
                      color: isNegative ? palette.error : palette.violet,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppTokens.innerGap),
          AmountText(
            data.netProfitPaisa,
            size: AppTokens.heroAmount,
            textAlign: TextAlign.start,
            wholeRupees: true,
            color: isNegative ? palette.error : palette.ink,
          ),
        ],
      ),
    );
  }
}

/// Card 2: Sales & profit mini-table (`Mobiles | Access. | Total`).
///
/// Omits repeated `PKR` prefixes inside table cells and shows `Returns` only
/// as an informational caption so net sales are never double-subtracted.
class ClosingSalesSplitCard extends StatelessWidget {
  const ClosingSalesSplitCard({super.key, required this.data});

  final ClosingReportData data;

  Widget _headerCell(BuildContext context, String text) => Text(
    text,
    textAlign: TextAlign.end,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: Theme.of(context).textTheme.bodySmall?.copyWith(
      color: context.khata.grey,
      fontWeight: AppTokens.weightMedium,
    ),
  );

  Widget _amountCell(
    int paisa, {
    bool bold = false,
    bool negate = false,
    bool signed = false,
  }) {
    final value = negate ? -paisa : paisa;
    return AmountText(
      value,
      currency: '',
      wholeRupees: true,
      signed: signed,
      size: AppTokens.body,
      numberStyle: TextStyle(
        fontSize: AppTokens.body,
        fontWeight: bold ? AppTokens.weightBold : AppTokens.weightRegular,
      ),
    );
  }

  Widget _tableRow(
    BuildContext context, {
    required String label,
    required int mobiles,
    required int accessories,
    required int total,
    bool bold = false,
    bool negate = false,
    bool signed = false,
  }) {
    final labelStyle = Theme.of(context).textTheme.bodyMedium?.copyWith(
      fontWeight: bold ? AppTokens.weightBold : AppTokens.weightRegular,
    );
    return Padding(
      padding: const EdgeInsetsDirectional.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(label, maxLines: 1, style: labelStyle),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: _amountCell(
              mobiles,
              bold: bold,
              negate: negate,
              signed: signed,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: _amountCell(
              accessories,
              bold: bold,
              negate: negate,
              signed: signed,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: _amountCell(
              total,
              bold: bold,
              negate: negate,
              signed: signed,
            ),
          ),
        ],
      ),
    );
  }

  Widget _stackedSection(
    BuildContext context, {
    required String title,
    required CategorySplitRow row,
  }) {
    final palette = context.khata;
    return Padding(
      padding: const EdgeInsetsDirectional.only(top: AppTokens.innerGap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              fontWeight: AppTokens.weightBold,
              color: palette.ink,
            ),
          ),
          _PlainMoneyRow(
            label: 'Sales',
            amount: row.salesPaisa,
            size: AppTokens.body,
          ),
          _PlainMoneyRow(
            label: 'Cost',
            amount: -row.costPaisa,
            signed: true,
            size: AppTokens.body,
          ),
          _PlainMoneyRow(
            label: 'Gross profit',
            amount: row.profitPaisa,
            signed: true,
            size: AppTokens.body,
            labelStyle: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(fontWeight: AppTokens.weightBold),
            numberStyle: const TextStyle(
              fontSize: AppTokens.body,
              fontWeight: AppTokens.weightBold,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.khata;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final returnsCaption = data.totalReturnsPaisa != 0
        ? 'Net of ${money(roundedRupees(data.totalReturnsPaisa))} returns'
        : null;

    return SectionCard(
      child: LayoutBuilder(
        builder: (context, bounds) {
          final useStacked = scale >= 1.6 || bounds.maxWidth < 290;
          final accessoriesHeader = bounds.maxWidth >= 380
              ? 'Accessories'
              : 'Access.';
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _CardUnitHeader(title: 'Sales & profit'),
              if (returnsCaption != null) ...[
                const SizedBox(height: 2),
                Text(
                  returnsCaption,
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: palette.grey),
                ),
              ],
              const SizedBox(height: AppTokens.innerGap),
              if (useStacked) ...[
                _stackedSection(context, title: 'Mobiles', row: data.mobiles),
                const Divider(height: AppTokens.gap),
                _stackedSection(
                  context,
                  title: 'Accessories',
                  row: data.accessories,
                ),
                const Divider(height: AppTokens.gap),
                _stackedSection(
                  context,
                  title: 'Total',
                  row: CategorySplitRow(
                    salesPaisa: data.netSalesPaisa,
                    returnsPaisa: data.totalReturnsPaisa,
                    costPaisa: data.totalSplitCostPaisa,
                  ),
                ),
              ] else ...[
                Row(
                  children: [
                    const Expanded(flex: 3, child: SizedBox.shrink()),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerEnd,
                        child: _headerCell(context, 'Mobiles'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerEnd,
                        child: _headerCell(context, accessoriesHeader),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerEnd,
                        child: _headerCell(context, 'Total'),
                      ),
                    ),
                  ],
                ),
                const Divider(height: AppTokens.gap),
                _tableRow(
                  context,
                  label: 'Sales',
                  mobiles: data.mobiles.salesPaisa,
                  accessories: data.accessories.salesPaisa,
                  total: data.netSalesPaisa,
                ),
                _tableRow(
                  context,
                  label: 'Cost',
                  mobiles: data.mobiles.costPaisa,
                  accessories: data.accessories.costPaisa,
                  total: data.totalSplitCostPaisa,
                  negate: true,
                  signed: true,
                ),
                const Divider(height: AppTokens.gap),
                _tableRow(
                  context,
                  label: 'Gross profit',
                  mobiles: data.mobiles.profitPaisa,
                  accessories: data.accessories.profitPaisa,
                  total: data.totalSplitProfitPaisa,
                  bold: true,
                  signed: true,
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// Card 3: Profit breakdown reconciling to bold Net profit with no repeating `PKR`.
class ClosingAdjustmentsCard extends StatefulWidget {
  const ClosingAdjustmentsCard({super.key, required this.data});

  final ClosingReportData data;

  @override
  State<ClosingAdjustmentsCard> createState() => _ClosingAdjustmentsCardState();
}

class _ClosingAdjustmentsCardState extends State<ClosingAdjustmentsCard> {
  bool _expensesExpanded = false;

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final palette = context.khata;
    final hasExpenseBreakdown = data.expensesByCategory.isNotEmpty;

    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _CardUnitHeader(title: 'Profit breakdown'),
          const SizedBox(height: AppTokens.innerGap),
          _PlainMoneyRow(
            label: 'Gross profit',
            amount: data.totalSplitProfitPaisa,
            signed: true,
          ),
          if (data.otherIncomePaisa != 0)
            _PlainMoneyRow(
              label: 'Add: Other income',
              amount: data.otherIncomePaisa,
              signed: true,
            ),
          Semantics(
            button: hasExpenseBreakdown,
            expanded: hasExpenseBreakdown ? _expensesExpanded : null,
            child: InkWell(
              onTap: hasExpenseBreakdown
                  ? () => setState(() => _expensesExpanded = !_expensesExpanded)
                  : null,
              borderRadius: BorderRadius.circular(8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: AppTokens.touch),
                child: Padding(
                  padding: const EdgeInsetsDirectional.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: _PlainMoneyRow(
                          label: 'Less: Expenses',
                          amount: -data.expensePaisa,
                          signed: true,
                        ),
                      ),
                      if (hasExpenseBreakdown) ...[
                        const SizedBox(width: 4),
                        Icon(
                          _expensesExpanded
                              ? Icons.expand_less
                              : Icons.expand_more,
                          size: 20,
                          color: palette.grey,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (_expensesExpanded && hasExpenseBreakdown)
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: 16,
                end: 24,
                bottom: 4,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final row in data.expensesByCategory)
                    _PlainMoneyRow(
                      label: row.category,
                      amount: -row.amountPaisa,
                      signed: true,
                      size: AppTokens.caption,
                      color: palette.grey,
                    ),
                ],
              ),
            ),
          if (data.stockLossPaisa != 0)
            _PlainMoneyRow(
              label: 'Less: Stock loss',
              amount: -data.stockLossPaisa,
              signed: true,
            ),
          if (data.costVariancePaisa != 0)
            _PlainMoneyRow(
              label: 'Cost adjustments',
              amount: -data.costVariancePaisa,
              signed: true,
            ),
          if (data.cashAdjustmentPaisa != 0)
            _PlainMoneyRow(
              label: 'Cash difference',
              amount: data.cashAdjustmentPaisa,
              signed: true,
            ),
          const Divider(height: AppTokens.sectionGap),
          _PlainMoneyRow(
            label: 'Net profit',
            amount: data.netProfitPaisa,
            signed: true,
            color: data.netProfitPaisa < 0 ? palette.error : palette.ink,
            labelStyle: Theme.of(
              context,
            ).textTheme.bodyLarge?.copyWith(fontWeight: AppTokens.weightBold),
            numberStyle: const TextStyle(
              fontSize: AppTokens.listAmount,
              fontWeight: AppTokens.weightBold,
            ),
          ),
        ],
      ),
    );
  }
}

/// Card 4: Shop Position ("As of today") + Period Owner Flow footer.
///
/// Shows `PKR` only on the bold headline total; sub-rows omit repeating `PKR`.
class ClosingShopPositionCard extends StatelessWidget {
  const ClosingShopPositionCard({
    super.key,
    required this.data,
    required this.isPastPeriod,
    required this.periodLabel,
  });

  final ClosingReportData data;
  final bool isPastPeriod;
  final String periodLabel;

  @override
  Widget build(BuildContext context) {
    final palette = context.khata;
    final hasOwnerFlow =
        data.ownerInvestedPaisa != 0 || data.ownerWithdrewPaisa != 0;

    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppTokens.innerGap,
            runSpacing: 4,
            children: [
              Text(
                'Shop position',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Container(
                padding: const EdgeInsetsDirectional.symmetric(
                  horizontal: 8,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: isPastPeriod ? palette.info : palette.surface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: palette.border),
                ),
                child: Text(
                  'As of today',
                  softWrap: false,
                  style: TextStyle(
                    fontSize: AppTokens.caption,
                    fontWeight: AppTokens.weightMedium,
                    color: isPastPeriod ? palette.violet : palette.grey,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.innerGap),
          AmountText(
            data.shopValuePaisa,
            textAlign: TextAlign.start,
            wholeRupees: true,
            numberStyle: const TextStyle(
              fontSize: AppTokens.heroAmount,
              fontWeight: AppTokens.weightBold,
            ),
          ),
          const SizedBox(height: AppTokens.innerGap),
          const Divider(height: AppTokens.gap),
          _PlainMoneyRow(label: 'Cash', amount: data.cashBalancePaisa),
          _PlainMoneyRow(
            label: 'Stock at cost',
            amount: data.stockBalancePaisa,
          ),
          if (data.receivablesPaisa != 0)
            _PlainMoneyRow(
              label: 'To get',
              amount: data.receivablesPaisa,
              signed: true,
            ),
          if (data.payablesPaisa != 0)
            _PlainMoneyRow(
              label: 'To give',
              amount: -data.payablesPaisa,
              signed: true,
            ),
          if (hasOwnerFlow) ...[
            const Divider(height: AppTokens.sectionGap),
            Text(
              'Owner flow \u00b7 $periodLabel',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: palette.grey),
            ),
            const SizedBox(height: 4),
            if (data.ownerInvestedPaisa != 0) ...[
              _PlainMoneyRow(
                label: 'Owner invested',
                amount: data.ownerInvestedPaisa,
                signed: true,
              ),
              if (data.ownerStockPaisa != 0 && data.ownerCashInvestedPaisa != 0)
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    start: 16,
                    bottom: 4,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _PlainMoneyRow(
                        label: 'Cash added',
                        amount: data.ownerCashInvestedPaisa,
                        signed: true,
                        size: AppTokens.caption,
                        color: palette.grey,
                      ),
                      _PlainMoneyRow(
                        label: 'Existing stock added',
                        amount: data.ownerStockPaisa,
                        signed: true,
                        size: AppTokens.caption,
                        color: palette.grey,
                      ),
                    ],
                  ),
                ),
            ],
            if (data.ownerWithdrewPaisa != 0)
              _PlainMoneyRow(
                label: 'Owner withdrew',
                amount: -data.ownerWithdrewPaisa,
                signed: true,
              ),
          ],
        ],
      ),
    );
  }
}
