import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/money.dart';

/// What the cashier confirmed in [PaymentDialog] - maps 1:1 onto
/// `PosPlaceOrderRequest` (`payment_method`, `paid_amount`, `change_amount`,
/// `cash_amount`).
class PaymentResult {
  const PaymentResult({
    required this.paymentMethod,
    required this.paidAmount,
    required this.changeAmount,
    required this.cashAmount,
    required this.cardAmount,
  });

  /// `cash_on_delivery` | `card_terminal` | `mixed`
  final String paymentMethod;

  /// Cash handed over by the customer (card: the order total).
  final double paidAmount;
  final double changeAmount;

  /// Cash share of the order total (excludes change).
  final double cashAmount;
  final double cardAmount;
}

enum _Method { cash, card, mixed }

const _banknotes = [500, 1000, 2000, 5000, 10000, 20000];

/// Checkout step after "Оформить заказ": pick cash / card / mixed. Cash needs
/// the received amount (banknote shortcuts, custom amount, or "Без сдачи")
/// before the order can be confirmed; change is computed automatically.
class PaymentDialog extends StatefulWidget {
  const PaymentDialog({super.key, required this.total, this.offline = false});

  final double total;

  /// No server connection: every method is still available (a card terminal
  /// works on its own), the sale is just queued and synced later.
  final bool offline;

  @override
  State<PaymentDialog> createState() => _PaymentDialogState();
}

class _PaymentDialogState extends State<PaymentDialog> {
  _Method? _method;
  final _amountController = TextEditingController();
  final _amountFocus = FocusNode();

  double get _total => widget.total;
  double get _amount => double.tryParse(_amountController.text.replaceAll(',', '.').replaceAll(' ', '')) ?? 0;

  @override
  void initState() {
    super.initState();
    _amountController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _amountController.dispose();
    _amountFocus.dispose();
    super.dispose();
  }

  void _select(_Method method) {
    setState(() {
      _method = method;
      // Mixed: the cashier types the cash part themselves (nothing prefilled).
      _amountController.text = '';
    });
    if (method != _Method.card) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _amountFocus.requestFocus());
    }
  }

  String _plain(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

  void _setAmount(double v) => _setText(_plain(v));

  void _setText(String text) {
    _amountController.text = text;
    _amountController.selection = TextSelection.collapsed(offset: text.length);
    _amountFocus.requestFocus();
  }

  /// On-screen keypad (same keys as the web POS payment modal).
  void _keypad(String key) {
    final text = _amountController.text;
    switch (key) {
      case '⌫':
        if (text.isNotEmpty) _setText(text.substring(0, text.length - 1));
      case 'C':
        _setText('');
      case '.':
        if (!text.contains('.') && !text.contains(',')) _setText(text.isEmpty ? '0.' : '$text.');
      default:
        // Up to 2 decimals.
        final sep = text.indexOf(RegExp(r'[.,]'));
        if (sep != -1 && text.length - sep > 2) return;
        _setText(text == '0' ? key : text + key);
    }
  }

  bool get _canConfirm {
    switch (_method) {
      case null:
        return false;
      case _Method.cash:
        return _amount > 0 && _amount >= _total - 0.001;
      case _Method.card:
        return true;
      case _Method.mixed:
        return _amount > 0;
    }
  }

  void _confirm() {
    if (!_canConfirm) return;
    final PaymentResult result;
    switch (_method!) {
      case _Method.cash:
        result = PaymentResult(
          paymentMethod: 'cash_on_delivery',
          paidAmount: _amount,
          changeAmount: _amount - _total,
          cashAmount: _total,
          cardAmount: 0,
        );
      case _Method.card:
        result = PaymentResult(
          paymentMethod: 'card_terminal',
          paidAmount: _total,
          changeAmount: 0,
          cashAmount: 0,
          cardAmount: _total,
        );
      case _Method.mixed:
        final cash = _amount < _total ? _amount : _total;
        result = PaymentResult(
          paymentMethod: 'mixed',
          paidAmount: _amount,
          changeAmount: _amount > _total ? _amount - _total : 0,
          cashAmount: cash,
          cardAmount: _total - cash,
        );
    }
    Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter): _confirm,
        const SingleActivator(LogicalKeyboardKey.numpadEnter): _confirm,
      },
      child: AlertDialog(
        title: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('Оплата'),
            Text('К оплате: ${formatMoney(_total)}', style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
        content: SizedBox(
          width: 820,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  _methodButton(_Method.cash, Icons.payments_outlined, 'Наличные'),
                  const SizedBox(width: 8),
                  _methodButton(_Method.card, Icons.credit_card, 'Картой'),
                  const SizedBox(width: 8),
                  _methodButton(_Method.mixed, Icons.call_split, 'Смешанная'),
                ],
              ),
              if (widget.offline)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('Нет связи с сервером — заказ сохранится на кассе и отправится на сервер автоматически.',
                      style: TextStyle(color: Colors.orange)),
                ),
              const SizedBox(height: 20),
              if (_method == _Method.card)
                _cardSection()
              else if (_method != null)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: _method == _Method.cash ? _cashSection() : _mixedSection(),
                      ),
                    ),
                    const SizedBox(width: 20),
                    _buildKeypad(),
                  ],
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
          FilledButton(
            onPressed: _canConfirm ? _confirm : null,
            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 18)),
            child: const Text('Оформить заказ', style: TextStyle(fontSize: 16)),
          ),
        ],
      ),
    );
  }

  Widget _buildKeypad() {
    const keys = [
      ['7', '8', '9'],
      ['4', '5', '6'],
      ['1', '2', '3'],
      ['.', '0', '⌫'],
    ];
    Widget key(String k, {Color? color}) => Padding(
          padding: const EdgeInsets.all(4),
          child: SizedBox(
            width: 76,
            height: 60,
            child: OutlinedButton(
              key: ValueKey('keypad-$k'),
              style: OutlinedButton.styleFrom(padding: EdgeInsets.zero, foregroundColor: color),
              onPressed: () => _keypad(k),
              child: k == '⌫'
                  ? const Icon(Icons.backspace_outlined)
                  : Text(k, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600)),
            ),
          ),
        );
    // ExcludeFocus: keypad taps must not steal focus from the amount field
    // (physical keyboard input keeps going there).
    return ExcludeFocus(
      child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final row in keys) Row(mainAxisSize: MainAxisSize.min, children: [for (final k in row) key(k)]),
        Padding(
          padding: const EdgeInsets.all(4),
          child: SizedBox(
            width: 236,
            height: 48,
            child: OutlinedButton(
              key: const ValueKey('keypad-C'),
              style: OutlinedButton.styleFrom(foregroundColor: Colors.red.shade700),
              onPressed: () => _keypad('C'),
              child: const Text('Очистить', style: TextStyle(fontSize: 16)),
            ),
          ),
        ),
      ],
      ),
    );
  }

  Widget _methodButton(_Method method, IconData icon, String label, {bool enabled = true}) {
    final selected = _method == method;
    return Expanded(
      child: SizedBox(
        height: 72,
        child: selected
            ? FilledButton.icon(onPressed: () => _select(method), icon: Icon(icon), label: Text(label))
            : OutlinedButton.icon(
                onPressed: enabled ? () => _select(method) : null,
                icon: Icon(icon),
                label: Text(label),
              ),
      ),
    );
  }

  Widget _amountField(String label) => TextField(
        controller: _amountController,
        focusNode: _amountFocus,
        autofocus: true,
        style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
        decoration: InputDecoration(
          labelText: label,
          suffixText: 'тг',
          suffixIcon: IconButton(icon: const Icon(Icons.clear), onPressed: () => _amountController.clear()),
        ),
        onSubmitted: (_) => _confirm(),
      );

  List<Widget> _cashSection() {
    final change = _amount - _total;
    final enough = _amount > 0 && change >= -0.001;
    return [
      _amountField('Получено от покупателя'),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final note in _banknotes)
            OutlinedButton(
              onPressed: note >= _total - 0.001 ? () => _setAmount(note.toDouble()) : null,
              style: OutlinedButton.styleFrom(minimumSize: const Size(84, 48)),
              child: Text(formatMoney(note, withCurrency: false), style: const TextStyle(fontSize: 16)),
            ),
          FilledButton.tonal(
            onPressed: () => _setAmount(_total),
            style: FilledButton.styleFrom(minimumSize: const Size(120, 48)),
            child: const Text('Без сдачи', style: TextStyle(fontSize: 16)),
          ),
        ],
      ),
      const SizedBox(height: 20),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: enough ? Colors.green.shade50 : Colors.grey.shade100,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(enough || _amount == 0 ? 'Сдача' : 'Не хватает',
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
            Text(
              _amount == 0 ? '—' : formatMoney(change.abs()),
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                color: enough ? Colors.green.shade800 : Colors.red.shade700,
              ),
            ),
          ],
        ),
      ),
    ];
  }

  Widget _cardSection() => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Colors.blue.shade50, borderRadius: BorderRadius.circular(12)),
        child: Text(
          'Проведите оплату ${formatMoney(_total)} на терминале и нажмите «Оформить заказ».',
          style: const TextStyle(fontSize: 18),
        ),
      );

  List<Widget> _mixedSection() {
    final cash = _amount < _total ? _amount : _total;
    final card = _total - cash;
    final change = _amount > _total ? _amount - _total : 0.0;
    Widget line(String label, double value, {Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label, style: const TextStyle(fontSize: 18)),
              Text(formatMoney(value), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: color)),
            ],
          ),
        );
    return [
      _amountField('Наличными получено'),
      const SizedBox(height: 16),
      line('Картой', card, color: Colors.blue.shade800),
      if (change > 0) line('Сдача', change, color: Colors.green.shade800),
    ];
  }
}
