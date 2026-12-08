import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/db/app_database.dart';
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
  RevisionRepository({required ApiClient apiClient, AppDatabase? db})
      : _apiClient = apiClient,
        _db = db;

  final ApiClient _apiClient;
  final AppDatabase? _db;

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

  /// Local-cache search used when offline: exact `productCode` match first
  /// (barcode scans are exact), falling back to a case-insensitive
  /// `productName`/`productCode` LIKE for manual text search — same
  /// exact-then-fallback shape as `PosRepository.searchProductOffline`.
  /// Scoped to [warehouseId] since `WarehouseStockCache` holds rows for
  /// every warehouse synced locally. Each row IS already scoped to one
  /// variant, so it maps onto [RevisionSearchProduct] with a single-entry
  /// `stockByVariant` — letting the screen reuse the exact same search-tab
  /// UI and default-quantity logic as the online path.
  Future<List<RevisionSearchProduct>> searchProductsOffline({
    required int warehouseId,
    required String query,
  }) async {
    final db = _db!;
    final exactMatches = await (db.select(db.warehouseStockCache)
          ..where((t) => t.warehouseId.equals(warehouseId) & t.productCode.equals(query)))
        .get();
    final rows = exactMatches.isNotEmpty
        ? exactMatches
        : await (db.select(db.warehouseStockCache)
              ..where((t) =>
                  t.warehouseId.equals(warehouseId) &
                  (t.productName.like('%$query%') | t.productCode.like('%$query%'))))
            .get();
    return rows.map(_revisionSearchProductFromCacheRow).toList();
  }

  RevisionSearchProduct _revisionSearchProductFromCacheRow(WarehouseStockCacheData row) =>
      RevisionSearchProduct(
        id: row.productId,
        name: row.productName,
        code: row.productCode,
        currentStock: row.systemQty,
        thumbnail: null,
        variantTypes: row.variant.isEmpty ? const [] : [row.variant],
        stockByVariant: {row.variant: row.systemQty},
      );

  /// Queues a count made while offline: writes exactly one
  /// `OutboxRevisionItem` row with a fresh idempotency key. The payload
  /// shape (`product_id`/`variant`/`counted_qty`) matches what the real
  /// `add_revision_item`/`zero_revision_item` endpoints need, so a future
  /// sync engine can submit it as-is.
  Future<void> addCountOffline({
    required int warehouseId,
    required int revisionId,
    required int productId,
    required String? variant,
    required int countedQty,
  }) async {
    final db = _db!;
    await db.into(db.outboxRevisionItem).insert(
          OutboxRevisionItemCompanion.insert(
            clientActionId: const Uuid().v4(),
            warehouseId: warehouseId,
            revisionId: revisionId,
            payloadJson: jsonEncode({
              'product_id': productId,
              'variant': variant,
              'counted_qty': countedQty,
            }),
            createdAt: DateTime.now(),
          ),
        );
  }
}
