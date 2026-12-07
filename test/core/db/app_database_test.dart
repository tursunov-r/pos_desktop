import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_desktop/core/db/app_database.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  test('ProductCache row round-trips', () async {
    final updatedAt = DateTime.utc(2026, 12, 8, 10, 30);
    await db.into(db.productCache).insert(
          ProductCacheCompanion.insert(
            productId: const Value(1),
            code: 'SKU-1',
            name: 'Widget',
            unitPrice: 9.99,
            currentStock: 42,
            tax: 1.5,
            taxModel: 'percent',
            variation: const Value('red'),
            updatedAt: updatedAt,
          ),
        );

    final rows = await db.select(db.productCache).get();

    expect(rows, hasLength(1));
    final row = rows.single;
    expect(row.productId, 1);
    expect(row.code, 'SKU-1');
    expect(row.name, 'Widget');
    expect(row.unitPrice, 9.99);
    expect(row.currentStock, 42);
    expect(row.tax, 1.5);
    expect(row.taxModel, 'percent');
    expect(row.variation, 'red');
    expect(row.updatedAt.isAtSameMomentAs(updatedAt), isTrue);
  });

  test('WarehouseStockCache row round-trips', () async {
    await db.into(db.warehouseStockCache).insert(
          WarehouseStockCacheCompanion.insert(
            warehouseId: 1,
            productId: 2,
            variant: 'blue',
            systemQty: 10,
            productName: 'Gadget',
            productCode: 'SKU-2',
          ),
        );

    final rows = await db.select(db.warehouseStockCache).get();

    expect(rows, hasLength(1));
    final row = rows.single;
    expect(row.warehouseId, 1);
    expect(row.productId, 2);
    expect(row.variant, 'blue');
    expect(row.systemQty, 10);
    expect(row.productName, 'Gadget');
    expect(row.productCode, 'SKU-2');
  });

  test('OutboxSale row round-trips, including defaults and nullable fields', () async {
    final createdAt = DateTime.utc(2026, 12, 8, 11);
    await db.into(db.outboxSale).insert(
          OutboxSaleCompanion.insert(
            clientActionId: 'action-1',
            payloadJson: '{"total":10}',
            createdAt: createdAt,
          ),
        );

    final rows = await db.select(db.outboxSale).get();

    expect(rows, hasLength(1));
    final row = rows.single;
    expect(row.clientActionId, 'action-1');
    expect(row.payloadJson, '{"total":10}');
    expect(row.createdAt.isAtSameMomentAs(createdAt), isTrue);
    expect(row.syncedAt, isNull);
    expect(row.orderId, isNull);
    expect(row.needsAttention, isFalse);
  });

  test('OutboxRevisionItem row round-trips', () async {
    final createdAt = DateTime.utc(2026, 12, 8, 12);
    await db.into(db.outboxRevisionItem).insert(
          OutboxRevisionItemCompanion.insert(
            clientActionId: 'revision-1',
            warehouseId: 1,
            revisionId: 7,
            payloadJson: '{"qty":5}',
            createdAt: createdAt,
          ),
        );

    final rows = await db.select(db.outboxRevisionItem).get();

    expect(rows, hasLength(1));
    final row = rows.single;
    expect(row.clientActionId, 'revision-1');
    expect(row.warehouseId, 1);
    expect(row.revisionId, 7);
    expect(row.payloadJson, '{"qty":5}');
    expect(row.createdAt.isAtSameMomentAs(createdAt), isTrue);
    expect(row.syncedAt, isNull);
  });
}
