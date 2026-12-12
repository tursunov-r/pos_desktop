import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/connectivity/connectivity_service.dart';
import '../../core/db/local_store.dart';
import '../../core/format/money.dart';
import '../../core/network/api_client.dart';
import '../sync/sync_engine.dart';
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
        _status = await repository.status();
        _hasStatus = true;
        _local = false;
        _error = null;
        await _saveSnapshot(_status);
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
    _loaded = true;
    notifyListeners();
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
  Future<void> start({int? warehouseId, String? warehouseName}) async {
    if (!await _hasPendingShiftEvents() && await _online()) {
      try {
        await repository.start(warehouseId: warehouseId);
        await refresh();
        return;
      } catch (e) {
        if (!_offlineCapable || !ApiClient.isConnectionFailure(e)) rethrow;
      }
    }
    if (!_offlineCapable) throw StateError('Нет связи с сервером');
    final now = DateTime.now();
    await syncEngine!.enqueueShiftEvent(adminId: adminId!, type: 'start', warehouseId: warehouseId, occurredAt: now);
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
}

/// Strip under the app bar: shift state, elapsed time, what the seller has
/// earned today, and the "Начать смену" / "Завершить смену" actions.
class ShiftBar extends StatefulWidget {
  const ShiftBar({super.key, required this.controller, required this.warehouseIds});

  final ShiftController controller;

  /// Warehouses the admin is pinned to (empty = unrestricted).
  final List<int> warehouseIds;

  @override
  State<ShiftBar> createState() => _ShiftBarState();
}

class _ShiftBarState extends State<ShiftBar> {
  Timer? _tick;
  Timer? _poll;
  bool _busy = false;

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
    if (mounted) setState(() {});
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
      await _controller.start(warehouseId: warehouseId, warehouseName: warehouseName);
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
  /// breakdown and fix it with finish-work.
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
    if (confirmed != true) return;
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
      await _issuePayout();
    } else if (mounted) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Смена завершена офлайн'),
          content: const Text(
            'Связи с сервером нет. Смена и все продажи сохранены на этом компьютере и будут отправлены '
            'автоматически, когда связь появится (статус — кнопка «Синхронизация» слева).\n\n'
            'Зарплату можно будет оформить после синхронизации — кнопкой «Оформить выплату».',
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
        ),
      );
    }
  }

  Future<void> _issuePayout() async {
    setState(() => _busy = true);
    try {
      final preview = await _controller.repository.payoutPreview();
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => _PayoutDialog(preview: preview),
      );
      if (confirmed != true) return;
      final result = await _controller.repository.finishWork();
      await _controller.refresh();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Выплата оформлена'),
          content: Text(
            result.totalAmount > 0
                ? 'К выдаче: ${formatMoney(result.totalAmount)}.\n'
                    'Наличные выдаются из кассы склада после подтверждения старшим администратором.'
                : 'Начислений к выдаче нет.',
            style: const TextStyle(fontSize: 18),
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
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

class _PayoutDialog extends StatelessWidget {
  const _PayoutDialog({required this.preview});

  final ShiftPayout preview;

  @override
  Widget build(BuildContext context) {
    Widget row(String label, double value, {bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label, style: TextStyle(fontSize: bold ? 20 : 16, fontWeight: bold ? FontWeight.w700 : null)),
              Text(formatMoney(value),
                  style: TextStyle(fontSize: bold ? 20 : 16, fontWeight: bold ? FontWeight.w700 : FontWeight.w600)),
            ],
          ),
        );

    return AlertDialog(
      title: const Text('Зарплата продавца'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            row('ЗП за смены', preview.wageAmount),
            row('Комиссия с продаж (${preview.applicablePercent.toStringAsFixed(preview.applicablePercent % 1 == 0 ? 0 : 1)}%)',
                preview.commissionAmount),
            const Divider(height: 24),
            row('Итого к выдаче', preview.totalAmount, bold: true),
            if (preview.totalAmount <= 0)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('Начислять нечего — за сегодня уже всё оформлено или начислений нет.'),
              ),
          ],
        ),
      ),
      actions: [
        if (preview.totalAmount > 0)
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Позже')),
        FilledButton(
          onPressed: () => Navigator.pop(context, preview.totalAmount > 0),
          child: Text(preview.totalAmount > 0 ? 'Оформить выплату' : 'OK'),
        ),
      ],
    );
  }
}
