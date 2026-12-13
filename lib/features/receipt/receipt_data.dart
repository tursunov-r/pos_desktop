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
    this.cartSubtotal,
    this.itemDiscount = 0,
    this.extDiscount = 0,
    this.couponDiscount = 0,
    required this.total,
    required this.paymentMethod,
    this.cashAmount,
    this.cardAmount,
    this.paidAmount,
    this.changeAmount,
    required this.receiptNumber,
    required this.timestamp,
    this.cashierName,
    this.orderNumber,
  });

  final String shopName;
  final String? shopAddress;
  final String? shopPhone;
  final List<ReceiptLine> items;

  /// `cart.subtotal` from the snapshot taken before `order-place` (null for
  /// an offline sale - then the sum of the lines is used).
  final double? cartSubtotal;

  /// `cart.item_discount` / `cart.ext_discount` / `cart.coupon_discount` -
  /// printed as separate lines, same summary as the web receipt.
  final double itemDiscount;
  final double extDiscount;
  final double couponDiscount;

  /// `order.order_amount`.
  final double total;

  /// 'cash_on_delivery' | 'card_terminal' | 'mixed' — matches the backend's
  /// Order.payment_method values for a POS sale.
  final String paymentMethod;
  final double? cashAmount;
  final double? cardAmount;

  /// `order.paid_amount` - cash actually handed over (for mixed: the cash
  /// part only).
  final double? paidAmount;

  /// `order.bring_change_amount`.
  final double? changeAmount;

  /// The real order id once synced, or a locally-generated reference for
  /// an offline sale not yet synced (there's no server order id yet).
  final String receiptNumber;
  final DateTime timestamp;

  /// Employee who rang up the sale (logged in on the terminal).
  final String? cashierName;

  /// Server order id, when known by print time (a sale synced in the
  /// background may not have one yet - then the line is left out).
  final String? orderNumber;

  double get subtotal => cartSubtotal ?? items.fold(0, (sum, item) => sum + item.lineTotal);
}
