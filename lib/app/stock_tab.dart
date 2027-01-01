import 'package:drift/drift.dart' show QueryRow;
import 'package:flutter/material.dart';

import '../l10n/redesign_strings.dart';
import 'design.dart';
import 'product_card.dart';

int countLowStockProducts(List<QueryRow> products) => products
    .where(
      (p) =>
          p.read<int>('active') == 1 &&
          p.readNullable<int>('low_stock_threshold') != null &&
          p.read<int>('quantity') <= p.read<int>('low_stock_threshold'),
    )
    .length;

class StockAddBar extends StatelessWidget {
  const StockAddBar({super.key, required this.onAddProduct});
  final VoidCallback onAddProduct;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.khata.surface,
      border: Border(top: BorderSide(color: context.khata.border)),
    ),
    child: SafeArea(
      top: false,
      bottom: false,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(
          AppTokens.gap,
          AppTokens.compactGap,
          AppTokens.gap,
          AppTokens.compactGap,
        ),
        child: PrimaryButton.icon(
          onPressed: onAddProduct,
          icon: const Icon(Icons.add),
          label: const Text('Add product'),
        ),
      ),
    ),
  );
}

class StockTab extends StatelessWidget {
  const StockTab({
    super.key,
    required this.products,
    required this.stockValue,
    required this.stockFilter,
    required this.search,
    required this.searchController,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.onAddProduct,
    required this.onOpenProduct,
    this.clockWarning,
    this.imeiMatchedProductIds = const {},
    this.onScanImei,
  });

  final List<QueryRow> products;
  final int stockValue;
  final int stockFilter;
  final String search;
  final TextEditingController searchController;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final VoidCallback onAddProduct;
  final ValueChanged<QueryRow> onOpenProduct;
  final String? clockWarning;
  final Set<String> imeiMatchedProductIds;
  final VoidCallback? onScanImei;

  @override
  Widget build(BuildContext context) {
    final trimmed = search.trim().toLowerCase();
    final filteredProducts = products
        .where((p) => p.read<int>('active') == (stockFilter == 2 ? 0 : 1))
        .where(
          (p) =>
              trimmed.isEmpty ||
              '${p.read<String>('name')} ${p.readNullable<String>('code') ?? ''}'
                  .toLowerCase()
                  .contains(trimmed) ||
              imeiMatchedProductIds.contains(p.read<String>('id')),
        )
        .where(
          (p) =>
              stockFilter != 1 ||
              (p.readNullable<int>('low_stock_threshold') != null &&
                  p.read<int>('quantity') <=
                      p.read<int>('low_stock_threshold')),
        )
        .toList();
    if (stockFilter != 2) {
      filteredProducts.sort((a, b) {
        final aInStock = a.read<int>('quantity') > 0 ? 0 : 1;
        final bInStock = b.read<int>('quantity') > 0 ? 0 : 1;
        if (aInStock != bInStock) return aInStock.compareTo(bInStock);
        return a
            .read<String>('normalized_name')
            .compareTo(b.read<String>('normalized_name'));
      });
    }

    final isArchivedTab = stockFilter == 2;
    final isLowStockTab = stockFilter == 1;
    final displayedStockValue = (trimmed.isEmpty && stockFilter == 0)
        ? stockValue
        : filteredProducts.fold<int>(
            0,
            (sum, p) => sum + p.read<int>('value_paisa'),
          );

    final suffixIcons = <Widget>[
      if (search.isNotEmpty)
        IconButton(
          tooltip: 'Clear search',
          constraints: const BoxConstraints.tightFor(
            width: AppTokens.touch,
            height: AppTokens.touch,
          ),
          icon: const Icon(Icons.close),
          onPressed: onClearSearch,
        ),
      if (onScanImei != null && !isArchivedTab)
        IconButton(
          tooltip: R.scanImei,
          constraints: const BoxConstraints.tightFor(
            width: AppTokens.touch,
            height: AppTokens.touch,
          ),
          color: context.khata.brandText,
          icon: const Icon(Icons.qr_code_scanner),
          onPressed: onScanImei,
        ),
    ];

    final emptyTitle = isArchivedTab && trimmed.isEmpty
        ? 'No archived products'
        : isLowStockTab && trimmed.isEmpty
        ? 'No low-stock items'
        : trimmed.isEmpty
        ? 'No products yet'
        : 'No matching products';
    final emptyMessage = isArchivedTab
        ? 'Products you archive appear here. Search by name or code to find one.'
        : isLowStockTab && trimmed.isEmpty
        ? 'Items at or below their alert level appear here.'
        : trimmed.isEmpty
        ? 'Add your first product to start tracking stock.'
        : 'Add a product or change your search.';

    return ListView(
      padding: const EdgeInsetsDirectional.all(AppTokens.gap),
      children: [
        if (clockWarning != null) ...[
          InfoBanner(clockWarning!, warning: true),
          const SizedBox(height: AppTokens.gap),
        ],
        if (!isLowStockTab && !isArchivedTab) ...[
          SurfaceCard(
            padding: const EdgeInsetsDirectional.all(AppTokens.compactGap),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                MoneyRow(
                  label: AppStrings.stockValue,
                  amount: displayedStockValue,
                  size: 24,
                  color: context.khata.violet,
                  wholeRupees: true,
                ),
                Text(
                  R.productsCount(filteredProducts.length),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppTokens.gap),
        ],
        TextField(
          controller: searchController,
          decoration: InputDecoration(
            filled: true,
            fillColor: context.khata.surface,
            hintText: isArchivedTab ? 'Name or code' : 'Name, code, or IMEI',
            prefixIcon: const Icon(Icons.search),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(999),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(999),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(999),
              borderSide: BorderSide(
                color: context.khata.brandText,
                width: 1.5,
              ),
            ),
            contentPadding: const EdgeInsetsDirectional.symmetric(
              horizontal: AppTokens.gap,
              vertical: AppTokens.compactGap,
            ),
            suffixIcon: suffixIcons.isEmpty
                ? null
                : Row(mainAxisSize: MainAxisSize.min, children: suffixIcons),
          ),
          onChanged: onSearchChanged,
        ),
        const SizedBox(height: AppTokens.gap),
        if (filteredProducts.isEmpty)
          EmptyMessage(
            title: emptyTitle,
            message: emptyMessage,
            icon: Icons.inventory_2_outlined,
            action: (isArchivedTab || (isLowStockTab && trimmed.isEmpty))
                ? null
                : TextButton(
                    onPressed: onAddProduct,
                    child: const Text('Add product'),
                  ),
          )
        else
          SurfaceCard(
            padding: EdgeInsetsDirectional.zero,
            child: Column(
              children: [
                for (var i = 0; i < filteredProducts.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      thickness: 1,
                      indent: AppTokens.gap,
                      endIndent: AppTokens.gap,
                      color: context.khata.divider,
                    ),
                  ProductCard(
                    product: filteredProducts[i],
                    onTap: () => onOpenProduct(filteredProducts[i]),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}
