import '../core/imei.dart';

export '../core/imei.dart'
    show
        TrackingMode,
        ImeiCondition,
        PtaStatus,
        ImeiUnitStatus,
        ImeiUnitInput,
        ImeiLuhnWarning;

/// One product and price in a cash purchase or sale.
class TradeLine {
  const TradeLine(
    this.productId,
    this.quantity,
    this.price, {
    this.imeiUnits,
    this.imeiUnitIds,
  });
  final String productId;
  final int quantity;
  final int price;

  /// Serialized IMEI unit definitions for purchasing IMEI-tracked products.
  final List<ImeiUnitInput>? imeiUnits;

  /// Selected `imei_units.id` values for selling IMEI-tracked products.
  final List<String>? imeiUnitIds;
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

/// How a return against an account-linked trade is settled.
enum ReturnSettlement {
  adjustAccount('ADJUST_ACCOUNT'),
  refundCash('REFUND_CASH');

  const ReturnSettlement(this.sqlValue);
  final String sqlValue;
}

/// One returned line against a previously posted sale.
class SaleReturnLineInput {
  const SaleReturnLineInput({
    required this.originalLineId,
    required this.quantity,
    this.damagedLoss = false,
    this.imeiUnitIds,
  });

  final String originalLineId;
  final int quantity;
  final bool damagedLoss;

  /// Specific `imei_units.id` values returned for an IMEI-tracked product line.
  final List<String>? imeiUnitIds;

  ReturnDisposition get disposition =>
      damagedLoss ? ReturnDisposition.damagedLoss : ReturnDisposition.restock;
}

/// One returned line against a previously posted purchase.
class PurchaseReturnLineInput {
  const PurchaseReturnLineInput({
    required this.originalLineId,
    required this.quantity,
    this.imeiUnitIds,
  });

  final String originalLineId;
  final int quantity;

  /// Specific `imei_units.id` values returned for an IMEI-tracked product line.
  final List<String>? imeiUnitIds;
}
