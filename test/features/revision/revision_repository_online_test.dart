import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_desktop/core/auth/credential_store.dart';
import 'package:pos_desktop/core/network/api_client.dart';
import 'package:pos_desktop/features/revision/revision_repository.dart';

/// Hand-written fake transport that records the last request it served and
/// returns a canned success response. Mirrors the pattern used in
/// test/features/pos/pos_repository_online_test.dart.
class FakeHttpClientAdapter implements HttpClientAdapter {
  FakeHttpClientAdapter(this.responseBody);

  final Map<String, dynamic> responseBody;
  RequestOptions? lastRequest;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastRequest = options;
    return ResponseBody.fromString(
      jsonEncode(responseBody),
      200,
      headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
    );
  }

  @override
  void close({bool force = false}) {}
}

class FakeSecureStorage implements SecureStorageLike {
  final Map<String, String> _data = {};

  @override
  Future<void> write({required String key, required String? value}) async {
    if (value == null) {
      _data.remove(key);
    } else {
      _data[key] = value;
    }
  }

  @override
  Future<String?> read({required String key}) async => _data[key];

  @override
  Future<void> delete({required String key}) async => _data.remove(key);

  @override
  Future<void> deleteAll() async => _data.clear();
}

({ApiClient client, FakeHttpClientAdapter adapter}) _apiClientReturning(
  Map<String, dynamic> responseBody,
) {
  final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'));
  final adapter = FakeHttpClientAdapter(responseBody);
  dio.httpClientAdapter = adapter;
  final credentialStore = CredentialStore(
    secureStorage: FakeSecureStorage(),
    iterations: 1,
    memoryPowerOf2: 8,
  );
  return (client: ApiClient(dio: dio, credentialStore: credentialStore), adapter: adapter);
}

void main() {
  test(
    'searchProducts() calls GET /admin/warehouses/search-products with source_warehouse_id, '
    'include_out_of_stock=true, and maps products including stock_by_variant',
    () async {
      final fake = _apiClientReturning({
        'products': [
          {
            'id': 1,
            'name': 'Widget',
            'code': 'SKU-1',
            'current_stock': 42,
            'thumbnail': 'widget.jpg',
            'variant_types': ['Red', 'Blue'],
            'stock_by_variant': {'Red': 42, 'Blue': 7},
          },
        ],
      });
      final repository = RevisionRepository(apiClient: fake.client);

      final products = await repository.searchProducts(warehouseId: 5, query: '999999');

      expect(fake.adapter.lastRequest!.path, '/admin/warehouses/search-products');
      expect(fake.adapter.lastRequest!.method, 'GET');
      expect(fake.adapter.lastRequest!.queryParameters, {
        'query': '999999',
        'source_warehouse_id': 5,
        'include_out_of_stock': true,
      });
      expect(products, hasLength(1));
      expect(products.single.id, 1);
      expect(products.single.name, 'Widget');
      expect(products.single.code, 'SKU-1');
      expect(products.single.currentStock, 42);
      expect(products.single.thumbnail, 'widget.jpg');
      expect(products.single.variantTypes, ['Red', 'Blue']);
      expect(products.single.stockByVariant, {'Red': 42, 'Blue': 7});
    },
  );

  test(
    'searchProducts() defaults stockByVariant to an empty map when the response omits it',
    () async {
      final fake = _apiClientReturning({
        'products': [
          {
            'id': 1,
            'name': 'Widget',
            'code': 'SKU-1',
            'current_stock': 42,
            'thumbnail': null,
            'variant_types': <String>[],
          },
        ],
      });
      final repository = RevisionRepository(apiClient: fake.client);

      final products = await repository.searchProducts(warehouseId: 5, query: '999999');

      expect(products.single.stockByVariant, <String, int>{});
    },
  );

  test(
    'listNotIncluded() calls GET /admin/inventory-revisions/{warehouseId}/{revisionId}/not-included and maps products',
    () async {
      final fake = _apiClientReturning({
        'products': [
          {
            'product_id': 1,
            'product_name': 'Widget',
            'product_code': 'SKU-1',
            'product_thumbnail': 'widget.jpg',
            'variant': '',
            'system_qty': 7,
          },
        ],
      });
      final repository = RevisionRepository(apiClient: fake.client);

      final products = await repository.listNotIncluded(warehouseId: 5, revisionId: 9);

      expect(fake.adapter.lastRequest!.path, '/admin/inventory-revisions/5/9/not-included');
      expect(fake.adapter.lastRequest!.method, 'GET');
      expect(products, hasLength(1));
      expect(products.single.productId, 1);
      expect(products.single.productName, 'Widget');
      expect(products.single.productCode, 'SKU-1');
      expect(products.single.productThumbnail, 'widget.jpg');
      expect(products.single.variant, '');
      expect(products.single.systemQty, 7);
    },
  );

  test(
    'addItem() calls POST /admin/inventory-revisions/{warehouseId}/{revisionId}/items and maps the response',
    () async {
      final fake = _apiClientReturning({
        'id': 100,
        'product_name': 'Widget',
        'product_code': 'SKU-1',
        'variant': 'Red',
        'system_qty_snapshot': 7,
        'counted_qty': 5,
      });
      final repository = RevisionRepository(apiClient: fake.client);

      final item = await repository.addItem(
        warehouseId: 5,
        revisionId: 9,
        productId: 1,
        countedQty: 5,
        variant: 'Red',
      );

      expect(fake.adapter.lastRequest!.path, '/admin/inventory-revisions/5/9/items');
      expect(fake.adapter.lastRequest!.method, 'POST');
      expect(fake.adapter.lastRequest!.data, {
        'product_id': 1,
        'counted_qty': 5,
        'variant': 'Red',
      });
      expect(item.id, 100);
      expect(item.productName, 'Widget');
      expect(item.productCode, 'SKU-1');
      expect(item.variant, 'Red');
      expect(item.systemQtySnapshot, 7);
      expect(item.countedQty, 5);
    },
  );

  test(
    'zeroItem() calls POST /admin/inventory-revisions/{warehouseId}/{revisionId}/items/zero and maps the response',
    () async {
      final fake = _apiClientReturning({
        'id': 101,
        'product_name': 'Widget',
        'product_code': 'SKU-1',
        'variant': null,
        'system_qty_snapshot': 3,
        'counted_qty': 0,
      });
      final repository = RevisionRepository(apiClient: fake.client);

      final item = await repository.zeroItem(warehouseId: 5, revisionId: 9, productId: 1);

      expect(fake.adapter.lastRequest!.path, '/admin/inventory-revisions/5/9/items/zero');
      expect(fake.adapter.lastRequest!.method, 'POST');
      expect(fake.adapter.lastRequest!.data, {
        'product_id': 1,
        'variant': null,
      });
      expect(item.id, 101);
      expect(item.countedQty, 0);
      expect(item.variant, isNull);
    },
  );

  test(
    'getRevision() calls GET /admin/inventory-revisions/{warehouseId}/{revisionId} and maps existing items',
    () async {
      final fake = _apiClientReturning({
        'id': 9,
        'warehouse_id': 5,
        'status': 'draft',
        'items': [
          {
            'id': 100,
            'product_name': 'Widget',
            'product_code': 'SKU-1',
            'variant': 'Red',
            'system_qty_snapshot': 7,
            'counted_qty': 5,
          },
        ],
      });
      final repository = RevisionRepository(apiClient: fake.client);

      final items = await repository.getRevision(warehouseId: 5, revisionId: 9);

      expect(fake.adapter.lastRequest!.path, '/admin/inventory-revisions/5/9');
      expect(fake.adapter.lastRequest!.method, 'GET');
      expect(items, hasLength(1));
      expect(items.single.id, 100);
      expect(items.single.productName, 'Widget');
      expect(items.single.productCode, 'SKU-1');
      expect(items.single.variant, 'Red');
      expect(items.single.systemQtySnapshot, 7);
      expect(items.single.countedQty, 5);
    },
  );
}
