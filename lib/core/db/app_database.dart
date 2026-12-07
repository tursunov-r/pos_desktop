import 'package:drift/drift.dart';

import 'tables.dart';

part 'app_database.g.dart';

/// The POS's local SQLite database: a read-through cache of catalog/stock
/// data for offline lookups, plus an outbox of sales and stock revisions
/// made while offline, synced once connectivity returns.
@DriftDatabase(
  tables: [ProductCache, WarehouseStockCache, OutboxSale, OutboxRevisionItem],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  @override
  int get schemaVersion => 1;
}
