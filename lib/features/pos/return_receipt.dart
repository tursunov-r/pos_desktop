import 'dart:convert';

import '../shift/shift_repository.dart' show parseServerTime;

/// What the local catalog knows about a product - used to fill in a
/// receipt line the server sent without a name/barcode/price.
class CatalogInfo {
  const CatalogInfo({required this.name, required this.code, required this.unitPrice});

  final String name;
  final String code;
  final double unitPrice;
}

double? _numOrNull(dynamic v) => v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '');

String? _str(dynamic v) {
  final s = v?.toString().trim();
  return s == null || s.isEmpty || s == 'null' ? null : s;
}

Map<String, dynamic>? _map(dynamic v) {
  if (v is Map) return v.cast<String, dynamic>();
  if (v is String && v.startsWith('{')) {
    try {
      return (jsonDecode(v) as Map).cast<String, dynamic>();
    } catch (_) {}
  }
  return null;
}

/// One line of a POS receipt from `GET /admin/pos/returns/receipt/{id}` (or
/// a `search-product` hit). The field names aren't in the OpenAPI schema,
/// so every value is read from the usual spellings (`qty`/`quantity`,
/// `product_details` JSON, nested `product`) and, failing that, from the
/// local catalog.
class ReceiptLine {
  const ReceiptLine({
    required this.id,
    required this.productId,
    required this.name,
    required this.barcode,
    required this.price,
    required this.quantity,
    required this.remainingQty,
    required this.variant,
    required this.discount,
  });

  factory ReceiptLine.fromJson(Map<String, dynamic> json, {CatalogInfo? catalog}) {
    final details = _map(json['product_details']);
    final product = _map(json['product']);
    final productId = (_numOrNull(json['product_id']) ?? _numOrNull(details?['id']) ?? 0).toInt();
    final quantity = (_numOrNull(json['qty']) ?? _numOrNull(json['quantity']) ?? 0).toInt();
    final price = _numOrNull(json['price']) ??
        _numOrNull(json['unit_price']) ??
        _numOrNull(details?['unit_price']) ??
        _numOrNull(product?['unit_price']) ??
        catalog?.unitPrice;
    return ReceiptLine(
      id: (_numOrNull(json['id']) ?? 0).toInt(),
      productId: productId,
      name: _str(json['product_name']) ??
          _str(json['name']) ??
          _str(details?['name']) ??
          _str(product?['name']) ??
          catalog?.name ??
          'Товар #$productId',
      barcode: _str(json['barcode']) ??
          _str(json['product_code']) ??
          _str(json['code']) ??
          _str(details?['code']) ??
          _str(product?['code']) ??
          catalog?.code,
      price: price,
      quantity: quantity,
      remainingQty: (_numOrNull(json['remaining_qty']) ?? quantity).toInt(),
      variant: _str(json['variant']),
      discount: _numOrNull(json['discount']) ?? 0,
    );
  }

  /// `order_details.id` - what `returns/process` takes as `order_detail_id`.
  final int id;
  final int productId;
  final String name;
  final String? barcode;

  /// Unit price; null only when neither the server nor the catalog has it.
  final double? price;
  final int quantity;
  final int remainingQty;
  final String? variant;

  /// Discount on the whole line (6valley's `order_details.discount`).
  final double discount;

  String get title => variant == null ? name : '$name ($variant)';
  int get returnedQty => quantity - remainingQty;
  double? get lineTotal => price == null ? null : price! * quantity - discount;

  /// What returning [qty] of this line refunds: the unit price less its
  /// share of the line discount.
  double? refundFor(int qty) {
    if (price == null || quantity <= 0) return null;
    return (price! - discount / quantity) * qty;
  }
}

/// A POS receipt (`{order, items}`) ready to be shown.
class ReturnReceipt {
  const ReturnReceipt({
    required this.orderId,
    required this.amount,
    required this.createdAt,
    required this.status,
    required this.paymentMethod,
    required this.lines,
  });

  factory ReturnReceipt.fromJson(Map<String, dynamic> json, {Map<int, CatalogInfo> catalog = const {}}) {
    final order = _map(json['order']) ?? const <String, dynamic>{};
    final lines = [
      for (final item in (json['items'] as List? ?? const []).whereType<Map>())
        ReceiptLine.fromJson(
          item.cast<String, dynamic>(),
          catalog: catalog[(_numOrNull(item['product_id']) ?? -1).toInt()],
        ),
    ];
    final linesTotal = lines.fold<double?>(0, (s, l) => s == null || l.lineTotal == null ? null : s + l.lineTotal!);
    return ReturnReceipt(
      orderId: (_numOrNull(order['id']) ?? 0).toInt(),
      amount: _numOrNull(order['order_amount']) ?? linesTotal,
      createdAt: parseServerTime(order['created_at']),
      status: _str(order['order_status']),
      paymentMethod: _str(order['payment_method']),
      lines: lines,
    );
  }

  /// Every product id a receipt payload mentions - to look up in the catalog.
  static Set<int> productIds(Map<String, dynamic> json) => {
        for (final item in (json['items'] as List? ?? const []).whereType<Map>())
          if (_numOrNull(item['product_id']) != null) _numOrNull(item['product_id'])!.toInt(),
      };

  final int orderId;
  final double? amount;
  final DateTime? createdAt;
  final String? status;
  final String? paymentMethod;
  final List<ReceiptLine> lines;

  int get itemCount => lines.fold(0, (s, l) => s + l.quantity);
  bool get fullyReturned => lines.isNotEmpty && lines.every((l) => l.remainingQty <= 0);

  /// Already refunded on this receipt (by line prices).
  double get returnedAmount => lines.fold(0, (s, l) => s + (l.refundFor(l.returnedQty) ?? 0));

  /// What's still returnable on this receipt.
  double get returnableAmount => lines.fold(0, (s, l) => s + (l.refundFor(l.remainingQty) ?? 0));
}
