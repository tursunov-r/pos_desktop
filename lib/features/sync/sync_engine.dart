import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../core/connectivity/connectivity_service.dart';
import '../../core/db/app_database.dart';
import '../../core/db/local_store.dart';
import '../../core/network/api_client.dart';
import '../catalog/catalog_sync_service.dart';
import '../shift/offline_payout.dart';
import '../shift/shift_repository.dart';

enum SyncPhase { idle, syncing, offline, error }

@immutable
class SyncState {
  const SyncState({this.phase = SyncPhase.idle, this.lastSuccessAt, this.lastError, this.dataUpdatedAt});

  final SyncPhase phase;
  final DateTime? lastSuccessAt;
  final String? lastError;

  /// Last time products/prices/stock/reports were downloaded from the server.
  final DateTime? dataUpdatedAt;

  SyncState copyWith({
    SyncPhase? phase,
    DateTime? lastSuccessAt,
    String? lastError,
    bool clearError = false,
    DateTime? dataUpdatedAt,
  }) =>
      SyncState(
        phase: phase ?? this.phase,
        lastSuccessAt: lastSuccessAt ?? this.lastSuccessAt,
        lastError: clearError ? null : (lastError ?? this.lastError),
        dataUpdatedAt: dataUpdatedAt ?? this.dataUpdatedAt,
      );
}

/// One not-yet-synced action, for the sync status dialog.
class PendingItem {
  const PendingItem({required this.kind, required this.title, required this.at, this.adminId, this.error});

  /// 'shift' | 'sale' | 'revision'
  final String kind;
  final String title;
  final DateTime at;
  final int? adminId;
  final String? error;
}

/// Local-first sync. Everything done while the server is unreachable is
/// written to the local database first (`OutboxShiftEvent`, `OutboxSale`,
/// `OutboxRevisionItem`) and stays there - across app restarts - until the
/// server has accepted it; only then is it removed.
///
/// Replay order matters: per admin, shift events and sales are sent in the
/// order they happened (start shift -> its sales -> end shift), because the
/// server attributes a sale to the warehouse of the admin's shift that is
/// open at that moment. Each admin's actions are sent with their own
/// session ([ApiClient.requestAs]).
///
/// Triggers: the server becoming reachable again, a periodic retry while
/// anything is pending, and [syncNow] (sync button, before ending a shift,
/// right after an offline sale).
class SyncEngine {
  SyncEngine({
    required ConnectivityService connectivityService,
    required ApiClient apiClient,
    required AppDatabase db,
    required CatalogSyncService catalogSyncService,
    this.retryInterval = const Duration(seconds: 30),
  })  : _connectivityService = connectivityService,
        _apiClient = apiClient,
        _db = db,
        _catalogSyncService = catalogSyncService;

  final ConnectivityService _connectivityService;
  final ApiClient _apiClient;
  final AppDatabase _db;
  final CatalogSyncService _catalogSyncService;
  final Duration retryInterval;

  late final OfflinePayoutStore _payoutStore = OfflinePayoutStore(LocalStore(_db));

  StreamSubscription<bool>? _subscription;
  Timer? _retryTimer;
  Future<void>? _running;
  Future<void>? _catalogRunning;
  DateTime? _lastCatalogAt;
  Timer? _catalogSoon;

  /// Warehouse of the logged-in admin's open shift: its stock cache is kept
  /// fresh (after every sync, after sales, every few minutes). Learning it
  /// (shift loaded / started / another employee) pulls its stock right away.
  int? get activeWarehouseId => _activeWarehouseId;
  int? _activeWarehouseId;
  set activeWarehouseId(int? id) {
    if (id == _activeWarehouseId) return;
    _activeWarehouseId = id;
    if (id != null) {
      unawaited(() async {
        if (await _connectivityService.isOnlineNow()) await refreshCatalog();
      }());
    }
  }

  static const _catalogMaxAge = Duration(minutes: 5);

  /// Server order ids of sales synced in this session (client_action_id ->
  /// order id) - for the receipt's «Заказ №».
  final Map<String, int> _orderIds = {};

  /// Sends the queue now and returns the order id the server gave the sale
  /// [clientActionId] - or null if it didn't get through within [timeout]
  /// (slow / no connection: the sale stays queued and syncs later anyway).
  Future<int?> orderIdFor(String clientActionId, {Duration timeout = const Duration(seconds: 4)}) async {
    final deadline = DateTime.now().add(timeout);
    // At most two passes: the first may just join a drain that started
    // before this sale was queued; the second then includes it.
    for (var pass = 0; pass < 2 && !_orderIds.containsKey(clientActionId); pass++) {
      final left = deadline.difference(DateTime.now());
      if (left <= Duration.zero) break;
      try {
        // A drain that started before this sale was queued doesn't include
        // it - hence the loop (single-flight: each call joins the running one).
        await syncNow().timeout(left);
      } on TimeoutException {
        break;
      } catch (_) {
        break;
      }
      if (state.value.phase == SyncPhase.offline) break;
    }
    return _orderIds[clientActionId];
  }

  final ValueNotifier<SyncState> state = ValueNotifier(const SyncState());

  /// Total not-yet-synced actions across all outbox tables.
  ///
  /// Cached as a single stream instance (not rebuilt per access) so widgets
  /// like `StreamBuilder` see a stable stream identity across rebuilds and
  /// don't tear down/re-subscribe the underlying drift watch query.
  late final Stream<int> pendingCount =
      _combineCounts([_unsyncedSalesCount(), _unsyncedRevisionItemsCount(), _unsyncedShiftEventsCount()]);

  /// Synced sales that the server flagged as having gone stock-negative.
  late final Stream<int> needsAttentionCount =
      (_db.select(_db.outboxSale)..where((t) => t.needsAttention.equals(true)))
          .watch()
          .map((rows) => rows.length);

  Future<void> start() async {
    _subscription ??= _connectivityService.onlineStream.listen((online) {
      if (online) {
        unawaited(_drain());
      } else {
        state.value = state.value.copyWith(phase: SyncPhase.offline);
      }
    });
    _retryTimer ??= Timer.periodic(retryInterval, (_) async {
      if (await _pendingTotal() > 0) {
        unawaited(syncNow());
      } else if (_lastCatalogAt == null || DateTime.now().difference(_lastCatalogAt!) > _catalogMaxAge) {
        if (await _connectivityService.isOnlineNow()) unawaited(refreshCatalog());
      }
    });
    // connectivity_plus's onConnectivityChanged never emits an initial value
    // on subscribe, so a device that's already online when start() runs
    // would otherwise never drain a leftover outbox from a previous session.
    if (await _connectivityService.isOnlineNow()) {
      unawaited(_drain());
    } else {
      state.value = state.value.copyWith(phase: SyncPhase.offline);
    }
  }

  Future<void> dispose() async {
    _retryTimer?.cancel();
    _catalogSoon?.cancel();
    await _subscription?.cancel();
  }

  /// Syncs right now if the server is reachable - sends the queue, then
  /// downloads fresh data. True = nothing is left pending afterwards.
  Future<bool> syncNow() async {
    if (await _connectivityService.isOnlineNow()) {
      await _drain(); // ends with refreshCatalog() when the server answered
    } else {
      state.value = state.value.copyWith(phase: SyncPhase.offline);
    }
    return await _pendingTotal() == 0;
  }

  /// The "download" half of the sync: everything the cashier needs to keep
  /// working when the connection drops later - products + prices (offline
  /// catalog), the shift warehouse's stock, and the screens' reads (quick
  /// products, cash register, today's report; kept by [ApiClient]'s
  /// response cache). Each part is best-effort: a failure leaves that part's
  /// previous local copy in place.
  Future<void> refreshCatalog({Set<int> extraWarehouses = const {}}) {
    return _catalogRunning ??= () async {
      var ok = true;
      Future<void> part(Future<void> Function() load) async {
        try {
          await load();
        } catch (_) {
          ok = false;
        }
      }

      await part(_catalogSyncService.refreshProductCatalog);
      for (final id in {?activeWarehouseId, ...extraWarehouses}) {
        await part(() => _catalogSyncService.refreshWarehouseCatalog(id));
      }
      await part(() => _apiClient.get<dynamic>('/admin/pos/quick-products'));
      await part(() async {
        final mine = (await _apiClient.get<dynamic>('/admin/cash-register/mine')).data;
        if (mine is Map && mine['owner_id'] != null) {
          await _apiClient.get<dynamic>('/admin/cash-register/${mine['owner_type']}/${mine['owner_id']}');
        }
      });
      if (activeWarehouseId != null) {
        await part(() => _apiClient.get<dynamic>(
              '/admin/dashboard/warehouse-finance/$activeWarehouseId',
              queryParameters: {'period': 'today'},
            ));
      }
      await part(() => _apiClient.get<dynamic>('/config'));
      if (ok) {
        _lastCatalogAt = DateTime.now();
        state.value = state.value.copyWith(dataUpdatedAt: _lastCatalogAt);
      }
    }()
        .whenComplete(() => _catalogRunning = null);
  }

  /// After a sale: refresh the stock shortly (debounced, sales come in bursts).
  void refreshCatalogSoon() {
    _catalogSoon?.cancel();
    _catalogSoon = Timer(const Duration(seconds: 5), () => unawaited(refreshCatalog()));
  }

  // ------------------------------------------------------------ queueing

  /// Records a shift start/end (or an offline payout - 'finish', with the
  /// estimate as [payload]) that couldn't reach the server.
  Future<void> enqueueShiftEvent({
    required int adminId,
    required String type,
    int? warehouseId,
    DateTime? occurredAt,
    Map<String, dynamic>? payload,
  }) async {
    await _db.into(_db.outboxShiftEvent).insert(
          OutboxShiftEventCompanion.insert(
            clientActionId: const Uuid().v4(),
            adminId: adminId,
            type: type,
            warehouseId: Value(warehouseId),
            occurredAt: occurredAt ?? DateTime.now(),
            payloadJson: Value(payload == null ? null : jsonEncode(payload)),
          ),
        );
  }

  Future<bool> hasPendingShiftEvents(int adminId) async {
    final rows = await (_db.select(_db.outboxShiftEvent)
          ..where((t) => t.adminId.equals(adminId) & t.syncedAt.isNull()))
        .get();
    return rows.isNotEmpty;
  }

  /// Unsynced shift events + sales of [adminId] (sales queued before admin
  /// ids were recorded count for everyone).
  Future<int> pendingFor(int adminId) async {
    final shifts = await (_db.select(_db.outboxShiftEvent)
          ..where((t) => t.adminId.equals(adminId) & t.syncedAt.isNull()))
        .get();
    final sales = await (_db.select(_db.outboxSale)
          ..where((t) => t.syncedAt.isNull() & (t.adminId.equals(adminId) | t.adminId.isNull())))
        .get();
    return shifts.length + sales.length;
  }

  Future<List<PendingItem>> pendingItems() async {
    final shifts = await (_db.select(_db.outboxShiftEvent)..where((t) => t.syncedAt.isNull())).get();
    final sales = await (_db.select(_db.outboxSale)..where((t) => t.syncedAt.isNull())).get();
    final revisions = await (_db.select(_db.outboxRevisionItem)..where((t) => t.syncedAt.isNull())).get();
    final items = <PendingItem>[
      for (final e in shifts)
        PendingItem(
          kind: 'shift',
          title: switch (e.type) {
            'start' => 'Начало смены',
            'finish' => 'Выплата зарплаты',
            'actual_cash' => 'Остаток кассы',
            _ => 'Завершение смены',
          },
          at: e.occurredAt,
          adminId: e.adminId,
          error: e.lastError,
        ),
      for (final s in sales) PendingItem(kind: 'sale', title: _saleTitle(s), at: s.createdAt, adminId: s.adminId, error: s.lastError),
      for (final r in revisions) PendingItem(kind: 'revision', title: 'Ревизия: позиция', at: r.createdAt),
    ]..sort((a, b) => a.at.compareTo(b.at));
    return items;
  }

  String _saleTitle(OutboxSaleData row) {
    try {
      final payload = jsonDecode(row.payloadJson) as Map<String, dynamic>;
      final items = ((payload['cart'] as Map)['items'] as List).cast<Map<String, dynamic>>();
      final total = items.fold<double>(
        0,
        (s, i) => s + ((i['unit_price'] as num?)?.toDouble() ?? 0) * ((i['quantity'] as num?)?.toInt() ?? 0),
      );
      return 'Продажа: ${items.length} поз. на ${total.toStringAsFixed(total % 1 == 0 ? 0 : 2)} тг';
    } catch (_) {
      return 'Продажа';
    }
  }

  // ------------------------------------------- needs attention (§15)

  DateTime? _attentionCheckedAt;
  static const _attentionCheckEvery = Duration(minutes: 2);

  /// A stock-negative sale stays flagged locally until a super-admin marks
  /// it resolved on the web («Проблемы после синхронизации» →
  /// `attention_resolved_at` is set). Asks the server about every flagged
  /// order and drops the ones already resolved, so the banner goes out by
  /// itself. Throttled unless [force]; never throws. Returns how many were
  /// cleared.
  Future<int> checkResolvedAttention({bool force = false}) async {
    final now = DateTime.now();
    if (!force && _attentionCheckedAt != null && now.difference(_attentionCheckedAt!) < _attentionCheckEvery) {
      return 0;
    }
    _attentionCheckedAt = now;
    final rows = await (_db.select(_db.outboxSale)
          ..where((t) => t.needsAttention.equals(true) & t.orderId.isNotNull()))
        .get();
    var cleared = 0;
    for (final row in rows) {
      final resolved = await _isAttentionResolved(row.adminId, row.orderId!);
      if (resolved == null && !await _connectivityService.isOnlineNow()) break;
      if (resolved == true) {
        await (_db.delete(_db.outboxSale)..where((t) => t.clientActionId.equals(row.clientActionId))).go();
        cleared++;
      }
    }
    return cleared;
  }

  /// true/false from `attention_resolved_at`, null = couldn't find out
  /// (no access, no connection, field not in the response).
  /// `GET /admin/orders/details/{id}` first (the order view; may be denied
  /// for a cashier), then the cashier-accessible POS receipt.
  Future<bool?> _isAttentionResolved(int? adminId, int orderId) async {
    for (final path in ['/admin/orders/details/$orderId', '/admin/pos/returns/receipt/$orderId']) {
      try {
        final response = await _apiClient.requestAs<dynamic>(adminId, 'GET', path);
        final resolved = attentionResolved(response.data);
        if (resolved != null) return resolved;
      } catch (e) {
        if (ApiClient.isConnectionFailure(e)) return null;
      }
    }
    return null;
  }

  /// Reads `attention_resolved_at` from an order response - at the top
  /// level or inside `order`/`data`. null when the field isn't there.
  static bool? attentionResolved(dynamic json) {
    if (json is! Map) return null;
    if (json.containsKey('attention_resolved_at')) {
      final v = json['attention_resolved_at'];
      return v != null && v.toString().isNotEmpty;
    }
    for (final key in ['order', 'data']) {
      final nested = attentionResolved(json[key]);
      if (nested != null) return nested;
    }
    return null;
  }

  // ------------------------------------------------------------- drain

  Future<void> _drain() {
    return _running ??= _drainOnce().whenComplete(() => _running = null);
  }

  Future<void> _drainOnce() async {
    state.value = state.value.copyWith(phase: SyncPhase.syncing);
    final errors = <String>[];
    var offline = false;
    try {
      offline = !await _drainTimeline(errors);
      if (!offline) {
        final warehouseIds = await _drainRevisionItems();
        // Best-effort: the outbox rows above are already confirmed synced, a
        // failed refresh just means stale local stock until the next one.
        await refreshCatalog(extraWarehouses: warehouseIds);
        await checkResolvedAttention();
      }
    } catch (e) {
      errors.add(e.toString());
    }
    final pending = await _pendingTotal();
    if (offline) {
      state.value = state.value.copyWith(phase: SyncPhase.offline);
    } else if (errors.isNotEmpty && pending > 0) {
      state.value = state.value.copyWith(phase: SyncPhase.error, lastError: errors.first);
    } else {
      state.value = state.value.copyWith(phase: SyncPhase.idle, lastSuccessAt: DateTime.now(), clearError: true);
    }
  }

  /// Shift events + sales, per admin, in the order they happened. Returns
  /// false if the server turned out to be unreachable (stop, retry later).
  Future<bool> _drainTimeline(List<String> errors) async {
    final shifts = await (_db.select(_db.outboxShiftEvent)..where((t) => t.syncedAt.isNull())).get();
    final sales = await (_db.select(_db.outboxSale)
          ..where((t) => t.syncedAt.isNull())
          ..orderBy([(t) => OrderingTerm(expression: t.createdAt), (t) => OrderingTerm(expression: t.clientActionId)]))
        .get();
    if (shifts.isEmpty && sales.isEmpty) return true;

    final adminIds = <int?>{...shifts.map((e) => e.adminId), ...sales.map((s) => s.adminId)};
    for (final adminId in adminIds) {
      final timeline = <(DateTime, int, Object)>[
        for (final e in shifts.where((e) => e.adminId == adminId))
          (e.occurredAt, switch (e.type) { 'start' => 0, 'end' => 2, _ => 3 }, e),
        for (final s in sales.where((s) => s.adminId == adminId)) (s.createdAt, 1, s),
      ]..sort((a, b) {
          final byTime = a.$1.compareTo(b.$1);
          return byTime != 0 ? byTime : a.$2.compareTo(b.$2);
        });

      final batch = <OutboxSaleData>[];
      var stopAdmin = false;
      for (final (_, _, entry) in timeline) {
        if (entry is OutboxSaleData) {
          batch.add(entry);
          continue;
        }
        if (batch.isNotEmpty) {
          final result = await _sendSales(adminId, batch, errors);
          batch.clear();
          if (result == null) return false;
        }
        final ok = await _sendShiftEvent(entry as OutboxShiftEventData, errors);
        if (ok == null) return false;
        if (!ok) {
          // Don't send this admin's later actions out of order.
          stopAdmin = true;
          break;
        }
      }
      if (!stopAdmin && batch.isNotEmpty) {
        if (await _sendSales(adminId, batch, errors) == null) return false;
      }
    }
    return true;
  }

  /// null = server unreachable; otherwise whether every sale was accepted.
  Future<bool?> _sendSales(int? adminId, List<OutboxSaleData> rows, List<String> errors) async {
    List<dynamic> responseList;
    try {
      final response = await _apiClient.requestAs<List<dynamic>>(
        adminId,
        'POST',
        '/admin/pos/sync-offline-sales',
        data: {'actions': rows.map(_saleToSyncAction).toList()},
      );
      responseList = response.data ?? const [];
    } catch (e) {
      if (ApiClient.isConnectionFailure(e)) return null;
      final message = _errorText(e, 'Сервер не принял офлайн-продажи');
      errors.add(message);
      await _markSalesError(rows, message);
      return false;
    }

    final now = DateTime.now();
    var allOk = true;
    final byId = {for (final r in rows) r.clientActionId: r};
    final accepted = <({double amount, DateTime createdAt})>[];
    await _db.batch((batch) {
      for (final entry in responseList.cast<Map<String, dynamic>>()) {
        final id = entry['client_action_id'] as String?;
        if (id == null) continue;
        if (entry.containsKey('error')) {
          allOk = false;
          errors.add('${entry['error']}');
          batch.update(
            _db.outboxSale,
            OutboxSaleCompanion(lastError: Value('${entry['error']}')),
            where: (t) => t.clientActionId.equals(id),
          );
          continue;
        }
        final orderId = (entry['order_id'] as num?)?.toInt();
        if (orderId != null) _orderIds[id] = orderId;
        final row = byId[id];
        if (row != null) accepted.add((amount: saleAmount(row.payloadJson), createdAt: row.createdAt));
        final lines = (entry['lines'] as List? ?? const []).cast<Map<String, dynamic>>();
        final needsAttention = lines.any((line) {
          final resultingStock = line['resulting_stock'];
          return resultingStock != null && (resultingStock as num) < 0;
        });
        if (needsAttention) {
          // Kept (synced) for the "отрицательный остаток" banner.
          batch.update(
            _db.outboxSale,
            OutboxSaleCompanion(
              syncedAt: Value(now),
              orderId: Value((entry['order_id'] as num?)?.toInt()),
              needsAttention: const Value(true),
              lastError: const Value(null),
            ),
            where: (t) => t.clientActionId.equals(id),
          );
        } else {
          // Accepted by the server - drop it from the local cache.
          batch.deleteWhere(_db.outboxSale, (t) => t.clientActionId.equals(id));
        }
      }
    });
    // Now counted by the server, but not yet in the last shift figures the
    // offline payout starts from.
    if (adminId != null) await _payoutStore.recordSyncedSales(adminId, accepted, now);
    return allOk;
  }

  /// Order amount of a queued sale (lines' price x quantity).
  static double saleAmount(String payloadJson) {
    try {
      final payload = jsonDecode(payloadJson) as Map<String, dynamic>;
      final items = ((payload['cart'] as Map)['items'] as List).cast<Map<String, dynamic>>();
      return items.fold<double>(
        0,
        (s, i) => s + ((i['unit_price'] as num?)?.toDouble() ?? 0) * ((i['quantity'] as num?)?.toInt() ?? 0),
      );
    } catch (_) {
      return 0;
    }
  }

  /// Cash the server doesn't know about yet, made after [since] (null = all):
  /// the cash part of unsynced sales minus unsynced offline payouts. Added
  /// to a saved register balance to estimate the cash on hand offline.
  Future<double> unsyncedCashSince(DateTime? since) async {
    var total = 0.0;
    final sales = await (_db.select(_db.outboxSale)..where((t) => t.syncedAt.isNull())).get();
    for (final r in sales) {
      if (since != null && !r.createdAt.isAfter(since)) continue;
      total += saleCashPart(r.payloadJson);
    }
    final events = await (_db.select(_db.outboxShiftEvent)
          ..where((t) => t.syncedAt.isNull() & t.type.equals('finish')))
        .get();
    for (final e in events) {
      if (since != null && !e.occurredAt.isAfter(since)) continue;
      try {
        total -= ((jsonDecode(e.payloadJson ?? '{}') as Map)['total_amount'] as num?)?.toDouble() ?? 0;
      } catch (_) {}
    }
    return total;
  }

  /// The part of a queued sale that went into the cash drawer.
  static double saleCashPart(String payloadJson) {
    try {
      final payload = jsonDecode(payloadJson) as Map<String, dynamic>;
      final method = payload['payment_method']?.toString() ?? 'cash_on_delivery';
      if (method == 'card_terminal' || method == 'card') return 0;
      if (method == 'mixed') return (payload['cash_amount'] as num?)?.toDouble() ?? 0;
      return saleAmount(payloadJson);
    } catch (_) {
      return 0;
    }
  }

  /// Unsynced sales of [adminId] made on the UTC day of [day].
  Future<double> unsyncedSalesTotal(int adminId, DateTime day) async {
    final rows = await (_db.select(_db.outboxSale)
          ..where((t) => t.syncedAt.isNull() & t.adminId.equals(adminId)))
        .get();
    final key = utcDay(day);
    return rows.where((r) => utcDay(r.createdAt) == key).fold<double>(0, (s, r) => s + saleAmount(r.payloadJson));
  }

  Future<void> _markSalesError(List<OutboxSaleData> rows, String message) async {
    await _db.batch((batch) {
      for (final row in rows) {
        batch.update(
          _db.outboxSale,
          OutboxSaleCompanion(lastError: Value(message)),
          where: (t) => t.clientActionId.equals(row.clientActionId),
        );
      }
    });
  }

  /// null = server unreachable; true = applied (or already in that state on
  /// the server); false = rejected.
  Future<bool?> _sendShiftEvent(OutboxShiftEventData event, List<String> errors) async {
    if (event.type == 'finish') return _sendFinish(event, errors);
    if (event.type == 'actual_cash') return _sendActualCash(event, errors);
    final isStart = event.type == 'start';
    // Counted cash at the shift START (docs §16) - booked as a recount. Never
    // with the end: an `end` queued by 1.0.7 may still carry a count taken
    // before the payout, and sending it would debit the wage twice (§18).
    Object? actualCash;
    if (isStart) {
      try {
        actualCash = (jsonDecode(event.payloadJson ?? '{}') as Map)['actual_cash'];
      } catch (_) {}
    }
    try {
      await _apiClient.requestAs<dynamic>(
        event.adminId,
        'POST',
        isStart ? '/admin/shifts/start' : '/admin/shifts/end',
        data: {
          if (isStart) 'warehouse_id': event.warehouseId,
          'client_action_id': event.clientActionId,
          // When it really happened - the backend should use this instead of
          // the time the sync arrived (see docs, section 10).
          'occurred_at': event.occurredAt.toUtc().toIso8601String(),
          'actual_cash': ?actualCash,
        },
      );
    } catch (e) {
      if (ApiClient.isConnectionFailure(e)) return null;
      // Rejected - but maybe because it's already done (a retry after a lost
      // response, or the shift was opened/closed elsewhere). The goal is the
      // state, so check it.
      try {
        final status = await _apiClient.requestAs<Map<String, dynamic>>(event.adminId, 'GET', '/admin/shifts/status');
        final open = status.data?['open'] == true;
        if (open == isStart) {
          await _deleteShiftEvent(event);
          return true;
        }
      } catch (statusError) {
        if (ApiClient.isConnectionFailure(statusError)) return null;
      }
      final message = _errorText(e, isStart ? 'Сервер не принял начало смены' : 'Сервер не принял завершение смены');
      errors.add(message);
      await (_db.update(_db.outboxShiftEvent)..where((t) => t.clientActionId.equals(event.clientActionId)))
          .write(OutboxShiftEventCompanion(lastError: Value(message)));
      return false;
    }
    await _deleteShiftEvent(event);
    return true;
  }

  /// Counted cash reported AFTER the payout (docs §16/§18) - queued when
  /// entered offline, replayed here once the server is reachable again.
  Future<bool?> _sendActualCash(OutboxShiftEventData event, List<String> errors) async {
    double? actualCash;
    try {
      actualCash = ((jsonDecode(event.payloadJson ?? '{}') as Map)['actual_cash'] as num?)?.toDouble();
    } catch (_) {}
    if (actualCash == null) {
      await _deleteShiftEvent(event);
      return true;
    }
    try {
      await _apiClient.requestAs<dynamic>(
        event.adminId,
        'POST',
        '/admin/shifts/record-actual-cash',
        data: {'actual_cash': actualCash},
      );
    } catch (e) {
      if (ApiClient.isConnectionFailure(e)) return null;
      final message = _errorText(e, 'Сервер не принял остаток кассы');
      errors.add(message);
      await (_db.update(_db.outboxShiftEvent)..where((t) => t.clientActionId.equals(event.clientActionId)))
          .write(OutboxShiftEventCompanion(lastError: Value(message)));
      return false;
    }
    await _deleteShiftEvent(event);
    return true;
  }

  /// An offline payout: `finish-work` with the terminal's estimate, so the
  /// server can flag a mismatch (docs 14.4). What the server returns is the
  /// real payout; a different total is kept to tell the cashier.
  Future<bool?> _sendFinish(OutboxShiftEventData event, List<String> errors) async {
    OfflinePayoutEstimate? estimate;
    try {
      estimate = OfflinePayoutEstimate.fromJson((jsonDecode(event.payloadJson ?? '{}') as Map).cast<String, dynamic>());
    } catch (_) {}
    ShiftPayout actual;
    try {
      final response = await _apiClient.requestAs<dynamic>(
        event.adminId,
        'POST',
        '/admin/shifts/finish-work',
        data: ShiftRepository.finishWorkBody(estimate),
      );
      final data = response.data;
      actual = ShiftPayout.fromJson(data is Map ? data.cast<String, dynamic>() : const {});
    } catch (e) {
      if (ApiClient.isConnectionFailure(e)) return null;
      final message = _errorText(e, 'Сервер не принял выплату зарплаты');
      errors.add(message);
      await (_db.update(_db.outboxShiftEvent)..where((t) => t.clientActionId.equals(event.clientActionId)))
          .write(OutboxShiftEventCompanion(lastError: Value(message)));
      return false;
    }
    if (estimate != null) {
      // Local "paid today" was booked with the estimate - correct it.
      await _payoutStore.addPaid(
        event.adminId,
        estimate.computedAt,
        wage: actual.wageAmount - estimate.wageAmount,
        commission: actual.commissionAmount - estimate.commissionAmount,
      );
      if ((actual.totalAmount - estimate.totalAmount).abs() > 0.01) {
        await _payoutStore.addCorrection(event.adminId, estimate, actual.totalAmount, DateTime.now());
      }
    }
    await _deleteShiftEvent(event);
    return true;
  }

  Future<void> _deleteShiftEvent(OutboxShiftEventData event) =>
      (_db.delete(_db.outboxShiftEvent)..where((t) => t.clientActionId.equals(event.clientActionId))).go();

  String _errorText(Object error, String fallback) {
    try {
      final data = (error as dynamic).response?.data;
      if (data is Map) {
        final message = data['message'] ?? data['detail'];
        if (message is String && message.isNotEmpty) return message;
      }
    } catch (_) {}
    if (error is StateError) return error.message;
    return fallback;
  }

  Map<String, dynamic> _saleToSyncAction(OutboxSaleData row) {
    final payload = jsonDecode(row.payloadJson) as Map<String, dynamic>;
    final cart = payload['cart'] as Map<String, dynamic>;
    final items = (cart['items'] as List).cast<Map<String, dynamic>>();
    return {
      'client_action_id': row.clientActionId,
      'items': items
          .map((item) => {
                'product_id': item['product_id'],
                'variant': item['variant'],
                'quantity': item['quantity'],
                'price': item['unit_price'],
                'discount': 0,
                'tax': 0,
                'tax_model': 'exclude',
              })
          .toList(),
      // Same fields as order-place; older queued rows (cash only) have none.
      'payment_method': payload['payment_method'] ?? 'cash_on_delivery',
      'paid_amount': payload['paid_amount'],
      if (payload['cash_amount'] != null) 'cash_amount': payload['cash_amount'],
      if (payload['card_amount'] != null) 'card_amount': payload['card_amount'],
      if (payload['change_amount'] != null) 'change_amount': payload['change_amount'],
      'occurred_at': row.createdAt.toUtc().toIso8601String(),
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

  Future<int> _pendingTotal() async {
    final sales = await (_db.select(_db.outboxSale)..where((t) => t.syncedAt.isNull())).get();
    final shifts = await (_db.select(_db.outboxShiftEvent)..where((t) => t.syncedAt.isNull())).get();
    final revisions = await (_db.select(_db.outboxRevisionItem)..where((t) => t.syncedAt.isNull())).get();
    return sales.length + shifts.length + revisions.length;
  }

  Stream<int> _unsyncedSalesCount() =>
      (_db.select(_db.outboxSale)..where((t) => t.syncedAt.isNull())).watch().map((rows) => rows.length);

  Stream<int> _unsyncedRevisionItemsCount() =>
      (_db.select(_db.outboxRevisionItem)..where((t) => t.syncedAt.isNull()))
          .watch()
          .map((rows) => rows.length);

  Stream<int> _unsyncedShiftEventsCount() =>
      (_db.select(_db.outboxShiftEvent)..where((t) => t.syncedAt.isNull())).watch().map((rows) => rows.length);

  /// No rxdart dependency in this project, so combine-latest is hand-rolled:
  /// re-emits the sum whenever any source stream produces a new value, once
  /// all have produced at least one.
  Stream<int> _combineCounts(List<Stream<int>> sources) {
    final last = List<int?>.filled(sources.length, null);
    final controller = StreamController<int>.broadcast();
    final subs = <StreamSubscription<int>>[];

    controller.onListen = () {
      for (var i = 0; i < sources.length; i++) {
        subs.add(sources[i].listen((value) {
          last[i] = value;
          if (last.every((v) => v != null)) controller.add(last.fold<int>(0, (s, v) => s + v!));
        }));
      }
    };
    controller.onCancel = () async {
      for (final s in subs) {
        await s.cancel();
      }
      subs.clear();
    };
    return controller.stream;
  }
}
