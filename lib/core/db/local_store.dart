import 'dart:convert';

import 'app_database.dart';

/// JSON key/value storage on top of the [LocalKv] table - for small bits of
/// state that must survive a restart while the server is unreachable (the
/// in-progress offline cart, the last known shift, cached warehouses...).
class LocalStore {
  LocalStore(this._db);

  final AppDatabase _db;

  Future<Object?> read(String key) async {
    final row = await (_db.select(_db.localKv)..where((t) => t.key.equals(key))).getSingleOrNull();
    if (row == null) return null;
    try {
      return jsonDecode(row.value);
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> readMap(String key) async {
    final value = await read(key);
    return value is Map ? value.cast<String, dynamic>() : null;
  }

  Future<List<dynamic>?> readList(String key) async {
    final value = await read(key);
    return value is List ? value : null;
  }

  Future<void> write(String key, Object? value) async {
    if (value == null) return remove(key);
    await _db.into(_db.localKv).insertOnConflictUpdate(LocalKvCompanion.insert(key: key, value: jsonEncode(value)));
  }

  Future<void> remove(String key) async {
    await (_db.delete(_db.localKv)..where((t) => t.key.equals(key))).go();
  }
}
