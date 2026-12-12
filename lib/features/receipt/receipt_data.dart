/// One line item on a printed receipt.
class ReceiptLine {
  const ReceiptLine({
    required this.name,
    required this.quantity,
    required this.unitPrice,
    this.originalPrice,
    this.discountPercent,
  });

  final String name;
  final int quantity;
  final double unitPrice;
  /// The price this line was added at, before any per-item discount -
  /// null (or equal to unitPrice) means no per-item discount was applied.
  final double? originalPrice;
  final double? discountPercent;

  bool get hasItemDiscount => originalPrice != null && originalPrice! > unitPrice;

  double get lineTotal => unitPrice * quantity;
}

/// Everything a receipt needs, independent of how the sale was placed
/// (online order or queued offline sale) — [PosScreen] builds this the
/// same way for both paths.
class ReceiptData {
  const ReceiptData({
    required this.shopName,
    this.shopAddress,
    this.shopPhone,
    required this.items,
    required this.discount,
    required this.total,
    required this.paymentMethod,
    this.cashAmount,
    this.cardAmount,
    this.changeAmount,
    required this.receiptNumber,
    required this.timestamp,
  });

  final String shopName;
  final String? shopAddress;
  final String? shopPhone;
  final List<ReceiptLine> items;
  final double discount;
  final double total;

  /// 'cash_on_delivery' | 'card_terminal' | 'mixed' — matches the backend's
  /// Order.payment_method values for a POS sale.
  final String paymentMethod;
  final double? cashAmount;
  final double? cardAmount;
  final double? changeAmount;

  /// The real order id once synced, or a locally-generated reference for
  /// an offline sale not yet synced (there's no server order id yet).
  final String receiptNumber;
  final DateTime timestamp;

  double get subtotal => items.fold(0, (sum, item) => sum + item.lineTotal);
}
