import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_desktop/core/auth/credential_store.dart';
import 'package:pos_desktop/core/connectivity/connectivity_service.dart';
import 'package:pos_desktop/core/db/app_database.dart';
import 'package:pos_desktop/core/db/local_store.dart';
import 'package:pos_desktop/core/network/api_client.dart';
import 'package:pos_desktop/features/catalog/catalog_sync_service.dart';
import 'package:pos_desktop/features/shift/shift_bar.dart';
import 'package:pos_desktop/features/shift/shift_repository.dart';
import 'package:pos_desktop/features/sync/sync_engine.dart';

class _Storage implements SecureStorageLike {
  final _d = <String, String>{};
  @override
  Future<void> write({required String key, required String? value}) async =>
      value == null ? _d.remove(key) : _d[key] = value;
  @override
  Future<String?> read({required String key}) async => _d[key];
  @override
  Future<void> delete({required String key}) async => _d.remove(key);
  @override
  Future<void> deleteAll() async => _d.clear();
}

class _Offline implements ConnectivitySource {
  @override
  Future<List<ConnectivityResult>> checkConnectivity() async => [ConnectivityResult.none];
  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged => const Stream.empty();
}

/// Every request fails as "no connection".
class _NoServer extends ShiftRepository {
  _NoServer(ApiClient api) : super(apiClient: api);
  DioException _down() => DioException(requestOptions: RequestOptions(), type: DioExceptionType.connectionError);
  @override
  Future<ShiftStatus> status() async => throw _down();
  @override
  Future<void> start({int? warehouseId, double? actualCash}) async => throw _down();
  @override
  Future<void> end() async => throw _down();
  @override
  Future<void> recordActualCash(double actualCash) async => throw _down();
}

class _Online implements ConnectivitySource {
  @override
  Future<List<ConnectivityResult>> checkConnectivity() async => [ConnectivityResult.wifi];
  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged => const Stream.empty();
}

/// Server reachable; records the counts sent to `record-actual-cash`.
class _CountingServer extends ShiftRepository {
  _CountingServer(ApiClient api) : super(apiClient: api);
  final sent = <double>[];
  @override
  Future<void> recordActualCash(double actualCash) async => sent.add(actualCash);
}

void main() {
  late AppDatabase db;
  late SyncEngine sync;
  late ShiftController Function() controller;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    final api = ApiClient(
      dio: Dio(),
      credentialStore: CredentialStore(secureStorage: _Storage(), iterations: 1, memoryPowerOf2: 8),
    );
    final connectivity = ConnectivityService(connectivitySource: _Offline());
    sync = SyncEngine(
      connectivityService: connectivity,
      apiClient: api,
      db: db,
      catalogSyncService: CatalogSyncService(apiClient: api, db: db),
    );
    // A fresh controller = what the app builds after a restart.
    controller = () => ShiftController(
          repository: _NoServer(api),
          syncEngine: sync,
          store: LocalStore(db),
          connectivity: connectivity,
          adminId: 7,
        );
  });

  tearDown(() async {
    await sync.dispose();
    await db.close();
  });

  test('shift can be started and ended without the server; state and queue survive a restart', () async {
    final first = controller();
    await first.refresh();
    expect(first.status.open, isFalse);
    expect(first.blocksSales, isTrue);

    await first.start(warehouseId: 3, warehouseName: 'Склад 1', actualCash: 12000);
    expect(first.status.open, isTrue);
    expect(first.isLocal, isTrue);
    expect(first.blocksSales, isFalse);

    // App restarted while still offline.
    final second = controller();
    await second.refresh();
    expect(second.status.open, isTrue);
    expect(second.status.warehouseName, 'Склад 1');
    expect(second.status.startedAt, isNotNull);

    expect(await second.end(), isFalse); // closed locally, not on the server
    expect(second.status.open, isFalse);

    // Counted cash reported only AFTER the payout now (docs §18) - `end`
    // itself never carries it, so it never gets debited twice.
    await second.recordActualCash(11500.5);

    final events = await db.select(db.outboxShiftEvent).get();
    expect(events.map((e) => e.type), ['start', 'end', 'actual_cash']);
    expect(events.first.warehouseId, 3);
    expect(events.map((e) => e.payloadJson), [
      '{"actual_cash":12000.0}',
      null,
      '{"actual_cash":11500.5}',
    ]);
    expect(events.every((e) => e.adminId == 7), isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 50)); // let the background sync attempt finish
  });

  test('a count never overtakes a queued payout or sale: it queues behind them even when online (docs §18)', () async {
    final api = ApiClient(
      dio: Dio(),
      credentialStore: CredentialStore(secureStorage: _Storage(), iterations: 1, memoryPowerOf2: 8),
    );
    final online = ConnectivityService(connectivitySource: _Online());
    final server = _CountingServer(api);
    final shift = ShiftController(
      repository: server,
      syncEngine: sync,
      store: LocalStore(db),
      connectivity: online,
      adminId: 7,
    );

    // Nothing queued -> sent right away; remembered for the next shift start.
    await shift.recordActualCash(30000, warehouseId: 3, countedBy: 'Наталья');
    expect(server.sent, [30000]);
    expect((await LocalStore(db).readMap('cash.shift_end.3'))!['amount'], 30000);

    // An offline payout still queued -> the count waits behind it.
    await sync.enqueueShiftEvent(adminId: 7, type: 'finish', occurredAt: DateTime.now(), payload: {'total_amount': 7000});
    await shift.recordActualCash(23000, warehouseId: 3);
    expect(server.sent, [30000]);
    final events = await db.select(db.outboxShiftEvent).get();
    expect(events.map((e) => e.type), ['finish', 'actual_cash']);
    expect(events.last.payloadJson, '{"actual_cash":23000.0}');
  });
}
