/// One product and price in a cash purchase or sale.
class TradeLine {
  const TradeLine(this.productId, this.quantity, this.price);
  final String productId;
  final int quantity;
  final int price;
}

/// Requires an explicit acknowledgement before a zero or below-cost sale.
class SalePriceWarning implements Exception {
  const SalePriceWarning(this.products);
  final List<String> products;
  @override
  String toString() => 'Zero or below-cost sale: ${products.join(', ')}';
}
