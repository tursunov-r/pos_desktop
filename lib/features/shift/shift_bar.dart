import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/format/money.dart';
import 'shift_repository.dart';

/// Holds the current admin's shift status so both the shift bar and the POS
/// screen (which refreshes it after every sale, since commission grows with
/// sales) see the same state.
class ShiftController extends ChangeNotifier {
  ShiftController({required this.repository});

  final ShiftRepository repository;

  ShiftStatus _status = ShiftStatus.closed;
  bool _loaded = false;
  bool _hasStatus = false;
  String? _error;
  ShiftPayout? _pendingPayout;

  ShiftStatus get status => _status;
  bool get loaded => _loaded;
  String? get error => _error;

  /// Wage/commission accrued but not yet paid out (only looked up while no
  /// shift is open - e.g. the shift was ended but "Выдать" was postponed).
  ShiftPayout? get pendingPayout => _pendingPayout;

  /// True once the server has confirmed there's no open shift. While the
  /// status is unknown (offline, never reached the server) sales aren't
  /// blocked - the offline-sales flow has to keep working.
  bool get blocksSales => _hasStatus && !_status.open;

  Future<void> refresh() async {
    try {
      _status = await repository.status();
      _hasStatus = true;
      _error = null;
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
    } catch (e) {
      _error = apiErrorMessage(e, 'Не удалось загрузить статус смены');
    }
    _loaded = true;
    notifyListeners();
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
      if (widget.warehouseIds.length != 1) {
        final all = await _controller.repository.warehouses();
        final options =
            widget.warehouseIds.isEmpty ? all : all.where((w) => widget.warehouseIds.contains(w.id)).toList();
        if (options.isEmpty) {
          _showError('Нет доступных складов для начала смены');
          return;
        }
        if (options.length == 1) {
          warehouseId = options.first.id;
        } else {
          if (!mounted) return;
          warehouseId = await _pickWarehouse(options);
          if (warehouseId == null) return;
        }
      }
      await _controller.repository.start(warehouseId: warehouseId);
      await _controller.refresh();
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
    try {
      await _controller.repository.end();
      await _controller.refresh();
    } catch (e) {
      _showError(apiErrorMessage(e, 'Не удалось завершить смену'));
      if (mounted) setState(() => _busy = false);
      return;
    }
    if (mounted) setState(() => _busy = false);
    await _issuePayout();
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
        const SizedBox(width: 16),
        Text('Заработано сегодня: ', style: TextStyle(color: Colors.grey.shade700)),
        Text(formatMoney(status.earnedToday), style: const TextStyle(fontWeight: FontWeight.w700)),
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
