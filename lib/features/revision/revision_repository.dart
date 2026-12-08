import '../../core/network/api_client.dart';

/// A product row as returned by `GET /admin/warehouses/search-products` —
/// the shared product-search endpoint also used by the transfer-request
/// picker. Revisions pass `source_warehouse_id` too (same as that picker),
/// so the backend attaches `stock_by_variant`: real current stock at this
/// warehouse, keyed by variant name (`""` for a plain product) — the
/// default counted quantity should come from here, not a fabricated `1`.
class RevisionSearchProduct {
  const RevisionSearchProduct({
    required this.id,
    required this.name,
    required this.code,
    required this.currentStock,
    required this.thumbnail,
    required this.variantTypes,
    required this.stockByVariant,
  });

  final int id;
  final String name;
  final String code;
  final int currentStock;
  final String? thumbnail;
  final List<String> variantTypes;
  final Map<String, int> stockByVariant;

  factory RevisionSearchProduct.fromJson(Map<String, dynamic> json) => RevisionSearchProduct(
        id: json['id'] as int,
        name: json['name'] as String,
        code: json['code'] as String,
        currentStock: json['current_stock'] as int,
        thumbnail: json['thumbnail'] as String?,
        variantTypes: (json['variant_types'] as List? ?? const []).cast<String>(),
        stockByVariant: (json['stock_by_variant'] as Map?)?.cast<String, int>() ?? const {},
      );
}

/// A row from `GET /admin/inventory-revisions/{warehouseId}/{revisionId}/not-included`
/// — a product (or one variant row of one) with no item yet in this
/// revision. `variant` is `""` for a plain product.
class NotIncludedProduct {
  const NotIncludedProduct({
    required this.productId,
    required this.productName,
    required this.productCode,
    required this.productThumbnail,
    required this.variant,
    required this.systemQty,
  });

  final int productId;
  final String productName;
  final String productCode;
  final String? productThumbnail;
  final String variant;
  final int systemQty;

  factory NotIncludedProduct.fromJson(Map<String, dynamic> json) => NotIncludedProduct(
        productId: json['product_id'] as int,
        productName: json['product_name'] as String,
        productCode: json['product_code'] as String,
        productThumbnail: json['product_thumbnail'] as String?,
        variant: json['variant'] as String,
        systemQty: json['system_qty'] as int,
      );
}

/// The item row returned by both the add and zero endpoints — same shape,
/// since `zero` is just `add` with `counted_qty` forced to 0 server-side.
class RevisionItem {
  const RevisionItem({
    required this.id,
    required this.productName,
    required this.productCode,
    required this.variant,
    required this.systemQtySnapshot,
    required this.countedQty,
  });

  final int id;
  final String productName;
  final String productCode;
  final String? variant;
  final int systemQtySnapshot;
  final int countedQty;

  factory RevisionItem.fromJson(Map<String, dynamic> json) => RevisionItem(
        id: json['id'] as int,
        productName: json['product_name'] as String,
        productCode: json['product_code'] as String,
        variant: json['variant'] as String?,
        systemQtySnapshot: json['system_qty_snapshot'] as int,
        countedQty: json['counted_qty'] as int,
      );
}

/// Thin wrapper over the existing `/admin/warehouses/search-products` and
/// `/admin/inventory-revisions/*` REST endpoints for the Revision screen's
/// online path (Task 17). Offline support is Task 18.
class RevisionRepository {
  RevisionRepository({required ApiClient apiClient}) : _apiClient = apiClient;

  final ApiClient _apiClient;

  /// `source_warehouse_id` is sent so the backend attaches `stock_by_variant`
  /// (real current stock at this warehouse) to each result — the revision
  /// screen defaults a scanned/added item's counted quantity from that, same
  /// as `RevisionForm.vue`'s `searchItemProducts`. `include_out_of_stock` is
  /// still `true`: a revision needs to find and count a product regardless
  /// of what the system currently shows there.
  Future<List<RevisionSearchProduct>> searchProducts({
    required int warehouseId,
    required String query,
  }) async {
    final response = await _apiClient.get<Map<String, dynamic>>(
      '/admin/warehouses/search-products',
      queryParameters: {
        'query': query,
        'source_warehouse_id': warehouseId,
        'include_out_of_stock': true,
      },
    );
    final products = (response.data!['products'] as List).cast<Map<String, dynamic>>();
    return products.map(RevisionSearchProduct.fromJson).toList();
  }

  /// Existing items already recorded in this revision, for resuming after a
  /// restart/navigation away instead of starting the "already counted" list
  /// empty — matches `RevisionForm.vue`'s `created()`, which loads the
  /// revision (and its items) up front.
  Future<List<RevisionItem>> getRevision({
    required int warehouseId,
    required int revisionId,
  }) async {
    final response = await _apiClient.get<Map<String, dynamic>>(
      '/admin/inventory-revisions/$warehouseId/$revisionId',
    );
    final items = (response.data!['items'] as List).cast<Map<String, dynamic>>();
    return items.map(RevisionItem.fromJson).toList();
  }

  Future<List<NotIncludedProduct>> listNotIncluded({
    required int warehouseId,
    required int revisionId,
  }) async {
    final response = await _apiClient.get<Map<String, dynamic>>(
      '/admin/inventory-revisions/$warehouseId/$revisionId/not-included',
    );
    final products = (response.data!['products'] as List).cast<Map<String, dynamic>>();
    return products.map(NotIncludedProduct.fromJson).toList();
  }

  Future<RevisionItem> addItem({
    required int warehouseId,
    required int revisionId,
    required int productId,
    required int countedQty,
    String? variant,
  }) async {
    final response = await _apiClient.post<Map<String, dynamic>>(
      '/admin/inventory-revisions/$warehouseId/$revisionId/items',
      data: {'product_id': productId, 'counted_qty': countedQty, 'variant': variant},
    );
    return RevisionItem.fromJson(response.data!);
  }

  Future<RevisionItem> zeroItem({
    required int warehouseId,
    required int revisionId,
    required int productId,
    String? variant,
  }) async {
    final response = await _apiClient.post<Map<String, dynamic>>(
      '/admin/inventory-revisions/$warehouseId/$revisionId/items/zero',
      data: {'product_id': productId, 'variant': variant},
    );
    return RevisionItem.fromJson(response.data!);
  }
}
