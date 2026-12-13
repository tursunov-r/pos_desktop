import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_desktop/core/auth/credential_store.dart';
import 'package:pos_desktop/core/db/app_database.dart';
import 'package:pos_desktop/core/network/api_client.dart';
import 'package:pos_desktop/features/pos/pos_repository.dart';

/// Minimal in-memory [SecureStorageLike] — only needed to satisfy
/// [CredentialStore]'s constructor; the offline path below never reaches
/// the network, so nothing is ever read from or written to it. Mirrors the
/// pattern used in test/features/pos/pos_repository_online_test.dart.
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
  late PosRepository repository;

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
    repository = PosRepository(apiClient: apiClient, db: db);
  });

  tearDown(() async {
    await db.close();
  });

  test('searchProductOffline() returns an exact code match from ProductCache', () async {
    await db.into(db.productCache).insert(
          ProductCacheCompanion.insert(
            productId: const Value(1),
            code: 'SKU-1',
            name: 'Widget',
            unitPrice: 9.99,
            currentStock: 42,
            tax: 1.5,
            taxModel: 'percent',
            updatedAt: DateTime.utc(2026, 1, 1),
          ),
        );

    final results = await repository.searchProductOffline('SKU-1');

    expect(results, hasLength(1));
    expect(results.single.id, 1);
    expect(results.single.code, 'SKU-1');
    expect(results.single.name, 'Widget');
    expect(results.single.thumbnail, isNull);
    expect(results.single.unitPrice, 9.99);
    expect(results.single.currentStock, 42);
    expect(results.single.tax, 1.5);
    expect(results.single.taxModel, 'percent');
  });

  test('searchProductOffline() falls back to a name/code LIKE search when no exact code matches', () async {
    await db.into(db.productCache).insert(
          ProductCacheCompanion.insert(
            productId: const Value(2),
            code: 'SKU-2',
            name: 'Red Widget',
            unitPrice: 5.0,
            currentStock: 10,
            tax: 0,
            taxModel: 'flat',
            updatedAt: DateTime.utc(2026, 1, 1),
          ),
        );

    final results = await repository.searchProductOffline('widget');

    expect(results, hasLength(1));
    expect(results.single.id, 2);
  });

  test('searchProductOffline() does not apply any additional eligibility filtering beyond ProductCache rows '
      '— it trusts whatever the cache already contains (filtered at populate-time by Task 14/CatalogSyncService)',
      () async {
    // Zero stock, zero tax — would commonly be excluded by an "eligible
    // for sale" filter, but searchProductOffline must still return it since
    // ProductCache itself is the only place that filter should ever live.
    await db.into(db.productCache).insert(
          ProductCacheCompanion.insert(
            productId: const Value(3),
            code: 'SKU-3',
            name: 'Out of stock gadget',
            unitPrice: 1.0,
            currentStock: 0,
            tax: 0,
            taxModel: 'flat',
            updatedAt: DateTime.utc(2026, 1, 1),
          ),
        );

    final results = await repository.searchProductOffline('SKU-3');

    expect(results, hasLength(1));
    expect(results.single.currentStock, 0);
  });

  test('placeOrderOffline() writes exactly one OutboxSale row with a fresh clientActionId and null syncedAt',
      () async {
    final cart = {
      'items': [
        {'product_id': 1, 'name': 'Widget', 'quantity': 2, 'unit_price': 9.99},
      ],
    };

    await repository.placeOrderOffline(cart, paidAmount: 19.98);

    final rows = await db.select(db.outboxSale).get();
    expect(rows, hasLength(1));
    final row = rows.single;
    expect(row.clientActionId, isNotEmpty);
    expect(row.syncedAt, isNull);
    expect(row.orderId, isNull);
    expect(jsonDecode(row.payloadJson), {
      'cart': cart,
      'paid_amount': 19.98,
      'payment_method': 'cash_on_delivery',
      'cash_amount': null,
      'card_amount': null,
      'change_amount': 0,
    });
  });

  test('adjustStock: shows the shift warehouse stock (per variant) minus not-yet-synced sales', () async {
    await db.into(db.warehouseStockCache).insert(WarehouseStockCacheCompanion.insert(
          warehouseId: 3, productId: 1, variant: '', systemQty: 7, productName: 'A', productCode: 'a'));
    await db.into(db.warehouseStockCache).insert(WarehouseStockCacheCompanion.insert(
          warehouseId: 3, productId: 2, variant: 'S', systemQty: 4, productName: 'B', productCode: 'b'));
    await db.into(db.warehouseStockCache).insert(WarehouseStockCacheCompanion.insert(
          warehouseId: 3, productId: 2, variant: 'M', systemQty: 6, productName: 'B', productCode: 'b'));
    await repository.placeOrderOffline({
      'items': [
        {'product_id': 1, 'variant': null, 'quantity': 2, 'unit_price': 1},
        {'product_id': 2, 'variant': 'M', 'quantity': 1, 'unit_price': 1},
      ],
    });

    const a = PosProduct(
        id: 1, name: 'A', code: 'a', thumbnail: null, unitPrice: 1, currentStock: 100, tax: 0, taxModel: 'exclude', variation: null);
    const b = PosProduct(
        id: 2, name: 'B', code: 'b', thumbnail: null, unitPrice: 1, currentStock: 100, tax: 0, taxModel: 'exclude',
        variation: [
          {'type': 'S', 'qty': 50},
          {'type': 'M', 'qty': 50},
        ]);
    const c = PosProduct(
        id: 9, name: 'C', code: 'c', thumbnail: null, unitPrice: 1, currentStock: 12, tax: 0, taxModel: 'exclude', variation: null);

    final out = await repository.adjustStock([a, b, c], warehouseId: 3);

    expect(out[0].currentStock, 5); // 7 in warehouse - 2 sold offline
    expect(out[1].currentStock, 9); // 4 + 6 - 1
    expect(out[1].inStockVariants.map((v) => (v.type, v.qty)), [('S', 4), ('M', 5)]);
    expect(out[2].currentStock, 12); // not in the warehouse cache: as given
  });

  test('searchProductOffline(): Cyrillic, case-insensitive, every word must match', () async {
    for (final (id, name) in [(1, 'Набор кубиков АБВ'), (2, 'Набор фломастеров'), (3, 'Мяч резиновый')]) {
      await db.into(db.productCache).insert(ProductCacheCompanion.insert(
            productId: Value(id),
            code: 'C$id',
            name: name,
            unitPrice: 100,
            currentStock: 1,
            tax: 0,
            taxModel: 'exclude',
            updatedAt: DateTime.utc(2026, 1, 1),
          ));
    }
    expect((await repository.searchProductOffline('набор')).map((p) => p.id), [1, 2]);
    expect((await repository.searchProductOffline('НАБОР абв')).map((p) => p.id), [1]);
    expect((await repository.searchProductOffline('мЯч')).map((p) => p.id), [3]);
    expect(await repository.searchProductOffline('самокат'), isEmpty);
  });
}
