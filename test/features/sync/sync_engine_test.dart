import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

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
import 'package:pos_desktop/features/sync/sync_engine.dart';

/// Fake transport that routes canned responses by request path, and can be
/// told to throw for a given path to simulate a network drop mid-request.
/// Mirrors the hand-written-fake pattern used throughout this test suite
/// (e.g. test/features/catalog/catalog_sync_service_test.dart) — no mocking
/// library in this repo.
class FakeHttpClientAdapter implements HttpClientAdapter {
  final Map<String, dynamic> responses = {};
  final Set<String> failingPaths = {};
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (failingPaths.contains(options.path)) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
        error: 'simulated network drop',
      );
    }
    final body = responses[options.path];
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
    );
  }

  @override
  void close({bool force = false}) {}
}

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

/// Fake connectivity stream the test drives directly, instead of going
/// through the real connectivity_plus platform channel.
class FakeConnectivitySource implements ConnectivitySource {
  final _controller = StreamController<List<ConnectivityResult>>.broadcast();

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async => [ConnectivityResult.wifi];

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged => _controller.stream;

  void goOnline() => _controller.add([ConnectivityResult.wifi]);
  void goOffline() => _controller.add([ConnectivityResult.none]);

  void dispose() => _controller.close();
}

void main() {
  late AppDatabase db;
  late FakeHttpClientAdapter adapter;
  late ApiClient apiClient;
  late FakeConnectivitySource connectivitySource;
  late ConnectivityService connectivityService;
  late CatalogSyncService catalogSyncService;
  late SyncEngine syncEngine;
  late CredentialStore credentialStore;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    adapter = FakeHttpClientAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'));
    dio.httpClientAdapter = adapter;
    credentialStore = CredentialStore(
      secureStorage: FakeSecureStorage(),
      iterations: 1,
      memoryPowerOf2: 8,
    );
    apiClient = ApiClient(dio: dio, credentialStore: credentialStore);
    connectivitySource = FakeConnectivitySource();
    connectivityService = ConnectivityService(connectivitySource: connectivitySource);
    catalogSyncService = CatalogSyncService(apiClient: apiClient, db: db);
    // Harmless default responses for the post-drain catalog refresh calls so
    // they don't blow up tests that don't care about them.
    adapter.responses['/admin/products/offline-catalog'] = {'products': []};

    syncEngine = SyncEngine(
      connectivityService: connectivityService,
      apiClient: apiClient,
      db: db,
      catalogSyncService: catalogSyncService,
    );
  });

  tearDown(() async {
    connectivitySource.dispose();
    await syncEngine.dispose();
    await db.close();
  });

  Future<void> insertOutboxSale(String clientActionId) {
    return db.into(db.outboxSale).insert(
          OutboxSaleCompanion.insert(
            clientActionId: clientActionId,
            payloadJson: jsonEncode({
              'cart': {
                'items': [
                  {'product_id': 1, 'name': 'Widget', 'quantity': 2, 'unit_price': 9.99},
                ],
              },
              'paid_amount': 19.98,
            }),
            createdAt: DateTime.utc(2026, 1, 1),
          ),
        );
  }

  test(
      'start() drains OutboxSale rows on reconnect: accepted sales leave the local cache, '
      'a stock-negative one is kept (synced) for the needs-attention banner', () async {
    await insertOutboxSale('action-1');
    await insertOutboxSale('action-2');

    adapter.responses['/admin/pos/sync-offline-sales'] = [
      {
        'client_action_id': 'action-1',
        'order_id': 101,
        'lines': [
          {'product_id': 1, 'variant': null, 'resulting_stock': 5},
        ],
      },
      {
        'client_action_id': 'action-2',
        'order_id': 102,
        'lines': [
          {'product_id': 1, 'variant': null, 'resulting_stock': -3},
        ],
      },
    ];

    await syncEngine.start();
    connectivitySource.goOnline();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await syncEngine.syncNow(); // wait for the drain itself, not a fixed delay

    final rows = await db.select(db.outboxSale).get();
    expect(rows.where((r) => r.clientActionId == 'action-1'), isEmpty);

    final row2 = rows.firstWhere((r) => r.clientActionId == 'action-2');
    expect(row2.syncedAt, isNotNull);
    expect(row2.orderId, 102);
    expect(row2.needsAttention, isTrue);

    final request = adapter.requests.firstWhere((r) => r.path == '/admin/pos/sync-offline-sales');
    final actions = (request.data as Map<String, dynamic>)['actions'] as List;
    expect(actions, hasLength(2));
    final firstAction = actions.first as Map<String, dynamic>;
    expect(firstAction['client_action_id'], 'action-1');
    expect(firstAction['payment_method'], 'cash_on_delivery');
    expect(firstAction['paid_amount'], 19.98);
    final items = firstAction['items'] as List;
    expect(items.single, {
      'product_id': 1,
      'variant': null,
      'quantity': 2,
      'price': 9.99,
      'discount': 0,
      'tax': 0,
      'tax_model': 'exclude',
    });
  });

  test(
      'start() leaves OutboxSale rows unsynced (no crash, no partial update) when the '
      'sync-offline-sales request throws', () async {
    await insertOutboxSale('action-1');
    await insertOutboxSale('action-2');
    adapter.failingPaths.add('/admin/pos/sync-offline-sales');

    await syncEngine.start();
    connectivitySource.goOnline();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await syncEngine.syncNow(); // wait for the drain itself, not a fixed delay

    final rows = await db.select(db.outboxSale).get();
    expect(rows.every((r) => r.syncedAt == null), isTrue);
    expect(rows.every((r) => r.orderId == null), isTrue);
  });

  test('does not mark a row synced when its response entry has an "error" key', () async {
    await insertOutboxSale('action-1');
    adapter.responses['/admin/pos/sync-offline-sales'] = [
      {'client_action_id': 'action-1', 'error': 'offline sale must be cash-only'},
    ];

    await syncEngine.start();
    connectivitySource.goOnline();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await syncEngine.syncNow(); // wait for the drain itself, not a fixed delay

    final row = (await db.select(db.outboxSale).get()).single;
    expect(row.syncedAt, isNull);
    expect(row.orderId, isNull);
  });

  test('groups OutboxRevisionItem rows by (warehouseId, revisionId) into separate POSTs', () async {
    await db.into(db.outboxRevisionItem).insert(
          OutboxRevisionItemCompanion.insert(
            clientActionId: 'rev-a',
            warehouseId: 1,
            revisionId: 10,
            payloadJson: jsonEncode({'product_id': 1, 'variant': null, 'counted_qty': 5}),
            createdAt: DateTime.utc(2026, 1, 1),
          ),
        );
    await db.into(db.outboxRevisionItem).insert(
          OutboxRevisionItemCompanion.insert(
            clientActionId: 'rev-b',
            warehouseId: 2,
            revisionId: 20,
            payloadJson: jsonEncode({'product_id': 2, 'variant': 'red', 'counted_qty': 3}),
            createdAt: DateTime.utc(2026, 1, 1),
          ),
        );

    adapter.responses['/admin/inventory-revisions/1/10/sync-offline-items'] = [
      {'client_action_id': 'rev-a', 'item_id': 500},
    ];
    adapter.responses['/admin/inventory-revisions/2/20/sync-offline-items'] = [
      {'client_action_id': 'rev-b', 'item_id': 501},
    ];
    adapter.responses['/admin/warehouses/1/offline-catalog'] = {'products': []};
    adapter.responses['/admin/warehouses/2/offline-catalog'] = {'products': []};

    await syncEngine.start();
    connectivitySource.goOnline();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await syncEngine.syncNow(); // wait for the drain itself, not a fixed delay

    final rows = await db.select(db.outboxRevisionItem).get();
    expect(rows.every((r) => r.syncedAt != null), isTrue);

    final paths = adapter.requests.map((r) => r.path).toList();
    expect(paths, contains('/admin/inventory-revisions/1/10/sync-offline-items'));
    expect(paths, contains('/admin/inventory-revisions/2/20/sync-offline-items'));
    // Both distinct warehouses touched by the drained revision items get a
    // catalog refresh call.
    expect(paths, contains('/admin/warehouses/1/offline-catalog'));
    expect(paths, contains('/admin/warehouses/2/offline-catalog'));
  });

  test('a failing group leaves only that group unsynced while the other group still syncs', () async {
    await db.into(db.outboxRevisionItem).insert(
          OutboxRevisionItemCompanion.insert(
            clientActionId: 'rev-a',
            warehouseId: 1,
            revisionId: 10,
            payloadJson: jsonEncode({'product_id': 1, 'variant': null, 'counted_qty': 5}),
            createdAt: DateTime.utc(2026, 1, 1),
          ),
        );
    await db.into(db.outboxRevisionItem).insert(
          OutboxRevisionItemCompanion.insert(
            clientActionId: 'rev-b',
            warehouseId: 2,
            revisionId: 20,
            payloadJson: jsonEncode({'product_id': 2, 'variant': 'red', 'counted_qty': 3}),
            createdAt: DateTime.utc(2026, 1, 1),
          ),
        );

    adapter.failingPaths.add('/admin/inventory-revisions/1/10/sync-offline-items');
    adapter.responses['/admin/inventory-revisions/2/20/sync-offline-items'] = [
      {'client_action_id': 'rev-b', 'item_id': 501},
    ];
    adapter.responses['/admin/warehouses/1/offline-catalog'] = {'products': []};
    adapter.responses['/admin/warehouses/2/offline-catalog'] = {'products': []};

    await syncEngine.start();
    connectivitySource.goOnline();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await syncEngine.syncNow(); // wait for the drain itself, not a fixed delay

    final rows = await db.select(db.outboxRevisionItem).get();
    final rowA = rows.firstWhere((r) => r.clientActionId == 'rev-a');
    final rowB = rows.firstWhere((r) => r.clientActionId == 'rev-b');
    expect(rowA.syncedAt, isNull);
    expect(rowB.syncedAt, isNotNull);
  });

  test(
      'start() does not let a catalog-refresh failure escape as an unhandled exception, and '
      'still drops the outbox row that already synced', () async {
    await insertOutboxSale('action-1');
    adapter.responses['/admin/pos/sync-offline-sales'] = [
      {
        'client_action_id': 'action-1',
        'order_id': 101,
        'lines': [
          {'product_id': 1, 'variant': null, 'resulting_stock': 5},
        ],
      },
    ];
    // Outbox POST succeeds, then the post-drain catalog refresh fails
    // (e.g. wifi drops again right after the sale synced).
    adapter.failingPaths.add('/admin/products/offline-catalog');

    await syncEngine.start();
    connectivitySource.goOnline();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await syncEngine.syncNow(); // wait for the drain itself, not a fixed delay

    expect(await db.select(db.outboxSale).get(), isEmpty);
  });

  test(
      'start() drains eagerly when already online, without waiting for an onlineStream '
      'transition (connectivity_plus never emits an initial value on subscribe)', () async {
    await insertOutboxSale('action-1');
    adapter.responses['/admin/pos/sync-offline-sales'] = [
      {
        'client_action_id': 'action-1',
        'order_id': 101,
        'lines': <Map<String, dynamic>>[],
      },
    ];

    // No connectivitySource.goOnline() call here — the fake's
    // checkConnectivity() already reports online, mirroring a device that
    // logged in while already connected and never sees a transition.
    await syncEngine.start();
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(await db.select(db.outboxSale).get(), isEmpty);
    expect(
      adapter.requests.map((r) => r.path),
      contains('/admin/products/offline-catalog'),
    );
  });

  test('pendingCount reflects unsynced rows across both outbox tables', () async {
    await insertOutboxSale('action-1');
    await db.into(db.outboxRevisionItem).insert(
          OutboxRevisionItemCompanion.insert(
            clientActionId: 'rev-a',
            warehouseId: 1,
            revisionId: 10,
            payloadJson: jsonEncode({'product_id': 1, 'variant': null, 'counted_qty': 5}),
            createdAt: DateTime.utc(2026, 1, 1),
          ),
        );

    final counts = <int>[];
    final sub = syncEngine.pendingCount.listen(counts.add);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await sub.cancel();

    expect(counts.last, 2);
  });

  test('offline shift + sales replay in the order they happened: start -> sales -> end', () async {
    await credentialStore.saveAfterPinLogin(adminId: 7, permissions: const [], refreshToken: 'rt');
    final t0 = DateTime(2026, 12, 12, 9);
    await syncEngine.enqueueShiftEvent(
        adminId: 7, type: 'start', warehouseId: 3, occurredAt: t0, payload: {'actual_cash': 12000});
    for (final (id, minutes) in [('s1', 5), ('s2', 10)]) {
      await db.into(db.outboxSale).insert(OutboxSaleCompanion.insert(
            clientActionId: id,
            payloadJson: jsonEncode({
              'cart': {
                'items': [
                  {'product_id': 1, 'name': 'W', 'variant': 'L', 'quantity': 1, 'unit_price': 5},
                ],
              },
              'paid_amount': 5,
            }),
            createdAt: t0.add(Duration(minutes: minutes)),
            adminId: const Value(7),
          ));
    }
    await syncEngine.enqueueShiftEvent(adminId: 7, type: 'end', occurredAt: t0.add(const Duration(hours: 8)));
    adapter.responses['/admin/shifts/start'] = {'id': 1};
    adapter.responses['/admin/shifts/end'] = {'id': 1};
    adapter.responses['/admin/pos/sync-offline-sales'] = [
      {'client_action_id': 's1', 'order_id': 1, 'lines': []},
      {'client_action_id': 's2', 'order_id': 2, 'lines': []},
    ];

    expect(await syncEngine.syncNow(), isTrue);

    final paths = adapter.requests
        .map((r) => r.path)
        .where((p) => p.startsWith('/admin/shifts/') || p == '/admin/pos/sync-offline-sales')
        .toList();
    expect(paths, ['/admin/shifts/start', '/admin/pos/sync-offline-sales', '/admin/shifts/end']);
    final start = adapter.requests.first.data as Map<String, dynamic>;
    expect(start['warehouse_id'], 3);
    expect(start['occurred_at'], t0.toUtc().toIso8601String());
    expect(start['actual_cash'], 12000);
    // No count queued with the end -> no actual_cash sent.
    expect((adapter.requests[2].data as Map).containsKey('actual_cash'), isFalse);
    final sales = adapter.requests[1].data as Map<String, dynamic>;
    expect((sales['actions'] as List).map((a) => a['client_action_id']), ['s1', 's2']);
    expect(((sales['actions'] as List).first['items'] as List).single['variant'], 'L');
    // Everything accepted -> the local cache is empty again.
    expect(await db.select(db.outboxShiftEvent).get(), isEmpty);
    expect(await db.select(db.outboxSale).get(), isEmpty);
    expect(syncEngine.state.value.phase, SyncPhase.idle);
  });

  test('offline payout replays as finish-work with offline_estimate after the end; a different total is kept', () async {
    await credentialStore.saveAfterPinLogin(adminId: 7, permissions: const [], refreshToken: 'rt');
    final t0 = DateTime.utc(2026, 12, 20, 18);
    // Enqueued in reverse order on purpose: the replay order is end -> finish.
    await syncEngine.enqueueShiftEvent(adminId: 7, type: 'finish', occurredAt: t0, payload: {
      'wage_amount': 2099.5,
      'commission_amount': 800.5,
      'total_amount': 2900,
      'computed_at': t0.toIso8601String(),
      'today_sales': 16010,
      'applicable_percent': 5,
    });
    await syncEngine.enqueueShiftEvent(adminId: 7, type: 'end', occurredAt: t0.subtract(const Duration(seconds: 3)));
    adapter.responses['/admin/shifts/end'] = {'id': 1};
    // The server knew a penalty: 500 less.
    adapter.responses['/admin/shifts/finish-work'] = {
      'wage_amount': 2099.5,
      'commission_amount': 300.5,
      'total_amount': 2400,
      'applicable_percent': 5,
    };

    expect(await syncEngine.syncNow(), isTrue);

    final shiftCalls = adapter.requests.where((r) => r.path.startsWith('/admin/shifts/')).toList();
    expect(shiftCalls.map((r) => r.path), ['/admin/shifts/end', '/admin/shifts/finish-work']);
    expect((shiftCalls.last.data as Map)['offline_estimate'], {
      'wage_amount': 2099.5,
      'commission_amount': 800.5,
      'total_amount': 2900.0,
      'computed_at': t0.toIso8601String(),
    });
    expect(await db.select(db.outboxShiftEvent).get(), isEmpty);

    final payoutStore = OfflinePayoutStore(LocalStore(db));
    final corrections = await payoutStore.takeCorrections(7);
    expect(corrections.single.estimate.totalAmount, 2900);
    expect(corrections.single.actualTotal, 2400);
    // "paid today" corrected to what the server really paid (from 0 + diff).
    expect((await payoutStore.paidOn(7, t0)).commission, -500);
  });

  test('counted cash entered offline replays as record-actual-cash, after end/finish (docs §18)', () async {
    await credentialStore.saveAfterPinLogin(adminId: 7, permissions: const [], refreshToken: 'rt');
    final t0 = DateTime.utc(2026, 12, 29, 16);
    // Enqueued out of order on purpose - replay must still go end -> finish
    // -> actual_cash, never actual_cash before finish (that's the bug this
    // fixes: a recount booked before the payout gets debited a second time).
    await syncEngine.enqueueShiftEvent(
      adminId: 7,
      type: 'actual_cash',
      occurredAt: t0.add(const Duration(seconds: 10)),
      payload: {'actual_cash': 37500},
    );
    await syncEngine.enqueueShiftEvent(adminId: 7, type: 'finish', occurredAt: t0.add(const Duration(seconds: 5)));
    await syncEngine.enqueueShiftEvent(adminId: 7, type: 'end', occurredAt: t0);
    adapter.responses['/admin/shifts/end'] = {'id': 1};
    adapter.responses['/admin/shifts/finish-work'] = {
      'wage_amount': 7000,
      'commission_amount': 0,
      'total_amount': 7000,
      'applicable_percent': 0,
    };
    adapter.responses['/admin/shifts/record-actual-cash'] = {'message': 'ok'};

    expect(await syncEngine.syncNow(), isTrue);

    final shiftCalls = adapter.requests.where((r) => r.path.startsWith('/admin/shifts/')).toList();
    expect(shiftCalls.map((r) => r.path),
        ['/admin/shifts/end', '/admin/shifts/finish-work', '/admin/shifts/record-actual-cash']);
    expect((shiftCalls.last.data as Map)['actual_cash'], 37500);
    expect(await db.select(db.outboxShiftEvent).get(), isEmpty);
  });

  test('an end queued by 1.0.7 with a pre-payout count is sent WITHOUT actual_cash (docs §18)', () async {
    await credentialStore.saveAfterPinLogin(adminId: 7, permissions: const [], refreshToken: 'rt');
    await syncEngine.enqueueShiftEvent(
      adminId: 7,
      type: 'end',
      occurredAt: DateTime.utc(2026, 12, 30, 16),
      payload: {'actual_cash': 37500},
    );
    adapter.responses['/admin/shifts/end'] = {'id': 1};

    expect(await syncEngine.syncNow(), isTrue);

    final end = adapter.requests.singleWhere((r) => r.path == '/admin/shifts/end');
    expect((end.data as Map).containsKey('actual_cash'), isFalse);
    expect(await db.select(db.outboxShiftEvent).get(), isEmpty);
  });

  test('no connection: everything stays queued (survives until the server is back)', () async {
    await syncEngine.enqueueShiftEvent(adminId: 7, type: 'start', warehouseId: 3);
    await insertOutboxSale('action-1');
    adapter.failingPaths.addAll(['/admin/shifts/start', '/admin/pos/sync-offline-sales']);

    expect(await syncEngine.syncNow(), isFalse);

    expect(await db.select(db.outboxShiftEvent).get(), hasLength(1));
    expect(await db.select(db.outboxSale).get(), hasLength(1));
    expect(await syncEngine.hasPendingShiftEvents(7), isTrue);
    expect(syncEngine.state.value.phase, SyncPhase.offline);
  });

  test('sync is two-way: after sending it downloads catalog, shift warehouse stock, quick products, '
      'cash register and today\'s report', () async {
    adapter.responses['/admin/products/offline-catalog'] = {'products': []};
    adapter.responses['/admin/warehouses/3/offline-catalog'] = {
      'products': [
        {'product_id': 1, 'variant': '', 'system_qty': 7, 'product_name': 'A', 'product_code': 'a'},
      ],
    };
    adapter.responses['/admin/cash-register/mine'] = {'owner_type': 'warehouse', 'owner_id': 3};
    syncEngine.activeWarehouseId = 3;
    connectivitySource.goOnline();

    await syncEngine.syncNow();
    await syncEngine.refreshCatalog(); // join a pull the activeWarehouseId setter may have started

    final paths = adapter.requests.map((r) => r.path).toSet();
    expect(
      paths,
      containsAll([
        '/admin/products/offline-catalog',
        '/admin/warehouses/3/offline-catalog',
        '/admin/pos/quick-products',
        '/admin/cash-register/mine',
        '/admin/cash-register/warehouse/3',
        '/admin/dashboard/warehouse-finance/3',
      ]),
    );
    expect((await db.select(db.warehouseStockCache).get()).single.systemQty, 7);
    expect(syncEngine.state.value.dataUpdatedAt, isNotNull);
  });

  test('orderIdFor(): sends the queue now and returns the server order id of that sale', () async {
    await insertOutboxSale('sale-x');
    adapter.responses['/admin/pos/sync-offline-sales'] = [
      {'client_action_id': 'sale-x', 'order_id': 4567, 'lines': []},
    ];
    connectivitySource.goOnline();

    expect(await syncEngine.orderIdFor('sale-x'), 4567);
    expect(await db.select(db.outboxSale).get(), isEmpty);
  });

  test('orderIdFor(): no connection -> null quickly, the sale stays queued', () async {
    await insertOutboxSale('sale-y');
    final sw = Stopwatch()..start();
    expect(await syncEngine.orderIdFor('sale-y'), isNull);
    expect(sw.elapsed, lessThan(const Duration(seconds: 3)));
    expect(await db.select(db.outboxSale).get(), hasLength(1));
  });

  test('needs attention: a sale resolved on the web is dropped, an open one stays', () async {
    Future<void> flagged(String id, int orderId) => db.into(db.outboxSale).insert(OutboxSaleCompanion.insert(
          clientActionId: id,
          payloadJson: '{}',
          createdAt: DateTime(2026, 12, 24),
          syncedAt: Value(DateTime(2026, 12, 24)),
          orderId: Value(orderId),
          needsAttention: const Value(true),
        ));
    await flagged('a', 201);
    await flagged('b', 202);
    adapter.responses['/admin/orders/details/201'] = {
      'order': {'id': 201, 'needs_attention': true, 'attention_resolved_at': '2026-12-24T12:00:00'},
    };
    adapter.responses['/admin/orders/details/202'] = {
      'order': {'id': 202, 'needs_attention': true, 'attention_resolved_at': null},
    };

    expect(await syncEngine.checkResolvedAttention(force: true), 1);
    final rows = await db.select(db.outboxSale).get();
    expect(rows.map((r) => r.clientActionId), ['b']);
    expect(await syncEngine.needsAttentionCount.first, 1);
  });

  test('needs attention: falls back to the POS receipt when the order view has no field', () async {
    await db.into(db.outboxSale).insert(OutboxSaleCompanion.insert(
          clientActionId: 'a',
          payloadJson: '{}',
          createdAt: DateTime(2026, 12, 24),
          syncedAt: Value(DateTime(2026, 12, 24)),
          orderId: const Value(301),
          needsAttention: const Value(true),
        ));
    adapter.responses['/admin/pos/returns/receipt/301'] = {
      'order': {'id': 301, 'attention_resolved_at': '2026-12-24 12:00:00'},
      'items': [],
    };
    expect(await syncEngine.checkResolvedAttention(force: true), 1);
    expect(await db.select(db.outboxSale).get(), isEmpty);
  });

  test('attentionResolved reads the field at the top level or nested', () {
    expect(SyncEngine.attentionResolved({'attention_resolved_at': null}), isFalse);
    expect(SyncEngine.attentionResolved({'data': {'attention_resolved_at': '2026-12-24'}}), isTrue);
    expect(SyncEngine.attentionResolved({'order': {'id': 1}}), isNull);
    expect(SyncEngine.attentionResolved(null), isNull);
  });

  test('pendingCount returns the same stream instance on every access', () {
    expect(identical(syncEngine.pendingCount, syncEngine.pendingCount), isTrue);
  });

  test('needsAttentionCount returns the same stream instance on every access', () {
    expect(identical(syncEngine.needsAttentionCount, syncEngine.needsAttentionCount), isTrue);
  });
}
