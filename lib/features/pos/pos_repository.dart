import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/db/app_database.dart';
import '../../core/network/api_client.dart';
import 'return_receipt.dart';

/// A product row as returned by `GET /admin/pos/search-product` — mirrors
/// the same shape the real Vue admin's POS page consumes.
class PosProduct {
  const PosProduct({
    required this.id,
    required this.name,
    required this.code,
    required this.thumbnail,
    required this.unitPrice,
    required this.currentStock,
    required this.tax,
    required this.taxModel,
    required this.variation,
  });

  final int id;
  final String name;
  final String code;
  final String? thumbnail;
  final double unitPrice;
  final int currentStock;
  final double tax;
  final String taxModel;
  final dynamic variation;

  factory PosProduct.fromJson(Map<String, dynamic> json) => PosProduct(
        id: (json['id'] as num).toInt(),
        name: json['name']?.toString() ?? '',
        code: json['code']?.toString() ?? '',
        thumbnail: json['thumbnail'] as String?,
        unitPrice: (json['unit_price'] as num?)?.toDouble() ?? 0,
        currentStock: (json['current_stock'] as num?)?.toInt() ?? 0,
        tax: (json['tax'] as num?)?.toDouble() ?? 0,
        taxModel: json['tax_model']?.toString() ?? 'exclude',
        variation: json['variation'],
      );

  /// In-stock variants (`variation: [{type, qty, ...}]`) - when non-empty
  /// the cashier must pick one before the product can go into the cart.
  List<PosVariant> get inStockVariants {
    var raw = variation;
    if (raw is String && raw.isNotEmpty) {
      try {
        raw = jsonDecode(raw);
      } catch (_) {
        return const [];
      }
    }
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((v) => PosVariant(
              type: v['type']?.toString() ?? '',
              qty: (v['qty'] as num?)?.toInt() ?? 0,
              price: (v['price'] as num?)?.toDouble(),
            ))
        .where((v) => v.type.isNotEmpty && v.qty > 0)
        .toList();
  }

  /// Same product with a different stock picture (warehouse-specific /
  /// minus not-yet-synced sales).
  PosProduct withStock(int stock, dynamic variation) => PosProduct(
        id: id,
        name: name,
        code: code,
        thumbnail: thumbnail,
        unitPrice: unitPrice,
        currentStock: stock,
        tax: tax,
        taxModel: taxModel,
        variation: variation,
      );

  bool get hasVariants {
    final raw = variation;
    if (raw is List) return raw.isNotEmpty;
    if (raw is String) return raw.isNotEmpty && raw != '[]' && raw != 'null';
    return false;
  }
}

class PosVariant {
  const PosVariant({required this.type, required this.qty, this.price});
  final String type;
  final int qty;
  final double? price;
}

/// Thin wrapper over the existing `/admin/pos/*` REST endpoints (the same
/// ones the real Vue admin's POS page calls) for the online path, plus the
/// offline path's local `ProductCache` search and `OutboxSale` queueing.
class PosRepository {
  PosRepository({required ApiClient apiClient, AppDatabase? db})
      : _apiClient = apiClient,
        _db = db;

  final ApiClient _apiClient;
  final AppDatabase? _db;

  Future<List<PosProduct>> searchProduct(String query, {int page = 1, int limit = 20}) async {
    final response = await _apiClient.get<Map<String, dynamic>>(
      '/admin/pos/search-product',
      queryParameters: {'search': query, 'page': page, 'limit': limit},
    );
    final products = (response.data!['products'] as List).cast<Map<String, dynamic>>();
    return products.map(PosProduct.fromJson).toList();
  }

  /// The cashier's "быстрые товары" - `GET /admin/pos/quick-products`,
  /// `{products: [...]}` in the same shape as search-product.
  Future<List<PosProduct>> quickProducts() async {
    final response = await _apiClient.get<Map<String, dynamic>>('/admin/pos/quick-products');
    return _products(response.data);
  }

  /// `POST /admin/pos/quick-products {product_id}` - answers with the new list.
  Future<List<PosProduct>> addQuickProduct(int productId) async {
    final response = await _apiClient.post<Map<String, dynamic>>(
      '/admin/pos/quick-products',
      data: {'product_id': productId},
    );
    return _products(response.data);
  }

  /// `DELETE /admin/pos/quick-products/{product_id}` - answers with the new list.
  Future<List<PosProduct>> removeQuickProduct(int productId) async {
    final response = await _apiClient.delete<Map<String, dynamic>>('/admin/pos/quick-products/$productId');
    return _products(response.data);
  }

  static List<PosProduct> _products(Map<String, dynamic>? data) =>
      ((data?['products'] as List?) ?? const []).cast<Map<String, dynamic>>().map(PosProduct.fromJson).toList();

  Future<Map<String, dynamic>> getCart() async {
    final response = await _apiClient.get<Map<String, dynamic>>('/admin/pos/cart');
    return response.data!;
  }

  /// Every cart-mutating `/admin/pos/*` call answers with the updated cart.
  Future<Map<String, dynamic>> addToCart({
    required int productId,
    String? variant,
    int quantity = 1,
  }) async {
    final response = await _apiClient.post<Map<String, dynamic>>(
      '/admin/pos/add-to-cart',
      data: {
        'product_id': productId,
        'variant': variant,
        'quantity': quantity,
      },
    );
    return response.data!;
  }

  Future<Map<String, dynamic>> updateQuantity(int itemId, int quantity) async {
    final response = await _apiClient.put<Map<String, dynamic>>(
      '/admin/pos/quantity-update/$itemId',
      data: {'quantity': quantity},
    );
    return response.data!;
  }

  /// Overrides the per-unit price of a cart line (e.g. to give a discount);
  /// the server recalculates the cart totals. `PUT /admin/pos/price-update`.
  Future<Map<String, dynamic>> updatePrice(int itemId, double price) async {
    final response = await _apiClient.put<Map<String, dynamic>>(
      '/admin/pos/price-update/$itemId',
      data: {'price': price},
    );
    return response.data!;
  }

  /// The other side of the same per-unit discount as [updatePrice]: a
  /// percent off the line's original_price instead of a flat price.
  /// `PUT /admin/pos/discount-percent-update`.
  Future<Map<String, dynamic>> updateDiscountPercent(int itemId, double percent) async {
    final response = await _apiClient.put<Map<String, dynamic>>(
      '/admin/pos/discount-percent-update/$itemId',
      data: {'percent': percent},
    );
    return response.data!;
  }

  /// Whole-cart ("на весь чек") discount. `PUT /admin/pos/update-discount`
  /// with `{ext_discount, ext_discount_type: flat|percent}`; 0 removes it.
  Future<Map<String, dynamic>> updateCartDiscount(double amount, {required String type}) async {
    final response = await _apiClient.put<Map<String, dynamic>>(
      '/admin/pos/update-discount',
      data: {'ext_discount': amount, 'ext_discount_type': type},
    );
    return response.data!;
  }

  /// `POST /admin/pos/coupon-discount` `{code}`.
  Future<Map<String, dynamic>> applyCoupon(String code) async {
    final response = await _apiClient.post<Map<String, dynamic>>(
      '/admin/pos/coupon-discount',
      data: {'code': code},
    );
    return response.data!;
  }

  /// `DELETE /admin/pos/coupon-discount`.
  Future<Map<String, dynamic>> removeCoupon() async {
    final response = await _apiClient.delete<Map<String, dynamic>>('/admin/pos/coupon-discount');
    return response.data!;
  }

  Future<Map<String, dynamic>> removeItem(int itemId) async {
    final response = await _apiClient.delete<Map<String, dynamic>>('/admin/pos/cart-remove/$itemId');
    return response.data!;
  }

  /// Parks the current cart as a deferred ("отложенный") order and gives the
  /// terminal a fresh empty cart.
  Future<void> holdCart() async {
    await _apiClient.post<dynamic>('/admin/pos/hold');
  }

  /// `[{id, customer_name, total, ...}]`
  Future<List<Map<String, dynamic>>> heldCarts() async {
    final response = await _apiClient.get<Map<String, dynamic>>('/admin/pos/order/view-hold-orders');
    return ((response.data!['held_carts'] as List?) ?? const []).cast<Map<String, dynamic>>();
  }

  Future<void> resumeCart(int cartId) async {
    await _apiClient.put<dynamic>('/admin/pos/order/resume/$cartId');
  }

  Future<void> discardCart(int cartId) async {
    await _apiClient.delete<dynamic>('/admin/pos/order/cancel-order/$cartId');
  }

  /// `payment_method` must be one of the values `PosPlaceOrderRequest`
  /// accepts server-side: `cash_on_delivery`, `card_terminal`, or `mixed`.
  /// `cashAmount` is only meaningful (and required server-side) for
  /// `mixed` — how much of the order total is covered by cash, the server
  /// recomputes the card share from this against the authoritative total.
  Future<Map<String, dynamic>> placeOrder({
    String paymentMethod = 'cash_on_delivery',
    double? paidAmount,
    double changeAmount = 0,
    double? cashAmount,
  }) async {
    final response = await _apiClient.post<Map<String, dynamic>>(
      '/admin/pos/order/order-place',
      data: {
        'payment_method': paymentMethod,
        'paid_amount': paidAmount,
        'change_amount': changeAmount,
        'cash_amount': ?cashAmount,
      },
    );
    return response.data!;
  }

  /// Local-cache search used when offline: exact `code` match first (barcode
  /// scans are exact), falling back to a case-insensitive `name`/`code` LIKE
  /// for manual text search. Does not apply any eligibility filtering beyond
  /// what's already in `ProductCache` — that cache is only ever populated
  /// from the already-filtered offline-catalog endpoint (Task 14), so this
  /// method trusts it as-is.
  /// Stock as the cashier should see it:
  /// - for the shift's warehouse ([warehouseId]) from the warehouse cache,
  ///   when that product is in it (otherwise the value as given);
  /// - minus sales made offline that the server doesn't know about yet.
  Future<List<PosProduct>> adjustStock(List<PosProduct> products, {int? warehouseId}) async {
    final db = _db;
    if (db == null || products.isEmpty) return products;
    final ids = products.map((p) => p.id).toList();

    final warehouseQty = <int, Map<String, int>>{};
    if (warehouseId != null) {
      final rows = await (db.select(db.warehouseStockCache)
            ..where((t) => t.warehouseId.equals(warehouseId) & t.productId.isIn(ids)))
          .get();
      for (final r in rows) {
        warehouseQty.putIfAbsent(r.productId, () => {})[r.variant] = r.systemQty;
      }
    }

    final sold = <int, Map<String, int>>{};
    final pending = await (db.select(db.outboxSale)..where((t) => t.syncedAt.isNull())).get();
    for (final row in pending) {
      try {
        final items = (((jsonDecode(row.payloadJson) as Map)['cart'] as Map)['items'] as List).cast<Map>();
        for (final item in items) {
          final pid = (item['product_id'] as num).toInt();
          final variant = item['variant']?.toString() ?? '';
          final byVariant = sold.putIfAbsent(pid, () => {});
          byVariant[variant] = (byVariant[variant] ?? 0) + (item['quantity'] as num).toInt();
        }
      } catch (_) {}
    }
    if (warehouseQty.isEmpty && sold.isEmpty) return products;

    return products.map((p) {
      final perVariant = warehouseQty[p.id];
      final soldVariants = sold[p.id] ?? const <String, int>{};
      final soldTotal = soldVariants.values.fold<int>(0, (s, q) => s + q);
      var stock = perVariant == null ? p.currentStock : perVariant.values.fold<int>(0, (s, q) => s + q);
      stock -= soldTotal;

      var variation = p.variation;
      final raw = variation is String && variation.isNotEmpty ? _tryJson(variation) : variation;
      if (raw is List && raw.isNotEmpty) {
        variation = [
          for (final v in raw.whereType<Map>())
            {
              ...v.cast<String, dynamic>(),
              'qty': (perVariant?[v['type']?.toString() ?? ''] ?? (v['qty'] as num?)?.toInt() ?? 0) -
                  (soldVariants[v['type']?.toString() ?? ''] ?? 0),
            },
        ];
      }
      return p.withStock(stock, variation);
    }).toList();
  }

  static dynamic _tryJson(String s) {
    try {
      return jsonDecode(s);
    } catch (_) {
      return null;
    }
  }

  Future<List<PosProduct>> searchProductOffline(String query) async {
    final db = _db!;
    final exactMatches = await (db.select(db.productCache)
          ..where((t) => t.code.equals(query)))
        .get();
    if (exactMatches.isNotEmpty) return exactMatches.map(_posProductFromCacheRow).toList();
    // Filtered in Dart: SQLite's LIKE/lower() only fold ASCII case, and the
    // names are Cyrillic ("набор" must find "Набор ..."). Every word of the
    // query must occur in the name or the code.
    final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return const [];
    final rows = await db.select(db.productCache).get();
    return rows
        .where((r) {
          final hay = '${r.name.toLowerCase()} ${r.code.toLowerCase()}';
          return words.every(hay.contains);
        })
        .take(50)
        .map(_posProductFromCacheRow)
        .toList();
  }

  PosProduct _posProductFromCacheRow(ProductCacheData row) => PosProduct(
        id: row.productId,
        name: row.name,
        code: row.code,
        thumbnail: null,
        unitPrice: row.unitPrice,
        currentStock: row.currentStock,
        tax: row.tax,
        taxModel: row.taxModel,
        variation: row.variation,
      );

  /// `GET /admin/pos/returns/receipt/{orderId}` - a receipt (the order id
  /// IS the receipt number) with every line's remaining returnable qty.
  Future<Map<String, dynamic>> findReceipt(int orderId) async {
    final response = await _apiClient.get<Map<String, dynamic>>('/admin/pos/returns/receipt/$orderId');
    return response.data!;
  }

  /// Name/barcode/price of [productIds] from the offline catalog - fills in
  /// receipt lines the server returned without them.
  Future<Map<int, CatalogInfo>> catalogInfo(Iterable<int> productIds) async {
    final db = _db;
    final ids = productIds.toSet().toList();
    if (db == null || ids.isEmpty) return const {};
    final rows = await (db.select(db.productCache)..where((t) => t.productId.isIn(ids))).get();
    return {
      for (final r in rows) r.productId: CatalogInfo(name: r.name, code: r.code, unitPrice: r.unitPrice),
    };
  }

  /// `GET /admin/pos/returns/search-product` - every receipt containing a
  /// product matching `query`, so a return can start from "which receipts
  /// had this item" instead of a known receipt number.
  Future<List<Map<String, dynamic>>> searchReceiptsByProduct(String query) async {
    final response = await _apiClient.get<Map<String, dynamic>>(
      '/admin/pos/returns/search-product',
      queryParameters: {'search': query},
    );
    return (response.data!['receipts'] as List).cast<Map<String, dynamic>>();
  }

  /// `POST /admin/pos/returns/process` - returns the whole order (`items`
  /// null/empty) or just the listed `{order_detail_id, quantity}` lines;
  /// restocks the selling warehouse and reverses the cash share of the
  /// refund server-side.
  Future<Map<String, dynamic>> processReturn(int orderId, List<Map<String, dynamic>>? items) async {
    final response = await _apiClient.post<Map<String, dynamic>>(
      '/admin/pos/returns/process',
      data: {'order_id': orderId, 'items': ?items},
    );
    return response.data!;
  }

  /// Queues a sale made while offline: writes exactly one `OutboxSale` row
  /// with a fresh idempotency key. Does not touch `ProductCache.currentStock`
  /// — the cache's displayed stock is informational only until a real sync
  /// reconciles it.
  /// Queues a sale locally; returns its client_action_id.
  Future<String> placeOrderOffline(
    Map<String, dynamic> cart, {
    double? paidAmount,
    int? adminId,
    String paymentMethod = 'cash_on_delivery',
    double? cashAmount,
    double? cardAmount,
    double changeAmount = 0,
  }) async {
    final db = _db!;
    final clientActionId = const Uuid().v4();
    await db.into(db.outboxSale).insert(
          OutboxSaleCompanion.insert(
            clientActionId: clientActionId,
            payloadJson: jsonEncode({
              'cart': cart,
              'paid_amount': paidAmount,
              'payment_method': paymentMethod,
              'cash_amount': cashAmount,
              'card_amount': cardAmount,
              'change_amount': changeAmount,
            }),
            createdAt: DateTime.now(),
            adminId: Value(adminId),
          ),
        );
    return clientActionId;
  }
}
