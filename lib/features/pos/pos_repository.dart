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
/// ones the real Vue admin's POS page calls) — online path only. The
/// offline path (Task 16) lives elsewhere and doesn't go through this class.
class PosRepository {
  PosRepository({required ApiClient apiClient}) : _apiClient = apiClient;

  final ApiClient _apiClient;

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
  /// accepts server-side: `cash_on_delivery` or `card_terminal`.
  Future<Map<String, dynamic>> placeOrder({
    String paymentMethod = 'cash_on_delivery',
    double? paidAmount,
    double changeAmount = 0,
  }) async {
    final response = await _apiClient.post<Map<String, dynamic>>(
      '/admin/pos/order/order-place',
      data: {
        'payment_method': paymentMethod,
        'paid_amount': paidAmount,
        'change_amount': changeAmount,
      },
    );
    return response.data!;
  }
}
