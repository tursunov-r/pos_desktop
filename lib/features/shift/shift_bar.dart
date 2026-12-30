import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/connectivity/connectivity_service.dart';
import '../../core/db/local_store.dart';
import '../../core/format/money.dart';
import '../../core/network/api_client.dart';
import '../receipt/receipt_printer_service.dart';
import '../sync/sync_engine.dart';
import 'actual_cash_dialog.dart';
import 'cash_check.dart';
import 'offline_payout.dart';
import 'payout_dialog.dart';
import 'shift_repository.dart';

/// Holds the current admin's shift status so both the shift bar and the POS
/// screen (which refreshes it after every sale, since commission grows with
/// sales) see the same state.
///
/// Local-first: with [syncEngine]/[store]/[adminId] wired in, starting or
/// ending a shift works without the server too - the event is queued in
/// the local database (replayed in order by the [SyncEngine]) and the shift
/// state is kept in a local snapshot, which is also what's shown while the
/// server is unreachable or this admin still has unsynced shift events.
class ShiftController extends ChangeNotifier {
  ShiftController({
    required this.repository,
    this.syncEngine,
    this.store,
    this.connectivity,
    this.adminId,
  });

  final ShiftRepository repository;
  final SyncEngine? syncEngine;
  final LocalStore? store;
  final ConnectivityService? connectivity;
  final int? adminId;

  ShiftStatus _status = ShiftStatus.closed;
  bool _loaded = false;
  bool _hasStatus = false;
  bool _local = false;
  String? _error;
  ShiftPayout? _pendingPayout;
  List<PayoutCorrection> _corrections = const [];
  DateTime? _wageInfoAt;

  late final OfflinePayoutStore? _payoutStore = store == null ? null : OfflinePayoutStore(store!);

  /// Offline payouts the server has since settled with a different total -
  /// shown to the cashier once, then cleared by [takeCorrections].
  List<PayoutCorrection> get corrections => _corrections;

  List<PayoutCorrection> takeCorrections() {
    final list = _corrections;
    _corrections = const [];
    return list;
  }

  ShiftStatus get status => _status;
  bool get loaded => _loaded;

  @override
  void notifyListeners() {
    // The sync engine keeps this warehouse's stock cache fresh.
    if (_status.open && _status.warehouseId != null) syncEngine?.activeWarehouseId = _status.warehouseId;
    super.notifyListeners();
  }
  String? get error => _error;

  /// True when [status] comes from the local snapshot (offline, or this
  /// shift's start/end hasn't reached the server yet).
  bool get isLocal => _local;

  bool get _offlineCapable => syncEngine != null && store != null && adminId != null;

  /// Wage/commission accrued but not yet paid out (only looked up while no
  /// shift is open - e.g. the shift was ended but the payout was postponed).
  ShiftPayout? get pendingPayout => _pendingPayout;

  /// No sales without an open shift. With offline support the local state
  /// is always known; without it, an unknown status (never reached the
  /// server) doesn't block.
  bool get blocksSales => _offlineCapable ? _loaded && !_status.open : _hasStatus && !_status.open;

  String get _snapshotKey => 'shift.$adminId';

  Future<bool> _online() async => connectivity == null || await connectivity!.isOnlineNow();

  Future<bool> _hasPendingShiftEvents() async =>
      _offlineCapable && await syncEngine!.hasPendingShiftEvents(adminId!);

  Future<void> refresh() async {
    final pending = await _hasPendingShiftEvents();
    if (!pending && await _online()) {
      try {
        final fetchedAt = DateTime.now();
        _status = await repository.status();
        _hasStatus = true;
        _local = false;
        _error = null;
        await _saveSnapshot(_status);
        await _cacheWageInfo(fetchedAt);
        if (_status.open) {
          _pendingPayout = null;
        } else {
          try {
            final preview = await repository.payoutPreview();
            _pendingPayout = preview.totalAmount > 0 ? preview : null;
          } catch (_) {
            _pendingPayout = null;
          }
        }
        _loaded = true;
        notifyListeners();
        return;
      } catch (e) {
        if (!_offlineCapable || !ApiClient.isConnectionFailure(e)) {
          _error = apiErrorMessage(e, 'Не удалось загрузить статус смены');
          _loaded = true;
          notifyListeners();
          return;
        }
      }
    }
    await _loadSnapshot();
    if (_payoutStore != null) _corrections = [..._corrections, ...await _payoutStore.takeCorrections(adminId!)];
    _loaded = true;
    notifyListeners();
  }

  /// Keeps locally what an offline payout needs (docs 14.4): today's server
  /// figures, the wage settings, the commission scale, shift starts.
  Future<void> _cacheWageInfo(DateTime fetchedAt) async {
    final payoutStore = _payoutStore;
    if (payoutStore == null || adminId == null) return;
    final id = adminId!;
    try {
      await payoutStore.saveServerFigures(id, _status, fetchedAt);
      await payoutStore.pruneSyncedSales(id, fetchedAt);
      if (_status.open && _status.startedAt != null) await payoutStore.recordShiftStart(id, _status.startedAt!);
      if (_status.wageSettings != null) await payoutStore.saveSettings(id, _status.wageSettings!);
      _corrections = [..._corrections, ...await payoutStore.takeCorrections(id)];
    } catch (_) {}
    // Profile / commission scale change rarely: at most every 30 minutes.
    if (_wageInfoAt != null && DateTime.now().difference(_wageInfoAt!) < const Duration(minutes: 30)) return;
    _wageInfoAt = DateTime.now();
    try {
      final settings = WageSettings.fromServer(await repository.profile());
      if (settings != null && _status.wageSettings == null) await payoutStore.saveSettings(id, settings);
    } catch (_) {}
    try {
      final tiers = CommissionTier.listFromServer(await repository.commissionTiers(id));
      if (tiers != null) await payoutStore.saveTiers(id, tiers);
    } catch (_) {
      // Often forbidden for a cashier - the last known percent is used then.
    }
  }

  /// The payout computed on this terminal, for when the server can't be
  /// reached (docs 14.4). [shiftStartedAt]/[shiftSettings] describe the
  /// shift being closed (read them BEFORE ending it). Null without offline
  /// support.
  Future<OfflinePayoutEstimate?> estimateOfflinePayout({
    DateTime? shiftStartedAt,
    WageSettings? shiftSettings,
    DateTime? now,
  }) async {
    final payoutStore = _payoutStore;
    if (payoutStore == null || syncEngine == null || adminId == null) return null;
    final id = adminId!;
    final at = (now ?? DateTime.now()).toUtc();
    final today = utcDay(at);
    final server = await payoutStore.serverFigures(id);
    final serverToday = server != null && utcDay(server.fetchedAt) == today;

    final sales = (serverToday ? server.todaySales : 0) +
        await syncEngine!.unsyncedSalesTotal(id, at) +
        await payoutStore.syncedSalesAfter(id, serverToday ? server.fetchedAt : null, at);
    final paid = await payoutStore.paidOn(id, at);
    final first = shiftStartedAt == null || await payoutStore.isFirstShiftOfDay(id, shiftStartedAt);

    return computeOfflinePayout(
      now: at,
      shiftStartedAt: shiftStartedAt?.toUtc(),
      firstShiftToday: first,
      settings: shiftSettings ?? await payoutStore.settings(id),
      fallbackWage: serverToday ? server.todayWage : 0,
      todaySales: sales,
      tiers: await payoutStore.tiers(id),
      fallbackPercent: serverToday ? server.percent : (server?.percent ?? 0),
      paidWage: paid.wage,
      paidCommission: paid.commission,
    );
  }

  /// Hands out an offline payout: queued as `finish-work` with the estimate
  /// (after the shift's end), booked as paid today locally.
  Future<void> payOutOffline(OfflinePayoutEstimate estimate) async {
    if (!_offlineCapable) throw StateError('Нет связи с сервером');
    await syncEngine!.enqueueShiftEvent(
      adminId: adminId!,
      type: 'finish',
      occurredAt: DateTime.now(),
      payload: estimate.toJson(),
    );
    await _payoutStore!.addPaid(adminId!, estimate.computedAt,
        wage: estimate.wageAmount, commission: estimate.commissionAmount);
    _pendingPayout = null;
    notifyListeners();
    unawaited(_syncInBackground());
  }

  /// The register by the books for the cash count (docs §16): balance +
  /// recent sales; offline a saved copy plus what's still queued. null if
  /// unknown.
  ///
  /// [atShiftStart]: also what the previous shift left - from the server's
  /// shift-end recount or this terminal's own record of it; with no register
  /// data at all that count (plus cash queued since) is the expected amount.
  Future<CashCheck?> cashCheck({int? warehouseId, bool atShiftStart = false}) async {
    ShiftEndCount? local;
    if (atShiftStart && warehouseId != null) {
      try {
        final json = await store?.readMap(_shiftEndKey(warehouseId));
        if (json != null) local = ShiftEndCount.fromJson(json);
      } catch (_) {}
    }
    Future<CashCheck?> fromLocalOnly() async {
      if (local == null) return null;
      final since = syncEngine == null ? 0.0 : await syncEngine!.unsyncedCashSince(local!.at);
      return CashCheck(expected: local!.amount + since, asOf: local!.at, sales: const [], lastShiftEnd: local);
    }

    try {
      final data = await repository.cashRegister(warehouseId: warehouseId).timeout(const Duration(seconds: 6));
      if (data == null) return fromLocalOnly();
      // Still queued = not in the server's balance (nor in a saved copy of
      // it): offline sales and payouts.
      final pending = syncEngine == null ? 0.0 : await syncEngine!.unsyncedCashSince(null);
      final check = CashCheck.fromRegister(data, pendingCash: pending);
      return atShiftStart ? check.withLocalShiftEnd(local) : CashCheck(expected: check.expected, asOf: check.asOf, sales: check.sales);
    } catch (_) {
      return fromLocalOnly();
    }
  }

  static String _shiftEndKey(int warehouseId) => 'cash.shift_end.$warehouseId';

  /// Online payout (`finish-work`); booked as paid today locally too.
  Future<ShiftPayout> finishWork() async {
    final result = await repository.finishWork();
    if (_payoutStore != null && adminId != null) {
      await _payoutStore.addPaid(adminId!, DateTime.now(), wage: result.wageAmount, commission: result.commissionAmount);
    }
    await refresh();
    return result;
  }

  Future<void> _loadSnapshot() async {
    if (!_offlineCapable) return;
    final json = await store!.readMap(_snapshotKey);
    _status = json == null ? ShiftStatus.closed : ShiftStatus.fromSnapshot(json);
    _hasStatus = true;
    _local = true;
    _error = null;
    _pendingPayout = null;
  }

  Future<void> _saveSnapshot(ShiftStatus status, {int? warehouseId}) async {
    if (!_offlineCapable) return;
    await store!.write(_snapshotKey, status.toSnapshot(warehouseId: warehouseId));
  }

  /// Warehouses for the shift-start picker; cached for offline use.
  Future<List<WarehouseOption>> warehouses() async {
    try {
      final list = await repository.warehouses();
      await store?.write('warehouses', [
        for (final w in list) {'id': w.id, 'name': w.name},
      ]);
      return list;
    } catch (e) {
      final cached = await store?.readList('warehouses');
      if (cached == null || (!ApiClient.isConnectionFailure(e) && store == null)) rethrow;
      return [
        for (final w in cached.cast<Map>()) WarehouseOption(id: (w['id'] as num).toInt(), name: '${w['name']}'),
      ];
    }
  }

  /// Opens a shift - on the server if it's reachable, otherwise locally
  /// (queued for sync). [warehouseName] is only used for the local snapshot.
  Future<void> start({int? warehouseId, String? warehouseName, double? actualCash}) async {
    if (!await _hasPendingShiftEvents() && await _online()) {
      try {
        await repository.start(warehouseId: warehouseId, actualCash: actualCash);
        await refresh();
        return;
      } catch (e) {
        if (!_offlineCapable || !ApiClient.isConnectionFailure(e)) rethrow;
      }
    }
    if (!_offlineCapable) throw StateError('Нет связи с сервером');
    final now = DateTime.now();
    await syncEngine!.enqueueShiftEvent(
      adminId: adminId!,
      type: 'start',
      warehouseId: warehouseId,
      occurredAt: now,
      payload: actualCash == null ? null : {'actual_cash': actualCash},
    );
    await _payoutStore?.recordShiftStart(adminId!, now);
    _status = ShiftStatus(open: true, startedAt: now.toUtc(), warehouseName: warehouseName, warehouseId: warehouseId);
    _local = true;
    _loaded = true;
    _hasStatus = true;
    _error = null;
    await _saveSnapshot(_status, warehouseId: warehouseId);
    notifyListeners();
    unawaited(_syncInBackground());
  }

  /// Push the queue and re-read the state; failures just mean "try later".
  Future<void> _syncInBackground() async {
    try {
      await syncEngine!.syncNow();
      await refresh();
    } catch (_) {}
  }

  /// Closes the shift. First tries to push everything still queued, so the
  /// server sees the shift's sales before it closes. Returns true if the
  /// shift was closed ON THE SERVER (the payout can be computed right away),
  /// false if it was closed locally and will be synced later.
  Future<bool> end() async {
    var pending = 0;
    if (_offlineCapable) {
      await syncEngine!.syncNow().timeout(const Duration(seconds: 30), onTimeout: () => false);
      // Anything of this admin still unsynced (sales, an earlier start...)
      // has to reach the server BEFORE the shift closes there - so the end
      // is queued behind it instead of being sent now.
      pending = await syncEngine!.pendingFor(adminId!);
    }
    if (pending == 0 && await _online()) {
      try {
        await repository.end();
        await refresh();
        return true;
      } catch (e) {
        if (!_offlineCapable || !ApiClient.isConnectionFailure(e)) rethrow;
      }
    }
    if (!_offlineCapable) throw StateError('Нет связи с сервером');
    await syncEngine!.enqueueShiftEvent(adminId: adminId!, type: 'end', occurredAt: DateTime.now());
    _status = ShiftStatus(
      open: false,
      todayWage: _status.todayWage,
      commissionAmount: _status.commissionAmount,
      todaySales: _status.todaySales,
      applicablePercent: _status.applicablePercent,
    );
    _local = true;
    await _saveSnapshot(_status);
    notifyListeners();
    unawaited(_syncInBackground());
    return false;
  }

  /// Counted cash AFTER the payout (docs §16/§18) - separate from [end] on
  /// purpose, see [ShiftRepository.recordActualCash]. Queued for later
  /// replay if the server can't be reached right now; never blocks the
  /// payout the cashier already received.
  Future<void> recordActualCash(double actualCash, {int? warehouseId, String? countedBy}) async {
    if (warehouseId != null) {
      try {
        await store?.write(
          _shiftEndKey(warehouseId),
          ShiftEndCount(amount: actualCash, at: DateTime.now(), by: countedBy).toJson(),
        );
      } catch (_) {}
    }
    // Anything of this admin still queued (an offline payout, the shift
    // end, sales) must reach the server FIRST: a count sent ahead of a
    // queued payout gets the wage debited a second time (docs §18), ahead of
    // a queued cash sale - that sale added on top of the count. So it
    // queues behind them instead of going out now.
    final pending = _offlineCapable ? await syncEngine!.pendingFor(adminId!) : 0;
    if (pending == 0 && await _online()) {
      try {
        await repository.recordActualCash(actualCash);
        return;
      } catch (e) {
        if (!_offlineCapable || !ApiClient.isConnectionFailure(e)) rethrow;
      }
    }
    if (!_offlineCapable) throw StateError('Нет связи с сервером');
    await syncEngine!.enqueueShiftEvent(
      adminId: adminId!,
      type: 'actual_cash',
      occurredAt: DateTime.now(),
      payload: {'actual_cash': actualCash},
    );
  }
}

/// Strip under the app bar: shift state, elapsed time, what the seller has
/// earned today, and the "Начать смену" / "Завершить смену" actions.
class ShiftBar extends StatefulWidget {
  const ShiftBar({
    super.key,
    required this.controller,
    required this.warehouseIds,
    this.printerService,
    this.adminName,
  });

  final ShiftController controller;

  /// Prints the payout slip («Печать расписки»); none = no print button.
  final ReceiptPrinterService? printerService;

  /// The seller's name on the payout slip.
  final String? adminName;

  /// Warehouses the admin is pinned to (empty = unrestricted).
  final List<int> warehouseIds;

  @override
  State<ShiftBar> createState() => _ShiftBarState();
}

class _ShiftBarState extends State<ShiftBar> {
  Timer? _tick;
  Timer? _poll;
  bool _busy = false;

  /// Warehouse of the last open shift - printed on the payout slip, which
  /// is issued after the shift is already closed.
  String? _lastWarehouseName;

  /// Warehouse of the last open shift - its register is the one counted
  /// after the payout, when the shift is already closed.
  int? _lastWarehouseId;

  ShiftController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onChanged);
    unawaited(_controller.refresh());
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_controller.status.open && mounted) setState(() {});
    });
    _poll = Timer.periodic(const Duration(minutes: 1), (_) => _controller.refresh());
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    _tick?.cancel();
    _poll?.cancel();
    super.dispose();
  }

  void _onChanged() {
    if (!mounted) return;
    setState(() {});
    if (_controller.corrections.isNotEmpty && !_showingCorrections) {
      _showingCorrections = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _showCorrections());
    }
  }

  bool _showingCorrections = false;

  /// An offline payout reached the server and its total came out different
  /// (usually a penalty or another day at sync, docs 14.4/14.6).
  Future<void> _showCorrections() async {
    final list = _controller.takeCorrections();
    if (!mounted || list.isEmpty) {
      _showingCorrections = false;
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Зарплата уточнена'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final c in list)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'Выплата, оформленная без связи ${_fmtDate(c.estimate.computedAt.toLocal())}: '
                  'на кассе посчитано ${formatMoney(c.estimate.totalAmount)}, '
                  'по расчёту сервера — ${formatMoney(c.actualTotal)}.',
                  style: const TextStyle(fontSize: 16),
                ),
              ),
            Text('Окончательная сумма — по серверу. Расхождение видно супер-админу в разделе «Расхождения зарплаты».',
                style: TextStyle(color: Colors.grey.shade700)),
          ],
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Понятно'))],
      ),
    );
    _showingCorrections = false;
  }

  static String _fmtDate(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(t.day)}.${two(t.month)} в ${two(t.hour)}:${two(t.minute)}';
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.red.shade700),
    );
  }

  Future<void> _startShift() async {
    setState(() => _busy = true);
    try {
      int? warehouseId;
      String? warehouseName;
      List<WarehouseOption> all = const [];
      try {
        all = await _controller.warehouses();
      } catch (_) {
        // Picker needs the list; with exactly one pinned warehouse the
        // server resolves it itself, so we can go on without names.
        if (widget.warehouseIds.length != 1) rethrow;
      }
      if (widget.warehouseIds.length == 1) {
        final pinned = all.where((w) => w.id == widget.warehouseIds.first);
        warehouseName = pinned.isEmpty ? null : pinned.first.name;
      } else {
        final options =
            widget.warehouseIds.isEmpty ? all : all.where((w) => widget.warehouseIds.contains(w.id)).toList();
        if (options.isEmpty) {
          _showError('Нет доступных складов для начала смены');
          return;
        }
        WarehouseOption? picked;
        if (options.length == 1) {
          picked = options.first;
        } else {
          if (!mounted) return;
          final id = await _pickWarehouse(options);
          if (id == null) return;
          picked = options.firstWhere((w) => w.id == id);
        }
        warehouseId = picked.id;
        warehouseName = picked.name;
      }
      if (!mounted) return;
      final actualCash = await askActualCash(
        context,
        title: 'Наличные на начало смены',
        hint: 'Посчитайте наличные в кассе и введите сумму.',
        check: _controller.cashCheck(
          warehouseId: warehouseId ?? (widget.warehouseIds.length == 1 ? widget.warehouseIds.first : null),
          atShiftStart: true,
        ),
        onOpenOrder: _openOrder,
        showLastShift: true,
      );
      if (actualCash == null) return;
      await _controller.start(warehouseId: warehouseId, warehouseName: warehouseName, actualCash: actualCash);
      if (_controller.isLocal && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Нет связи с сервером — смена начата офлайн и будет отправлена при появлении связи'),
        ));
      }
    } catch (e) {
      _showError(apiErrorMessage(e, 'Не удалось начать смену'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<int?> _pickWarehouse(List<WarehouseOption> options) {
    return showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('На каком складе вы сейчас работаете?'),
        children: [
          for (final w in options)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, w.id),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(w.name, style: const TextStyle(fontSize: 16)),
              ),
            ),
        ],
      ),
    );
  }

  /// Same order as the web admin's "Моя смена" page: end the shift first
  /// (that's when the server accrues the shift wage), then show the payout
  /// breakdown and fix it with finish-work. The cash count happens LAST, in
  /// [_askAndRecordActualCash] - never before the payout, or it debits the
  /// wage a second time from an already-net count (docs §16/§18).
  Future<void> _endShift() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Завершить смену?'),
        content: const Text('Смена будет закрыта, после этого продажи станут недоступны до начала новой смены.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Отмена')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Завершить смену'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    // What the offline payout needs about this shift - gone once it's closed.
    final startedAt = _controller.status.startedAt;
    final settings = _controller.status.wageSettings;
    setState(() => _busy = true);
    bool closedOnServer;
    try {
      closedOnServer = await _controller.end();
    } catch (e) {
      _showError(apiErrorMessage(e, 'Не удалось завершить смену'));
      if (mounted) setState(() => _busy = false);
      return;
    }
    if (mounted) setState(() => _busy = false);
    if (closedOnServer) {
      await _issuePayout(startedAt: startedAt, settings: settings);
    } else {
      await _issueOfflinePayout(startedAt: startedAt, settings: settings);
    }
  }

  /// Asks what's physically left in the till and sends it - called only
  /// AFTER the payout is already handed out, never before (docs §16/§18:
  /// this is what fixed the double-deduction bug). Non-fatal: the payout
  /// already happened either way, a failure here just means the count has
  /// to be entered again later (e.g. a manual revision). Shows the expected
  /// cash (already net of this payout), the difference and orders of that
  /// amount.
  Future<void> _askAndRecordActualCash() async {
    if (!mounted) return;
    final actualCash = await askActualCash(
      context,
      title: 'Наличные на конец смены',
      hint: 'Заберите зарплату, затем посчитайте, сколько наличных осталось в кассе, и введите сумму.',
      check: _controller.cashCheck(warehouseId: _lastWarehouseId),
      onOpenOrder: _openOrder,
    );
    if (actualCash == null) return;
    try {
      await _controller.recordActualCash(actualCash, warehouseId: _lastWarehouseId, countedBy: widget.adminName);
    } catch (e) {
      if (mounted) _showError(apiErrorMessage(e, 'Зарплата выдана, но не удалось записать остаток кассы'));
    }
  }

  void _openOrder(int orderId) {
    showDialog<void>(
      context: context,
      builder: (_) => OrderDetailsDialog(orderId: orderId, repository: _controller.repository),
    );
  }

  Future<bool?> _printSlip(ShiftPayout payout, DateTime at, {bool offline = false}) async {
    final printer = widget.printerService;
    if (printer == null) return null;
    return printer.printPayoutSlip(
      payout: payout,
      cashierName: widget.adminName,
      warehouseName: _lastWarehouseName,
      timestamp: at,
      offline: offline,
    );
  }

  /// No server: the payout is computed here (docs 14.4), handed out now and
  /// sent as `finish-work` with this estimate at the next sync.
  Future<void> _issueOfflinePayout({DateTime? startedAt, WageSettings? settings}) async {
    if (!mounted) return;
    final estimate = await _controller.estimateOfflinePayout(shiftStartedAt: startedAt, shiftSettings: settings);
    if (!mounted) return;
    if (estimate == null) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Смена завершена офлайн'),
          content: const Text(
            'Связи с сервером нет. Смена и все продажи сохранены на этом компьютере и будут отправлены '
            'автоматически, когда связь появится.\n\n'
            'Зарплату можно будет оформить после синхронизации — кнопкой «Оформить выплату».',
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
        ),
      );
      return;
    }
    final payout = estimate.toPayout();
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => PayoutDialog(
        payout: payout,
        repository: _controller.repository,
        offline: true,
        approximate: estimate.approximate,
      ),
    );
    if (confirmed != true) return;
    try {
      await _controller.payOutOffline(estimate);
    } catch (e) {
      _showError(apiErrorMessage(e, 'Не удалось сохранить выплату'));
      return;
    }
    await _askAndRecordActualCash();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => PayoutDialog(
        payout: payout,
        repository: _controller.repository,
        paid: true,
        offline: true,
        approximate: estimate.approximate,
        onPrint: widget.printerService == null
            ? null
            : () async => await _printSlip(payout, estimate.computedAt.toLocal(), offline: true) ?? false,
      ),
    );
  }

  Future<void> _issuePayout({DateTime? startedAt, WageSettings? settings}) async {
    setState(() => _busy = true);
    try {
      final ShiftPayout preview;
      try {
        preview = await _controller.repository.payoutPreview();
      } on Object catch (e) {
        if (!ApiClient.isConnectionFailure(e)) rethrow;
        // Shift closed on the server, but the connection dropped before the
        // payout: compute it here.
        if (mounted) setState(() => _busy = false);
        await _issueOfflinePayout(startedAt: startedAt, settings: settings);
        return;
      }
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => PayoutDialog(payout: preview, repository: _controller.repository),
      );
      if (confirmed != true) return;
      final result = await _controller.finishWork();
      final paidAt = DateTime.now();
      await _askAndRecordActualCash();
      if (!mounted) return;
      final printer = widget.printerService;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => PayoutDialog(
          payout: result,
          repository: _controller.repository,
          paid: true,
          onPrint: printer == null
              ? null
              : () async => await _printSlip(result, paidAt) ?? false,
        ),
      );
    } catch (e) {
      _showError(apiErrorMessage(e, 'Не удалось рассчитать выплату'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _elapsed(DateTime? startedAt) {
    if (startedAt == null) return '';
    final seconds = DateTime.now().toUtc().difference(startedAt).inSeconds.clamp(0, 1 << 31);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(seconds ~/ 3600)}:${two(seconds % 3600 ~/ 60)}:${two(seconds % 60)}';
  }

  @override
  Widget build(BuildContext context) {
    final status = _controller.status;
    final open = status.open;
    if (open && status.warehouseName != null) _lastWarehouseName = status.warehouseName;
    if (open && status.warehouseId != null) _lastWarehouseId = status.warehouseId;
    final scheme = Theme.of(context).colorScheme;

    final List<Widget> info;
    if (!_controller.loaded) {
      info = [const Text('Загрузка смены…')];
    } else if (open) {
      info = [
        Icon(Icons.circle, size: 12, color: Colors.green.shade600),
        const SizedBox(width: 8),
        const Text('Смена открыта', style: TextStyle(fontWeight: FontWeight.w600)),
        if (_controller.isLocal) ...[
          const SizedBox(width: 8),
          Tooltip(
            message: 'Данные смены ещё не отправлены на сервер',
            child: Icon(Icons.cloud_off, size: 18, color: Colors.orange.shade800),
          ),
        ],
        if (status.warehouseName != null) ...[
          const SizedBox(width: 16),
          const Icon(Icons.warehouse_outlined, size: 18),
          const SizedBox(width: 4),
          Text(status.warehouseName!),
        ],
        const SizedBox(width: 16),
        const Icon(Icons.timer_outlined, size: 18),
        const SizedBox(width: 4),
        Text(_elapsed(status.startedAt), style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
        if (!_controller.isLocal) ...[
          const SizedBox(width: 16),
          Text('Заработано сегодня: ', style: TextStyle(color: Colors.grey.shade700)),
          Text(formatMoney(status.earnedToday), style: const TextStyle(fontWeight: FontWeight.w700)),
        ],
      ];
    } else {
      info = [
        Icon(Icons.circle, size: 12, color: Colors.grey.shade500),
        const SizedBox(width: 8),
        const Text('Смена не начата — продажи недоступны', style: TextStyle(fontWeight: FontWeight.w600)),
        if (_controller.pendingPayout != null) ...[
          const SizedBox(width: 16),
          Text('К выдаче продавцу: ', style: TextStyle(color: Colors.grey.shade700)),
          Text(formatMoney(_controller.pendingPayout!.totalAmount), style: const TextStyle(fontWeight: FontWeight.w700)),
        ],
        if (_controller.error != null) ...[
          const SizedBox(width: 16),
          Flexible(
            child: Text(_controller.error!, style: const TextStyle(color: Colors.red), overflow: TextOverflow.ellipsis),
          ),
        ],
      ];
    }

    return Material(
      color: open ? Colors.green.shade50 : scheme.surfaceContainerHighest.withValues(alpha: 0.5),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Expanded(child: Row(children: info)),
            if (_controller.loaded && !open && _controller.pendingPayout != null) ...[
              OutlinedButton.icon(
                onPressed: _busy ? null : _issuePayout,
                icon: const Icon(Icons.payments_outlined),
                label: const Text('Оформить выплату'),
              ),
              const SizedBox(width: 8),
            ],
            if (_controller.loaded)
              open
                  ? FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600),
                      onPressed: _busy ? null : _endShift,
                      icon: const Icon(Icons.stop_circle_outlined),
                      label: const Text('Завершить смену'),
                    )
                  : FilledButton.icon(
                      onPressed: _busy ? null : _startShift,
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('Начать смену'),
                    ),
          ],
        ),
      ),
    );
  }
}
