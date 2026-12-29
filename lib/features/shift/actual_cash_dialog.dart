import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Asks how much cash is physically in the register right now (docs §16:
/// `actual_cash` on shift start/end, booked by the server as a recount).
/// Pops the amount, or null if cancelled.
Future<double?> askActualCash(BuildContext context, {required String title, required String hint}) =>
    showDialog<double>(
      context: context,
      barrierDismissible: false,
      builder: (context) => ActualCashDialog(title: title, hint: hint),
    );

class ActualCashDialog extends StatefulWidget {
  const ActualCashDialog({super.key, required this.title, required this.hint});

  final String title;
  final String hint;

  @override
  State<ActualCashDialog> createState() => _ActualCashDialogState();
}

class _ActualCashDialogState extends State<ActualCashDialog> {
  final _controller = TextEditingController();
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() {}));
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
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.hint),
            const SizedBox(height: 12),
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
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
        FilledButton(onPressed: _amount == null ? null : _confirm, child: const Text('Подтвердить')),
      ],
    );
  }
}
