import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/connectivity/connectivity_service.dart';
import '../../core/db/app_database.dart';
import '../../core/network/api_client.dart';
import '../catalog/catalog_sync_service.dart';

/// Drains the offline outbox tables (`OutboxSale`, `OutboxRevisionItem`)
/// back to the server once connectivity returns, then refreshes the local
/// catalog caches so stock/price reflect what just synced.
class SyncEngine {
  SyncEngine({
    required ConnectivityService connectivityService,
    required ApiClient apiClient,
    required AppDatabase db,
    required CatalogSyncService catalogSyncService,
  })  : _connectivityService = connectivityService,
        _apiClient = apiClient,
        _db = db,
        _catalogSyncService = catalogSyncService;

  final ConnectivityService _connectivityService;
  final ApiClient _apiClient;
  final AppDatabase _db;
  final CatalogSyncService _catalogSyncService;

  StreamSubscription<bool>? _subscription;
  bool _draining = false;

  /// Total unsynced rows across both outbox tables.
  ///
  /// Cached as a single stream instance (not rebuilt per access) so widgets
  /// like `StreamBuilder` see a stable stream identity across rebuilds and
  /// don't tear down/re-subscribe the underlying drift watch query.
  late final Stream<int> pendingCount = _combineCounts(_unsyncedSalesCount(), _unsyncedRevisionItemsCount());

  /// Synced sales that the server flagged as having gone stock-negative.
  late final Stream<int> needsAttentionCount =
      (_db.select(_db.outboxSale)..where((t) => t.needsAttention.equals(true)))
          .watch()
          .map((rows) => rows.length);

  Future<void> start() async {
    _subscription = _connectivityService.onlineStream.listen((online) {
      if (online) unawaited(_drain());
    });
    // connectivity_plus's onConnectivityChanged never emits an initial value
    // on subscribe, so a device that's already online when start() runs
    // (the common "logged in online" path) would otherwise never see an
    // offline→online *transition* and would never seed its catalog caches
    // or drain a leftover outbox from a previous session. Check once here
    // and drain eagerly if already online; _draining guards against this
    // racing a stream event that fires immediately after.
    if (await _connectivityService.isOnlineNow()) {
      unawaited(_drain());
    }
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
  }

  Future<void> _drain() async {
    if (_draining) return;
    _draining = true;
    try {
      await _drainSales();
      final warehouseIds = await _drainRevisionItems();
      try {
        await _catalogSyncService.refreshProductCatalog();
        for (final warehouseId in warehouseIds) {
          await _catalogSyncService.refreshWarehouseCatalog(warehouseId);
        }
      } catch (_) {
        // Catalog refresh is best-effort: the outbox rows above are already
        // confirmed synced, a transient refresh failure just means stale
        // local catalog data until the next online transition retries it.
      }
    } finally {
      _draining = false;
    }
  }

  Future<void> _drainSales() async {
    final rows = await (_db.select(_db.outboxSale)
          ..where((t) => t.syncedAt.isNull())
          ..orderBy([(t) => OrderingTerm(expression: t.clientActionId)]))
        .get();
    if (rows.isEmpty) return;

    final actions = rows.map(_saleToSyncAction).toList();

    List<dynamic> responseList;
    try {
      final response = await _apiClient.post<List<dynamic>>(
        '/admin/pos/sync-offline-sales',
        data: {'actions': actions},
      );
      responseList = response.data ?? const [];
    } catch (_) {
      // Network drop mid-sync: leave every row in this batch unsynced, the
      // next online transition retries naturally.
      return;
    }

    final now = DateTime.now();
    await _db.batch((batch) {
      for (final entry in responseList.cast<Map<String, dynamic>>()) {
        if (entry.containsKey('error')) continue;
        final lines = (entry['lines'] as List? ?? const []).cast<Map<String, dynamic>>();
        final needsAttention = lines.any((line) {
          final resultingStock = line['resulting_stock'];
          return resultingStock != null && (resultingStock as num) < 0;
        });
        batch.update(
          _db.outboxSale,
          OutboxSaleCompanion(
            syncedAt: Value(now),
            orderId: Value(entry['order_id'] as int),
            needsAttention: Value(needsAttention),
          ),
          where: (t) => t.clientActionId.equals(entry['client_action_id'] as String),
        );
      }
    });
  }

  // shortcut: offline cart capture (Task 16) never collects variant/discount/tax, so every
  // synced line defaults them; upgrade once the offline POS screen tracks those fields.
  Map<String, dynamic> _saleToSyncAction(OutboxSaleData row) {
    final payload = jsonDecode(row.payloadJson) as Map<String, dynamic>;
    final cart = payload['cart'] as Map<String, dynamic>;
    final items = (cart['items'] as List).cast<Map<String, dynamic>>();
    return {
      'client_action_id': row.clientActionId,
      'items': items
          .map((item) => {
                'product_id': item['product_id'],
                'variant': null,
                'quantity': item['quantity'],
                'price': item['unit_price'],
                'discount': 0,
                'tax': 0,
                'tax_model': 'exclude',
              })
          .toList(),
      'payment_method': 'cash_on_delivery',
      'paid_amount': payload['paid_amount'],
      'occurred_at': row.createdAt.toIso8601String(),
    };
  }

  /// Returns the distinct warehouse ids touched by the unsynced revision
  /// items that were just drained, so the caller can refresh each one's
  /// catalog cache.
  Future<Set<int>> _drainRevisionItems() async {
    final rows = await (_db.select(_db.outboxRevisionItem)
          ..where((t) => t.syncedAt.isNull())
          ..orderBy([(t) => OrderingTerm(expression: t.clientActionId)]))
        .get();
    if (rows.isEmpty) return {};

    final groups = <(int, int), List<OutboxRevisionItemData>>{};
    for (final row in rows) {
      groups.putIfAbsent((row.warehouseId, row.revisionId), () => []).add(row);
    }

    for (final MapEntry(key: (warehouseId, revisionId), value: groupRows) in groups.entries) {
      final actions = groupRows.map((row) {
        final payload = jsonDecode(row.payloadJson) as Map<String, dynamic>;
        return {
          'client_action_id': row.clientActionId,
          'product_id': payload['product_id'],
          'variant': payload['variant'],
          'counted_qty': payload['counted_qty'],
        };
      }).toList();

      List<dynamic> responseList;
      try {
        final response = await _apiClient.post<List<dynamic>>(
          '/admin/inventory-revisions/$warehouseId/$revisionId/sync-offline-items',
          data: {'actions': actions},
        );
        responseList = response.data ?? const [];
      } catch (_) {
        // Leave this group's rows unsynced; still try the other groups.
        continue;
      }

      final now = DateTime.now();
      final syncedIds =
          responseList.cast<Map<String, dynamic>>().map((e) => e['client_action_id'] as String).toSet();
      await _db.batch((batch) {
        for (final id in syncedIds) {
          batch.update(
            _db.outboxRevisionItem,
            OutboxRevisionItemCompanion(syncedAt: Value(now)),
            where: (t) => t.clientActionId.equals(id),
          );
        }
      });
    }

    return groups.keys.map((key) => key.$1).toSet();
  }

  Stream<int> _unsyncedSalesCount() =>
      (_db.select(_db.outboxSale)..where((t) => t.syncedAt.isNull())).watch().map((rows) => rows.length);

  Stream<int> _unsyncedRevisionItemsCount() =>
      (_db.select(_db.outboxRevisionItem)..where((t) => t.syncedAt.isNull()))
          .watch()
          .map((rows) => rows.length);

  /// No rxdart dependency in this project, so combine-latest is hand-rolled:
  /// re-emits the sum whenever either source stream produces a new value,
  /// once both have produced at least one.
  Stream<int> _combineCounts(Stream<int> a, Stream<int> b) {
    int? lastA;
    int? lastB;
    final controller = StreamController<int>.broadcast();
    late StreamSubscription<int> subA;
    late StreamSubscription<int> subB;

    void maybeEmit() {
      if (lastA != null && lastB != null) controller.add(lastA! + lastB!);
    }

    controller.onListen = () {
      subA = a.listen((value) {
        lastA = value;
        maybeEmit();
      });
      subB = b.listen((value) {
        lastB = value;
        maybeEmit();
      });
    };
    controller.onCancel = () async {
      await subA.cancel();
      await subB.cancel();
    };
    return controller.stream;
  }
}
