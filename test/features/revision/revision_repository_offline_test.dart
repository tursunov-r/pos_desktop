import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_desktop/core/auth/credential_store.dart';
import 'package:pos_desktop/core/db/app_database.dart';
import 'package:pos_desktop/core/network/api_client.dart';
import 'package:pos_desktop/features/revision/revision_repository.dart';

/// Minimal in-memory [SecureStorageLike] — only needed to satisfy
/// [CredentialStore]'s constructor; the offline path below never reaches
/// the network, so nothing is ever read from or written to it. Mirrors the
/// pattern used in test/features/pos/pos_repository_offline_test.dart.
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

void main() {
  late AppDatabase db;
  late RevisionRepository repository;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    // The offline path never touches the network, so a real ApiClient
    // backed by a real (unused) Dio instance is fine here.
    final apiClient = ApiClient(
      dio: Dio(),
      credentialStore: CredentialStore(
        secureStorage: FakeSecureStorage(),
        iterations: 1,
        memoryPowerOf2: 8,
      ),
    );
    repository = RevisionRepository(apiClient: apiClient, db: db);
  });

  tearDown(() async {
    await db.close();
  });

  test('searchProductsOffline() returns an exact code match from WarehouseStockCache', () async {
    await db.into(db.warehouseStockCache).insert(
          WarehouseStockCacheCompanion.insert(
            warehouseId: 5,
            productId: 1,
            variant: '',
            systemQty: 42,
            productName: 'Widget',
            productCode: 'SKU-1',
          ),
        );

    final results = await repository.searchProductsOffline(warehouseId: 5, query: 'SKU-1');

    expect(results, hasLength(1));
    expect(results.single.id, 1);
    expect(results.single.code, 'SKU-1');
    expect(results.single.name, 'Widget');
    expect(results.single.currentStock, 42);
    expect(results.single.stockByVariant[''], 42);
  });

  test('searchProductsOffline() falls back to a name/code LIKE search when no exact code matches',
      () async {
    await db.into(db.warehouseStockCache).insert(
          WarehouseStockCacheCompanion.insert(
            warehouseId: 5,
            productId: 2,
            variant: '',
            systemQty: 10,
            productName: 'Red Widget',
            productCode: 'SKU-2',
          ),
        );

    final results = await repository.searchProductsOffline(warehouseId: 5, query: 'widget');

    expect(results, hasLength(1));
    expect(results.single.id, 2);
  });

  test('searchProductsOffline() only matches rows scoped to the given warehouseId', () async {
    await db.into(db.warehouseStockCache).insert(
          WarehouseStockCacheCompanion.insert(
            warehouseId: 99,
            productId: 3,
            variant: '',
            systemQty: 7,
            productName: 'Other warehouse widget',
            productCode: 'SKU-3',
          ),
        );

    final results = await repository.searchProductsOffline(warehouseId: 5, query: 'SKU-3');

    expect(results, isEmpty);
  });

  test(
      'addCountOffline() writes exactly one OutboxRevisionItem row with a fresh clientActionId '
      'and null syncedAt',
      () async {
    await repository.addCountOffline(
      warehouseId: 5,
      revisionId: 9,
      productId: 1,
      variant: 'red',
      countedQty: 42,
    );

    final rows = await db.select(db.outboxRevisionItem).get();
    expect(rows, hasLength(1));
    final row = rows.single;
    expect(row.clientActionId, isNotEmpty);
    expect(row.warehouseId, 5);
    expect(row.revisionId, 9);
    expect(row.syncedAt, isNull);
    expect(jsonDecode(row.payloadJson), {
      'product_id': 1,
      'variant': 'red',
      'counted_qty': 42,
    });
  });
}
