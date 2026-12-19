import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_desktop/core/auth/credential_store.dart';
import 'package:pos_desktop/core/connectivity/connectivity_service.dart';
import 'package:pos_desktop/core/db/app_database.dart';
import 'package:pos_desktop/core/db/local_store.dart';
import 'package:pos_desktop/core/network/api_client.dart';
import 'package:pos_desktop/features/catalog/catalog_sync_service.dart';
import 'package:pos_desktop/features/shift/offline_payout.dart';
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

void main() {
  group('computeOfflinePayout (port of _compute_due, docs 14.4)', () {
    final start = DateTime.utc(2026, 12, 20, 8);

    test('hourly: hours worked x rate + commission by the reached tier, total rounded up to 50 into the wage', () {
      final e = computeOfflinePayout(
        now: start.add(const Duration(hours: 2, minutes: 3)),
        shiftStartedAt: start,
        firstShiftToday: true,
        settings: const WageSettings(mode: 'hourly', hourlyWage: 1000),
        todaySales: 16010,
        tiers: const [CommissionTier(0, 3), CommissionTier(15000, 5)],
      );
      expect(e.applicablePercent, 5);
      expect(e.commissionAmount, 800.5);
      // wage 2050 + 800.5 = 2850.5 -> 2900, the 49.5 goes to the wage
      expect(e.totalAmount, 2900);
      expect(e.wageAmount, 2099.5);
      expect(e.approximate, isFalse);
    });

    test('per_shift pays the fixed amount whatever the hours', () {
      final e = computeOfflinePayout(
        now: start.add(const Duration(minutes: 20)),
        shiftStartedAt: start,
        firstShiftToday: true,
        settings: const WageSettings(mode: 'per_shift', shiftWage: 6000, hourlyWage: 999),
        todaySales: 0,
        tiers: const [CommissionTier(0, 3)],
      );
      expect(e.wageAmount, 6000);
      expect(e.totalAmount, 6000);
    });

    test('not the first shift today: no wage, only commission; already paid today is subtracted', () {
      final e = computeOfflinePayout(
        now: start.add(const Duration(hours: 5)),
        shiftStartedAt: start,
        firstShiftToday: false,
        settings: const WageSettings(mode: 'per_shift', shiftWage: 6000),
        todaySales: 20000,
        tiers: const [CommissionTier(0, 3)],
        paidWage: 6000,
        paidCommission: 450,
      );
      expect(e.wageAmount, 0);
      expect(e.commissionAmount, 150); // 600 - 450
      expect(e.totalAmount, 150);
    });

    test('unknown wage settings / scale: last server figures are used and it is marked approximate', () {
      final e = computeOfflinePayout(
        now: start,
        firstShiftToday: true,
        fallbackWage: 3000,
        todaySales: 10000,
        fallbackPercent: 2,
      );
      expect(e.wageAmount, 3000);
      expect(e.totalAmount, 3200); // 3000 + 200, already a multiple of 50
      expect(e.commissionAmount, 200);
      expect(e.approximate, isTrue);
    });

    test('nothing due -> 0, no rounding up to 50', () {
      final e = computeOfflinePayout(now: start, firstShiftToday: false, todaySales: 0, tiers: const [CommissionTier(0, 3)]);
      expect(e.totalAmount, 0);
      expect(e.wageAmount, 0);
    });

    test('wage settings are read from a shift dict (snapshots) or a profile, only with a wage mode', () {
      final fromShift = WageSettings.fromServer(
          {'id': 1, 'wage_mode_snapshot': 'per_shift', 'shift_wage_snapshot': 5000, 'hourly_wage_snapshot': 0});
      expect(fromShift!.perShift, isTrue);
      expect(fromShift.shiftWage, 5000);
      final fromProfile = WageSettings.fromServer({'admin': {'wage_mode': 'hourly', 'hourly_wage': 1200}});
      expect(fromProfile!.hourlyWage, 1200);
      expect(WageSettings.fromServer({'hourly_wage_snapshot': 1000}), isNull);
      expect(CommissionTier.listFromServer({'tiers': [{'min_sales_amount': 10000, 'percent': 5}, {'min_sales_amount': 0, 'percent': 3}]})!
          .map((t) => t.percent), [3, 5]);
    });
  });

  group('ShiftController without the server', () {
    late AppDatabase db;
    late SyncEngine sync;
    late ShiftController controller;
    late OfflinePayoutStore payoutStore;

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
      payoutStore = OfflinePayoutStore(LocalStore(db));
      controller = ShiftController(
        repository: ShiftRepository(apiClient: api),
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

    Future<void> sale(String id, double price, int qty, DateTime at) => db.into(db.outboxSale).insert(
          OutboxSaleCompanion.insert(
            clientActionId: id,
            payloadJson: jsonEncode({
              'cart': {
                'items': [
                  {'product_id': 1, 'quantity': qty, 'unit_price': price},
                ],
              },
            }),
            createdAt: at,
            adminId: const Value(7),
          ),
        );

    test('estimate = last server figures + sales not yet counted by the server; payout is queued after the end', () async {
      final started = DateTime.utc(2026, 12, 20, 8);
      final now = DateTime.utc(2026, 12, 20, 10, 3);
      // Last time the server was reachable (09:00): 10 000 of sales, 3 %.
      await payoutStore.saveServerFigures(
        7,
        const ShiftStatus(open: true, todaySales: 10000, todayWage: 1000, applicablePercent: 3),
        DateTime.utc(2026, 12, 20, 9),
      );
      await payoutStore.saveTiers(7, const [CommissionTier(0, 3), CommissionTier(15000, 5)]);
      await payoutStore.recordShiftStart(7, started);
      // Synced after 09:00 (not in the server figures) + still queued; yesterday's doesn't count.
      await payoutStore.recordSyncedSales(7, [(amount: 2000.0, createdAt: DateTime.utc(2026, 12, 20, 9, 30))],
          DateTime.utc(2026, 12, 20, 9, 31));
      await sale('a', 2000, 2, DateTime.utc(2026, 12, 20, 9, 50)); // 4000
      await sale('b', 10, 1, DateTime.utc(2026, 12, 20, 10)); // 10
      await sale('old', 5000, 1, DateTime.utc(2026, 12, 19, 15));

      final estimate = await controller.estimateOfflinePayout(
        shiftStartedAt: started,
        shiftSettings: const WageSettings(mode: 'hourly', hourlyWage: 1000),
        now: now,
      );
      expect(estimate!.todaySales, 16010);
      expect(estimate.applicablePercent, 5);
      expect(estimate.commissionAmount, 800.5);
      expect(estimate.totalAmount, 2900);

      await sync.enqueueShiftEvent(adminId: 7, type: 'end', occurredAt: now.subtract(const Duration(seconds: 5)));
      await controller.payOutOffline(estimate);
      final events = await (db.select(db.outboxShiftEvent)).get();
      expect(events.map((e) => e.type), ['end', 'finish']);
      expect(jsonDecode(events.last.payloadJson!)['total_amount'], 2900);

      // A second payout the same day only gets what's new.
      final paid = await payoutStore.paidOn(7, now);
      expect(paid.wage, estimate.wageAmount);
      expect(paid.commission, 800.5);
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });

    test('a second shift of the day gets no wage', () async {
      final first = DateTime.utc(2026, 12, 20, 6);
      final second = DateTime.utc(2026, 12, 20, 12);
      await payoutStore.recordShiftStart(7, first);
      await payoutStore.recordShiftStart(7, second);
      await payoutStore.saveTiers(7, const [CommissionTier(0, 3)]);
      final estimate = await controller.estimateOfflinePayout(
        shiftStartedAt: second,
        shiftSettings: const WageSettings(mode: 'per_shift', shiftWage: 6000),
        now: DateTime.utc(2026, 12, 20, 14),
      );
      expect(estimate!.wageAmount, 0);
    });
  });
}
