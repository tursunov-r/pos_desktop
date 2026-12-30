import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/money.dart';
import 'cash_check.dart';

/// Asks how much cash is physically in the register right now (docs §16:
/// `actual_cash` on shift start/end, booked by the server as a recount).
/// Pops the amount, or null if cancelled.
///
/// [check] - the register by the books: shows the expected cash, the
/// shortage/surplus as the amount is typed and orders of exactly that
/// amount (possibly booked with the wrong payment method); [onOpenOrder]
/// opens one of them.
Future<double?> askActualCash(
  BuildContext context, {
  required String title,
  required String hint,
  Future<CashCheck?>? check,
  void Function(int orderId)? onOpenOrder,
  bool showLastShift = false,
}) => showDialog<double>(
  context: context,
  barrierDismissible: false,
  builder: (context) => ActualCashDialog(
        title: title,
        hint: hint,
        check: check,
        onOpenOrder: onOpenOrder,
        showLastShift: showLastShift,
      ),
);

class ActualCashDialog extends StatefulWidget {
  const ActualCashDialog({
    super.key,
    required this.title,
    required this.hint,
    this.check,
    this.onOpenOrder,
    this.showLastShift = false,
  });

  final String title;
  final String hint;
  final Future<CashCheck?>? check;
  final void Function(int orderId)? onOpenOrder;

  /// Start of a shift: show what the previous shift left in the drawer.
  final bool showLastShift;

  @override
  State<ActualCashDialog> createState() => _ActualCashDialogState();
}

class _ActualCashDialogState extends State<ActualCashDialog> {
  final _controller = TextEditingController();
  final _focus = FocusNode();

  CashCheck? _check;
  bool _checkLoading = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() {}));
    final future = widget.check;
    if (future != null) {
      _checkLoading = true;
      future.then((c) => _check = c, onError: (_) => null).whenComplete(() {
        if (mounted) setState(() => _checkLoading = false);
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  double? get _amount {
    final text = _controller.text.trim().replaceAll(',', '.').replaceAll(' ', '');
    if (text.isEmpty) return null;
    final v = double.tryParse(text);
    return v == null || v < 0 ? null : v;
  }

  void _set(String text) {
    _controller.text = text;
    _controller.selection = TextSelection.collapsed(offset: text.length);
    _focus.requestFocus();
  }

  void _key(String key) {
    final text = _controller.text;
    switch (key) {
      case '⌫':
        if (text.isNotEmpty) _set(text.substring(0, text.length - 1));
      case '.':
        if (!text.contains('.') && !text.contains(',')) _set(text.isEmpty ? '0.' : '$text.');
      default:
        final sep = text.indexOf(RegExp(r'[.,]'));
        if (sep != -1 && text.length - sep > 2) return;
        _set(text == '0' ? key : text + key);
    }
  }

  void _confirm() {
    final amount = _amount;
    if (amount != null) Navigator.pop(context, amount);
  }

  @override
  Widget build(BuildContext context) {
    const keys = [
      ['7', '8', '9'],
      ['4', '5', '6'],
      ['1', '2', '3'],
      ['.', '0', '⌫'],
    ];
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.hint),
              const SizedBox(height: 12),
              ..._expectedSection(),
              TextField(
                key: const ValueKey('actual-cash-field'),
                controller: _controller,
                focusNode: _focus,
                autofocus: true,
                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600),
                decoration: const InputDecoration(labelText: 'Наличные в кассе', suffixText: 'тг'),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                onSubmitted: (_) => _confirm(),
              ),
              ..._differenceSection(),
              const SizedBox(height: 12),
              ExcludeFocus(
                child: Column(
                  children: [
                    for (final row in keys)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (final k in row)
                            Padding(
                              padding: const EdgeInsets.all(4),
                              child: SizedBox(
                                width: 76,
                                height: 56,
                                child: OutlinedButton(
                                  key: ValueKey('cash-keypad-$k'),
                                  style: OutlinedButton.styleFrom(padding: EdgeInsets.zero),
                                  onPressed: () => _key(k),
                                  child: k == '⌫'
                                      ? const Icon(Icons.backspace_outlined)
                                      : Text(k, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
                                ),
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
        FilledButton(onPressed: _amount == null ? null : _confirm, child: const Text('Подтвердить')),
      ],
    );
  }

  String _two(int v) => v.toString().padLeft(2, '0');
  String _time(DateTime? t) => t == null ? '' : '${_two(t.hour)}:${_two(t.minute)}';
  String _dateTime(DateTime t) => '${_two(t.day)}.${_two(t.month)} ${_time(t)}';

  List<Widget> _expectedSection() {
    if (_checkLoading) {
      return const [
        Row(
          children: [
            SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
            SizedBox(width: 8),
            Flexible(child: Text('Загружаю остаток кассы по учёту…')),
          ],
        ),
        SizedBox(height: 12),
      ];
    }
    final last = widget.showLastShift ? _check?.lastShiftEnd : null;
    final lastSection = <Widget>[
      if (last != null) ...[
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('Должно быть по факту прошлой смены:', style: TextStyle(fontSize: 16)),
            Text(formatMoney(last.amount), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          ],
        ),
        Text(
          [
            'посчитано при закрытии смены',
            if (last.at != null) _dateTime(last.at!.toLocal()),
            if (last.by != null && last.by!.isNotEmpty) last.by!,
          ].join(' · '),
          style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
        ),
        const SizedBox(height: 8),
      ],
    ];
    final expected = _check?.expected;
    if (expected == null) {
      if (widget.check == null) return const [];
      return [
        ...lastSection,
        if (last == null) Text('Остаток по учёту узнать не удалось', style: TextStyle(color: Colors.grey.shade700)),
        const SizedBox(height: 12),
      ];
    }
    final asOf = _check!.asOf;
    // After the previous shift's count the register only moves by deposits,
    // withdrawals, web orders...: then the books differ from that count.
    final movedSince = last != null && (expected - last.amount).abs() >= 1;
    if (last != null && !movedSince && asOf == null) return [...lastSection, const SizedBox(height: 4)];
    return [
      ...lastSection,
      if (movedSince)
        Text(
          'После закрытия прошлой смены по кассе были операции (внос, инкассация, заказы):',
          style: TextStyle(color: Colors.grey.shade800, fontSize: 13),
        ),
      Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const Text('По учёту в кассе должно быть:', style: TextStyle(fontSize: 16)),
          Text(formatMoney(expected), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        ],
      ),
      if (asOf != null)
        Text(
          'Нет связи — по данным на ${_dateTime(asOf.toLocal())} с учётом неотправленных продаж, сумма примерная',
          style: TextStyle(color: Colors.orange.shade800, fontSize: 13),
        ),
      const SizedBox(height: 12),
    ];
  }

  List<Widget> _differenceSection() {
    final amount = _amount;
    final check = _check;
    final diff = amount == null ? null : check?.difference(amount);
    if (diff == null) return const [];
    final Widget line;
    if (diff.abs() < 1) {
      line = Text(
        'Совпадает с учётом',
        style: TextStyle(color: Colors.green.shade700, fontWeight: FontWeight.w700),
      );
    } else {
      final shortage = diff < 0;
      line = Text(
        '${shortage ? 'Недостача' : 'Излишек'}: ${formatMoney(diff.abs())}',
        style: TextStyle(
          color: shortage ? Colors.red.shade700 : Colors.orange.shade800,
          fontWeight: FontWeight.w700,
          fontSize: 16,
        ),
      );
    }
    final suspects = check!.suspects(amount!);
    return [
      const SizedBox(height: 8),
      line,
      if (suspects.isNotEmpty) ...[
        const SizedBox(height: 8),
        Material(
          color: Colors.orange.shade50,
          shape: RoundedRectangleBorder(
            side: BorderSide(color: Colors.orange.shade300),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  diff < 0
                      ? 'Возможно, один из этих заказов на самом деле оплачен картой, а записан как наличные. '
                            'Убедитесь в терминале, проходила ли по нему оплата картой.'
                      : 'Возможно, по одному из этих заказов оплата картой не прошла и покупатель заплатил наличными. '
                            'Убедитесь в терминале, что оплата по нему прошла.',
                  style: TextStyle(color: Colors.orange.shade900),
                ),
                const SizedBox(height: 4),
                for (final s in suspects)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      s.isCard ? Icons.credit_card : Icons.payments_outlined,
                      color: Colors.orange.shade900,
                    ),
                    title: Text(
                      '${s.orderId == null ? 'Заказ' : 'Заказ №${s.orderId}'} · ${formatMoney(s.amount)}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      [
                        s.isCard ? 'записан как оплата картой' : 'записан как оплата наличными',
                        if (s.createdAt != null) _dateTime(s.createdAt!),
                      ].join(' · '),
                    ),
                    trailing: s.orderId != null && widget.onOpenOrder != null ? const Icon(Icons.chevron_right) : null,
                    onTap: s.orderId != null && widget.onOpenOrder != null
                        ? () => widget.onOpenOrder!(s.orderId!)
                        : null,
                  ),
              ],
            ),
          ),
        ),
      ],
    ];
  }
}
