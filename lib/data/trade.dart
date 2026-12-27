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

/// How a returned sale item affects sellable inventory.
enum ReturnDisposition {
  restock('RESTOCK'),
  damagedLoss('DAMAGED_LOSS');

  const ReturnDisposition(this.sqlValue);
  final String sqlValue;
}

/// One returned line against a previously posted sale.
class SaleReturnLineInput {
  const SaleReturnLineInput({
    required this.originalLineId,
    required this.quantity,
    this.damagedLoss = false,
  });

  final String originalLineId;
  final int quantity;
  final bool damagedLoss;

  ReturnDisposition get disposition =>
      damagedLoss ? ReturnDisposition.damagedLoss : ReturnDisposition.restock;
}

/// One returned line against a previously posted purchase.
class PurchaseReturnLineInput {
  const PurchaseReturnLineInput({
    required this.originalLineId,
    required this.quantity,
  });

  final String originalLineId;
  final int quantity;
}
