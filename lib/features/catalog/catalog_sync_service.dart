import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/db/app_database.dart';
import '../../core/network/api_client.dart';

/// Pulls the two offline-catalog endpoints into the local cache so the POS
/// can look up price/stock/tax while offline. Each refresh is a full
/// replace, not a merge: rows no longer present on the server are dropped.
class CatalogSyncService {
  CatalogSyncService({required ApiClient apiClient, required AppDatabase db})
      : _apiClient = apiClient,
        _db = db;

  final ApiClient _apiClient;
  final AppDatabase _db;

  Future<void> refreshProductCatalog() async {
    final response =
        await _apiClient.get<Map<String, dynamic>>('/admin/products/offline-catalog');
    final products = (response.data!['products'] as List).cast<Map<String, dynamic>>();

    await _db.batch((batch) {
      batch.deleteAll(_db.productCache);
      batch.insertAll(
        _db.productCache,
        products.map((product) {
          final variation = product['variation'];
          return ProductCacheCompanion.insert(
            productId: Value(product['id'] as int),
            code: product['code'] as String,
            name: product['name'] as String,
            unitPrice: (product['unit_price'] as num).toDouble(),
            currentStock: product['current_stock'] as int,
            tax: (product['tax'] as num).toDouble(),
            taxModel: product['tax_model'] as String,
            variation: Value(
              variation == null ? null : (variation is String ? variation : jsonEncode(variation)),
            ),
            updatedAt: DateTime.parse(product['updated_at'] as String),
          );
        }),
      );
    });
  }

  Future<void> refreshWarehouseCatalog(int warehouseId) async {
    final response = await _apiClient
        .get<Map<String, dynamic>>('/admin/warehouses/$warehouseId/offline-catalog');
    final products = (response.data!['products'] as List).cast<Map<String, dynamic>>();

    await _db.batch((batch) {
      batch.deleteWhere(_db.warehouseStockCache, (t) => t.warehouseId.equals(warehouseId));
      batch.insertAll(
        _db.warehouseStockCache,
        products.map(
          (product) => WarehouseStockCacheCompanion.insert(
            warehouseId: warehouseId,
            productId: product['product_id'] as int,
            variant: product['variant'] as String,
            systemQty: product['system_qty'] as int,
            productName: product['product_name'] as String,
            productCode: product['product_code'] as String,
          ),
        ),
      );
    });
  }
}
