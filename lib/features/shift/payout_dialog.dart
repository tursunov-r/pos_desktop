import 'package:material_ui/material_ui.dart';

import '../../core/format/money.dart';
import '../../core/i18n/labels.dart';
import '../receipt/payout_slip_formatter.dart' show formatPercent;
import 'shift_repository.dart';

const _paymentMethodLabels = {
  'cash_on_delivery': 'Наличные',
  'cash': 'Наличные',
  'card_terminal': 'Картой',
  'card': 'Картой',
  'mixed': 'Смешанная',
};

String _two(int v) => v.toString().padLeft(2, '0');
String _dateTime(DateTime? t) =>
    t == null ? '' : '${_two(t.day)}.${_two(t.month)}.${t.year} ${_two(t.hour)}:${_two(t.minute)}';
String _time(DateTime? t) => t == null ? '' : '${_two(t.hour)}:${_two(t.minute)}';

/// The seller's payout breakdown: wage, commission (expandable into the
/// orders it was earned on), penalties (expandable, with reasons) and the
/// total. Every order number opens the order.
///
/// [paid] false = preview before «Оформить выплату» (pops `true` to
/// confirm, `false` to postpone); true = the result of finish-work, already
/// taken from the till, with «Печать расписки» when [onPrint] is given.
class PayoutDialog extends StatefulWidget {
  const PayoutDialog({
    super.key,
    required this.payout,
    required this.repository,
    this.paid = false,
    this.offline = false,
    this.approximate = false,
    this.onPrint,
  });

  final ShiftPayout payout;
  final ShiftRepository repository;
  final bool paid;

  /// Computed on this terminal without the server (docs 14.4): a preview,
  /// settled by `finish-work` at the next sync.
  final bool offline;

  /// [offline] with a fallback for the wage settings or commission scale.
  final bool approximate;

  /// Prints the slip; resolves to whether it reached the printer.
  final Future<bool> Function()? onPrint;

  @override
  State<PayoutDialog> createState() => _PayoutDialogState();
}

class _PayoutDialogState extends State<PayoutDialog> {
  bool _showOrders = false;
  bool _showPenalties = false;
  bool _printing = false;

  ShiftPayout get p => widget.payout;

  Future<void> _print() async {
    setState(() => _printing = true);
    final ok = await widget.onPrint!();
    if (!mounted) return;
    setState(() => _printing = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(ok
          ? 'Расписка отправлена на печать'
          : 'Не удалось напечатать расписку — проверьте принтер в настройках принтера'),
    ));
  }

  void _openOrder(int orderId, {CommissionOrder? known}) {
    showDialog<void>(
      context: context,
      builder: (_) => OrderDetailsDialog(orderId: orderId, repository: widget.repository, known: known),
    );
  }

  Widget _row(String label, String value, {bool bold = false, Color? color, VoidCallback? onTap, bool? expanded}) {
    final style = TextStyle(
      fontSize: bold ? 20 : 16,
      fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
      color: color,
    );
    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: TextStyle(fontSize: bold ? 20 : 16, fontWeight: bold ? FontWeight.w700 : null)),
          ),
          Text(value, style: style),
          if (expanded != null) Icon(expanded ? Icons.expand_less : Icons.expand_more, size: 22),
        ],
      ),
    );
    return onTap == null ? content : InkWell(onTap: onTap, borderRadius: BorderRadius.circular(6), child: content);
  }

  Widget _orderLink(int orderId, {CommissionOrder? known}) => InkWell(
        onTap: () => _openOrder(orderId, known: known),
        child: Text(
          'Заказ №$orderId',
          style: TextStyle(color: Colors.blue.shade700, decoration: TextDecoration.underline, fontWeight: FontWeight.w600),
        ),
      );

  Widget _ordersList() {
    return Container(
      margin: const EdgeInsets.only(left: 8, bottom: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(8)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final o in p.commissionOrders)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  SizedBox(width: 120, child: _orderLink(o.orderId, known: o)),
                  SizedBox(width: 50, child: Text(_time(o.createdAt), style: TextStyle(color: Colors.grey.shade700))),
                  Expanded(
                    child: Text(
                      [
                        formatMoney(o.netAmount),
                        if (o.refundAmount > 0) '(возврат ${formatMoney(o.refundAmount)})',
                      ].join(' '),
                    ),
                  ),
                  Text('+${formatMoney(o.commissionEarned)}', style: const TextStyle(fontWeight: FontWeight.w600)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _penaltiesList() {
    return Container(
      margin: const EdgeInsets.only(left: 8, bottom: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: Colors.red.shade50, borderRadius: BorderRadius.circular(8)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final pen in p.penalties)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(pen.reason.isEmpty ? 'Штраф' : pen.reason),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            if (pen.orderId != null) ...[_orderLink(pen.orderId!), const SizedBox(width: 12)],
                            Text(_dateTime(pen.createdAt), style: TextStyle(color: Colors.grey.shade700)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Text('-${formatMoney(pen.amount)}',
                      style: TextStyle(fontWeight: FontWeight.w600, color: Colors.red.shade700)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasOrders = p.commissionOrders.isNotEmpty;
    final hasPenalties = p.penalties.isNotEmpty;
    final percent = formatPercent(p.applicablePercent);
    return AlertDialog(
      title: Text([
        widget.paid ? 'Выплата оформлена' : 'Зарплата продавца',
        if (widget.offline) '(без связи)',
      ].join(' ')),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.offline)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.orange.shade50,
                    border: Border.all(color: Colors.orange.shade300),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    [
                      'Выполнено офлайн — будет сверено при подключении.',
                      'Штрафы за возвраты здесь не учтены, их вычтет сервер.',
                      if (widget.approximate)
                        'Ставка или сетка комиссий на этом компьютере неизвестны — сумма приблизительная.',
                    ].join('\n'),
                    style: TextStyle(color: Colors.orange.shade900),
                  ),
                ),
              _row('Ставка (ЗП за смену)', formatMoney(p.wageAmount)),
              _row(
                'Комиссия $percent% с продаж ${formatMoney(p.todaySales)}',
                formatMoney(p.commissionAmount),
                onTap: hasOrders ? () => setState(() => _showOrders = !_showOrders) : null,
                expanded: hasOrders ? _showOrders : null,
              ),
              if (_showOrders) _ordersList(),
              if (hasPenalties || p.clawbackApplied > 0)
                _row(
                  'Штрафы за возвраты',
                  '-${formatMoney(p.clawbackApplied)}',
                  color: Colors.red.shade700,
                  onTap: hasPenalties ? () => setState(() => _showPenalties = !_showPenalties) : null,
                  expanded: hasPenalties ? _showPenalties : null,
                ),
              if (_showPenalties) _penaltiesList(),
              const Divider(height: 24),
              _row(widget.paid ? 'Выдано' : 'Итого к выдаче', formatMoney(p.totalAmount), bold: true),
              if (p.clawbackPending > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Остаток штрафов ${formatMoney(p.clawbackPending)} спишется со следующих выплат.',
                    style: TextStyle(color: Colors.red.shade700),
                  ),
                ),
              if (widget.paid && p.totalAmount > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                      widget.offline
                          ? 'Выдайте сумму продавцу из кассы. Списание из кассы склада и окончательный расчёт — при синхронизации.'
                          : 'Сумма уже списана из кассы склада — выдайте её продавцу сейчас.',
                      style: const TextStyle(fontSize: 16)),
                ),
              if (p.totalAmount <= 0)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('Начислять нечего — за сегодня уже всё оформлено или начислений нет.'),
                ),
              if (hasOrders || hasPenalties)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text('Нажмите на комиссию или штрафы, чтобы увидеть заказы.',
                      style: TextStyle(color: Colors.grey.shade600, fontSize: 13)),
                ),
            ],
          ),
        ),
      ),
      actions: widget.paid
          ? [
              if (widget.onPrint != null)
                OutlinedButton.icon(
                  onPressed: _printing ? null : _print,
                  icon: const Icon(Icons.print),
                  label: Text(_printing ? 'Печать…' : 'Печать расписки'),
                ),
              FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Готово')),
            ]
          : [
              if (p.totalAmount > 0)
                TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Позже')),
              FilledButton(
                onPressed: () => Navigator.pop(context, p.totalAmount > 0),
                child: Text(p.totalAmount > 0 ? 'Оформить выплату' : 'OK'),
              ),
            ],
    );
  }
}

/// An order opened from the payout breakdown: amounts, its lines and (for
/// a super-admin) the status history - who sold it, who returned it.
class OrderDetailsDialog extends StatefulWidget {
  const OrderDetailsDialog({super.key, required this.orderId, required this.repository, this.known});

  final int orderId;
  final ShiftRepository repository;

  /// Amounts already in the payout response - shown even when the order
  /// itself can't be loaded.
  final CommissionOrder? known;

  @override
  State<OrderDetailsDialog> createState() => _OrderDetailsDialogState();
}

class _OrderDetailsDialogState extends State<OrderDetailsDialog> {
  Map<String, dynamic>? _receipt;
  List<Map<String, dynamic>> _history = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _receipt = await widget.repository.orderReceipt(widget.orderId);
    } catch (e) {
      _error = apiErrorMessage(e, 'Не удалось загрузить заказ');
    }
    try {
      _history = await widget.repository.orderStatusHistory(widget.orderId);
    } catch (_) {
      // Super-admin only - nothing to show for a cashier.
    }
    if (mounted) setState(() => _loading = false);
  }

  static double _n(dynamic v) => v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '') ?? 0;

  static String _itemName(Map<String, dynamic> item) {
    final details = item['product_details'];
    final name = item['product_name'] ??
        item['name'] ??
        (details is Map ? details['name'] : null) ??
        (item['product'] is Map ? (item['product'] as Map)['name'] : null);
    final variant = item['variant']?.toString();
    final base = name?.toString() ?? 'Товар #${item['product_id']}';
    return variant == null || variant.isEmpty ? base : '$base ($variant)';
  }

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          SizedBox(width: 150, child: Text(k, style: TextStyle(color: Colors.grey.shade700))),
          Expanded(child: Text(v, style: const TextStyle(fontWeight: FontWeight.w600))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final order = (_receipt?['order'] as Map?)?.cast<String, dynamic>();
    final known = widget.known;
    final items = (_receipt?['items'] as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>());
    final created = known?.createdAt ?? parseServerTime(order?['created_at']);
    final amount = known?.orderAmount ?? _n(order?['order_amount']);
    final method = known?.paymentMethod ?? order?['payment_method']?.toString();
    final status = known?.orderStatus ?? order?['order_status']?.toString();

    return AlertDialog(
      title: Text('Заказ №${widget.orderId}'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (created != null) _kv('Дата', _dateTime(created)),
              if (status != null) _kv('Статус', orderStatusLabel(status)),
              if (amount > 0) _kv('Сумма заказа', formatMoney(amount)),
              if (method != null) _kv('Оплата', _paymentMethodLabels[method] ?? method),
              if (known != null && known.refundAmount > 0) _kv('Возвращено', formatMoney(known.refundAmount)),
              if (known != null) _kv('Засчитано в продажи', formatMoney(known.netAmount)),
              if (known != null) _kv('Комиссия с заказа', formatMoney(known.commissionEarned)),
              const SizedBox(height: 12),
              if (_loading)
                const Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator()))
              else if (_error != null)
                Text(_error!, style: const TextStyle(color: Colors.red))
              else ...[
                const Text('Товары', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                const SizedBox(height: 4),
                for (final item in items)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(children: [
                      Expanded(child: Text(_itemName(item))),
                      Text('${item['quantity'] ?? item['qty'] ?? ''} × ${formatMoney(_n(item['price']))}'),
                    ]),
                  ),
                if (_history.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  const Text('История', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                  const SizedBox(height: 4),
                  for (final h in _history)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Text([
                        _dateTime(parseServerTime(h['created_at'])),
                        orderStatusLabel((h['status'] ?? h['order_status'])?.toString()),
                        (h['admin_name'] ?? h['changed_by_name'] ?? h['user_name'])?.toString(),
                      ].where((s) => s != null && s.isNotEmpty).join(' · ')),
                    ),
                ],
              ],
            ],
          ),
        ),
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Закрыть'))],
    );
  }
}
