import 'package:drift/drift.dart';

/// Offline cache of catalog products, refreshed whenever the device is
/// online so the POS can look up price/stock/tax while offline.
class ProductCache extends Table {
  IntColumn get productId => integer()();
  TextColumn get code => text()();
  TextColumn get name => text()();
  RealColumn get unitPrice => real()();
  IntColumn get currentStock => integer()();
  RealColumn get tax => real()();
  TextColumn get taxModel => text()();
  TextColumn get variation => text().nullable()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {productId};
}

/// Offline cache of per-warehouse stock quantities, used by the stock
/// revision flow to show the system quantity to compare against a count.
class WarehouseStockCache extends Table {
  IntColumn get warehouseId => integer()();
  IntColumn get productId => integer()();
  TextColumn get variant => text()();
  IntColumn get systemQty => integer()();
  TextColumn get productName => text()();
  TextColumn get productCode => text()();

  @override
  Set<Column> get primaryKey => {warehouseId, productId, variant};
}

/// Queue of sales made while offline, replayed to the server once
/// connectivity returns. `clientActionId` is the idempotency key the server
/// uses to dedupe retries.
class OutboxSale extends Table {
  TextColumn get clientActionId => text()();
  TextColumn get payloadJson => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get syncedAt => dateTime().nullable()();
  IntColumn get orderId => integer().nullable()();
  BoolColumn get needsAttention =>
      boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {clientActionId};
}

/// Queue of stock-revision line items made while offline, replayed the same
/// way as [OutboxSale].
class OutboxRevisionItem extends Table {
  TextColumn get clientActionId => text()();
  IntColumn get warehouseId => integer()();
  IntColumn get revisionId => integer()();
  TextColumn get payloadJson => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get syncedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {clientActionId};
}
