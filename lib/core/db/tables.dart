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

  /// Who made the sale - it's replayed with THAT admin's session, so it is
  /// attributed (and lands in the cash register of their shift) correctly
  /// even if another employee is logged in when the sync happens. Null for
  /// rows queued before schema v2 (synced as whoever is logged in).
  IntColumn get adminId => integer().nullable()();

  /// Last server/network error for this row, shown in the sync status.
  TextColumn get lastError => text().nullable()();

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

/// Shift start/end done while the server was unreachable. Replayed in
/// chronological order together with [OutboxSale] rows of the same admin
/// (a sale has to reach the server while its shift is open there).
class OutboxShiftEvent extends Table {
  TextColumn get clientActionId => text()();
  IntColumn get adminId => integer()();

  /// 'start' | 'end' | 'finish' (payout: `finish-work` with the offline
  /// estimate in [payloadJson])
  TextColumn get type => text()();
  IntColumn get warehouseId => integer().nullable()();

  /// When it really happened on the terminal (sent as `occurred_at`).
  DateTimeColumn get occurredAt => dateTime()();
  DateTimeColumn get syncedAt => dateTime().nullable()();
  TextColumn get lastError => text().nullable()();

  /// Extra data of the event (the offline payout estimate of a 'finish').
  TextColumn get payloadJson => text().nullable()();

  @override
  Set<Column> get primaryKey => {clientActionId};
}

/// Small local key/value store (JSON values): the in-progress offline cart,
/// the last known shift state, cached warehouse list, etc. - whatever has
/// to survive an app restart while the server is unreachable.
class LocalKv extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}
