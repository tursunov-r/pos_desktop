import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_desktop/core/db/app_database.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test('a v2 database (installed 1.0.x) upgrades to v3 and keeps queued shift events', () async {
    final raw = sqlite3.openInMemory();
    // outbox_shift_event as schema v2 created it (no payload_json).
    raw.execute('''
      CREATE TABLE outbox_shift_event (
        client_action_id TEXT NOT NULL PRIMARY KEY, admin_id INTEGER NOT NULL, type TEXT NOT NULL,
        warehouse_id INTEGER NULL, occurred_at INTEGER NOT NULL, synced_at INTEGER NULL, last_error TEXT NULL);
      INSERT INTO outbox_shift_event (client_action_id, admin_id, type, occurred_at) VALUES ('e1', 7, 'end', 1766200000);
      PRAGMA user_version = 2;
    ''');
    final db = AppDatabase(NativeDatabase.opened(raw));
    final rows = await db.select(db.outboxShiftEvent).get();
    expect(rows.single.clientActionId, 'e1');
    expect(rows.single.payloadJson, isNull);
    await db.into(db.outboxShiftEvent).insert(OutboxShiftEventCompanion.insert(
          clientActionId: 'e2',
          adminId: 7,
          type: 'finish',
          occurredAt: DateTime.utc(2026, 12, 20),
          payloadJson: const Value('{"total_amount": 100}'),
        ));
    expect((await db.select(db.outboxShiftEvent).get()).length, 2);
    await db.close();
  });
}
