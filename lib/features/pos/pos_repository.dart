import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/db/app_database.dart';
import '../../core/network/api_client.dart';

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
        id: json['id'] as int,
        name: json['name'] as String,
        code: json['code'] as String,
        thumbnail: json['thumbnail'] as String?,
        unitPrice: (json['unit_price'] as num).toDouble(),
        currentStock: json['current_stock'] as int,
        tax: (json['tax'] as num).toDouble(),
        taxModel: json['tax_model'] as String,
        variation: json['variation'],
      );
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

  Future<Map<String, dynamic>> getCart() async {
    final response = await _apiClient.get<Map<String, dynamic>>('/admin/pos/cart');
    return response.data!;
  }

  Future<Map<String, dynamic>> updatePrice(int itemId, double price) async {
    final response = await _apiClient.put<Map<String, dynamic>>(
      '/admin/pos/price-update/$itemId',
      data: {'price': price},
    );
    return response.data!;
  }

  Future<void> addToCart({
    required int productId,
    String? variant,
    int quantity = 1,
  }) async {
    await _apiClient.post<Map<String, dynamic>>(
      '/admin/pos/add-to-cart',
      data: {
        'product_id': productId,
        'variant': variant,
        'quantity': quantity,
      },
    );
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
  Future<List<PosProduct>> searchProductOffline(String query) async {
    final db = _db!;
    final exactMatches = await (db.select(db.productCache)
          ..where((t) => t.code.equals(query)))
        .get();
    final rows = exactMatches.isNotEmpty
        ? exactMatches
        : await (db.select(db.productCache)
              ..where((t) => t.name.like('%$query%') | t.code.like('%$query%')))
            .get();
    return rows.map(_posProductFromCacheRow).toList();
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
  Future<void> placeOrderOffline(Map<String, dynamic> cart, {double? paidAmount}) async {
    final db = _db!;
    await db.into(db.outboxSale).insert(
          OutboxSaleCompanion.insert(
            clientActionId: const Uuid().v4(),
            payloadJson: jsonEncode({'cart': cart, 'paid_amount': paidAmount}),
            createdAt: DateTime.now(),
          ),
        );
  }
}
