import 'package:drift/drift.dart';

import 'tables.dart';

part 'app_database.g.dart';

/// The POS's local SQLite database: a read-through cache of catalog/stock
/// data for offline lookups, plus an outbox of sales and stock revisions
/// made while offline, synced once connectivity returns.
@DriftDatabase(
  tables: [ProductCache, WarehouseStockCache, OutboxSale, OutboxRevisionItem, OutboxShiftEvent, LocalKv],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => m.createAll(),
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await m.addColumn(outboxSale, outboxSale.adminId);
            await m.addColumn(outboxSale, outboxSale.lastError);
            await m.createTable(outboxShiftEvent);
            await m.createTable(localKv);
          }
          if (from == 2) {
            await m.addColumn(outboxShiftEvent, outboxShiftEvent.payloadJson);
          }
        },
      );
}
