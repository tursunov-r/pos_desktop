import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_desktop/core/auth/credential_store.dart';
import 'package:pos_desktop/core/db/app_database.dart';
import 'package:pos_desktop/core/network/api_client.dart';
import 'package:pos_desktop/features/catalog/catalog_sync_service.dart';

/// Hand-written fake transport: returns a canned success response for
/// whichever request path the test cares about. Mirrors the pattern used in
/// test/core/auth/auth_repository_test.dart (no mocking library in this repo).
class FakeHttpClientAdapter implements HttpClientAdapter {
  FakeHttpClientAdapter(this.responseBody);

  final Map<String, dynamic> responseBody;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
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

ApiClient _apiClientReturning(Map<String, dynamic> responseBody) {
  final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'));
  dio.httpClientAdapter = FakeHttpClientAdapter(responseBody);
  final credentialStore = CredentialStore(
    secureStorage: FakeSecureStorage(),
    iterations: 1,
    memoryPowerOf2: 8,
  );
  return ApiClient(dio: dio, credentialStore: credentialStore);
}

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  test('refreshProductCatalog() replaces productCache with the server response', () async {
    await db.into(db.productCache).insert(
          ProductCacheCompanion.insert(
            productId: const Value(999),
            code: 'STALE',
            name: 'Stale product',
            unitPrice: 1.0,
            currentStock: 1,
            tax: 0,
            taxModel: 'percent',
            updatedAt: DateTime.utc(2020, 1, 1),
          ),
        );

    final apiClient = _apiClientReturning({
      'products': [
        {
          'id': 1,
          'code': 'SKU-1',
          'name': 'Widget',
          'unit_price': 9.99,
          'current_stock': 42,
          'tax': 1.5,
          'tax_model': 'percent',
          'variation': null,
          'updated_at': '2026-12-08T10:30:00.000Z',
        },
        {
          'id': 2,
          'code': 'SKU-2',
          'name': 'Gadget',
          'unit_price': 19.5,
          'current_stock': 7,
          'tax': 0.0,
          'tax_model': 'flat',
          'variation': {'color': 'red', 'size': 'M'},
          'updated_at': '2026-12-08T11:00:00.000Z',
        },
      ],
    });
    final service = CatalogSyncService(apiClient: apiClient, db: db);

    await service.refreshProductCatalog();

    final rows = await db.select(db.productCache).get();
    expect(rows, hasLength(2));
    expect(rows.where((r) => r.productId == 999), isEmpty);

    final widget = rows.firstWhere((r) => r.productId == 1);
    expect(widget.code, 'SKU-1');
    expect(widget.name, 'Widget');
    expect(widget.unitPrice, 9.99);
    expect(widget.currentStock, 42);
    expect(widget.tax, 1.5);
    expect(widget.taxModel, 'percent');
    expect(widget.variation, isNull);
    expect(widget.updatedAt.isAtSameMomentAs(DateTime.parse('2026-12-08T10:30:00.000Z')), isTrue);

    final gadget = rows.firstWhere((r) => r.productId == 2);
    expect(gadget.code, 'SKU-2');
    expect(jsonDecode(gadget.variation!), {'color': 'red', 'size': 'M'});
  });

  test('refreshWarehouseCatalog() replaces only the target warehouse rows', () async {
    await db.into(db.warehouseStockCache).insert(
          WarehouseStockCacheCompanion.insert(
            warehouseId: 1,
            productId: 999,
            variant: 'stale',
            systemQty: 1,
            productName: 'Stale',
            productCode: 'STALE',
          ),
        );
    await db.into(db.warehouseStockCache).insert(
          WarehouseStockCacheCompanion.insert(
            warehouseId: 2,
            productId: 5,
            variant: 'default',
            systemQty: 3,
            productName: 'Other warehouse product',
            productCode: 'SKU-5',
          ),
        );

    final apiClient = _apiClientReturning({
      'products': [
        {
          'product_id': 2,
          'variant': 'blue',
          'product_name': 'Gadget',
          'product_code': 'SKU-2',
          'system_qty': 10,
        },
      ],
    });
    final service = CatalogSyncService(apiClient: apiClient, db: db);

    await service.refreshWarehouseCatalog(1);

    final rows = await db.select(db.warehouseStockCache).get();
    expect(rows, hasLength(2));

    final warehouse1Rows = rows.where((r) => r.warehouseId == 1);
    expect(warehouse1Rows, hasLength(1));
    final row = warehouse1Rows.single;
    expect(row.productId, 2);
    expect(row.variant, 'blue');
    expect(row.systemQty, 10);
    expect(row.productName, 'Gadget');
    expect(row.productCode, 'SKU-2');

    final warehouse2Rows = rows.where((r) => r.warehouseId == 2);
    expect(warehouse2Rows, hasLength(1));
    expect(warehouse2Rows.single.productId, 5);
  });
}
