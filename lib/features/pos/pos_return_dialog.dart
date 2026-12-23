import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/money.dart';
import '../../core/i18n/labels.dart';
import 'pos_repository.dart';
import 'receipt_line_view.dart';
import 'return_receipt.dart';

String _two(int v) => v.toString().padLeft(2, '0');
String _dateTime(DateTime? t) =>
    t == null ? '' : '${_two(t.day)}.${_two(t.month)}.${t.year} ${_two(t.hour)}:${_two(t.minute)}';

const _paymentMethodLabels = {
  'cash_on_delivery': 'Наличные',
  'cash': 'Наличные',
  'card_terminal': 'Картой',
  'card': 'Картой',
  'mixed': 'Смешанная',
};

/// Looks up a POS receipt by its order/receipt number, or by searching for
/// a product to find every receipt containing it, then returns either the
/// whole receipt or just the selected lines - mirrors the web admin's
/// `PosReturnModal.vue`. Every receipt and every line shows its amount;
/// an opened receipt lists names, barcodes and prices.
class PosReturnDialog extends StatefulWidget {
  const PosReturnDialog({super.key, required this.repository});

  final PosRepository repository;

  @override
  State<PosReturnDialog> createState() => _PosReturnDialogState();
}

class _PosReturnDialogState extends State<PosReturnDialog> {
  final _orderIdController = TextEditingController();
  final _productController = TextEditingController();

  bool _byReceipt = true;
  bool _loading = false;
  String? _error;

  List<ReturnReceipt> _receipts = [];
  ReturnReceipt? _selectedReceipt;
  final Map<int, bool> _selected = {};
  final Map<int, int> _quantities = {};
  Map<String, dynamic>? _lastResult;

  @override
  void dispose() {
    _orderIdController.dispose();
    _productController.dispose();
    super.dispose();
  }

  List<ReceiptLine> get _returnableLines =>
      _selectedReceipt?.lines.where((l) => l.remainingQty > 0).toList() ?? const [];

  Future<ReturnReceipt> _parse(Map<String, dynamic> json) async {
    final catalog = await _catalog(ReturnReceipt.productIds(json));
    return ReturnReceipt.fromJson(json, catalog: catalog);
  }

  Future<Map<int, CatalogInfo>> _catalog(Set<int> ids) async {
    try {
      return await widget.repository.catalogInfo(ids);
    } catch (_) {
      return const {};
    }
  }

  Future<void> _findByReceipt() async {
    final orderId = int.tryParse(_orderIdController.text.trim());
    if (orderId == null) return;
    setState(() {
      _loading = true;
      _error = null;
      _receipts = [];
      _selectedReceipt = null;
    });
    try {
      final receipt = await _parse(await widget.repository.findReceipt(orderId));
      _selectReceipt(receipt);
    } catch (_) {
      setState(() => _error = 'Чек не найден');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _searchByProduct() async {
    final query = _productController.text.trim();
    if (query.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
      _selectedReceipt = null;
      _receipts = [];
    });
    try {
      final raw = await widget.repository.searchReceiptsByProduct(query);
      final catalog = await _catalog({for (final r in raw) ...ReturnReceipt.productIds(r)});
      final receipts = [for (final r in raw) ReturnReceipt.fromJson(r, catalog: catalog)];
      setState(() {
        _receipts = receipts;
        if (receipts.isEmpty) _error = 'Чеков с этим товаром не найдено';
      });
    } catch (_) {
      setState(() => _error = 'Не удалось выполнить поиск');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _selectReceipt(ReturnReceipt receipt, {bool keepResult = false}) {
    setState(() {
      _selectedReceipt = receipt;
      _selected.clear();
      _quantities.clear();
      if (!keepResult) _lastResult = null;
      for (final line in receipt.lines) {
        _quantities[line.id] = line.remainingQty;
      }
    });
  }

  Future<void> _submitReturn(List<Map<String, dynamic>>? items) async {
    final orderId = _selectedReceipt!.orderId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.repository.processReturn(orderId, items);
      _lastResult = result;
      final refreshed = await _parse(await widget.repository.findReceipt(orderId));
      _receipts = [for (final r in _receipts) r.orderId == orderId ? refreshed : r];
      _selectReceipt(refreshed, keepResult: true);
    } catch (_) {
      setState(() => _error = _lastResult == null ? 'Не удалось выполнить возврат' : 'Возврат выполнен, но чек не обновился');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<ReceiptLine> get _chosenLines =>
      _returnableLines.where((l) => _selected[l.id] == true && (_quantities[l.id] ?? 0) > 0).toList();

  int get _chosenQty => _chosenLines.fold(0, (s, l) => s + _quantities[l.id]!);

  double? get _chosenAmount =>
      _chosenLines.fold<double?>(0, (s, l) => s == null || l.refundFor(_quantities[l.id]!) == null ? null : s + l.refundFor(_quantities[l.id]!)!);

  Future<void> _returnSelected() async {
    final items = [
      for (final l in _chosenLines) {'order_detail_id': l.id, 'quantity': _quantities[l.id]},
    ];
    if (items.isEmpty) return;
    await _submitReturn(items);
  }

  Future<void> _returnWholeOrder() => _submitReturn(null);

  @override
  Widget build(BuildContext context) {
    final receipt = _selectedReceipt;
    return AlertDialog(
      title: const Text('Возврат товара'),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  ChoiceChip(
                    label: const Text('По номеру чека'),
                    selected: _byReceipt,
                    onSelected: (_) => setState(() => _byReceipt = true),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('По товару'),
                    selected: !_byReceipt,
                    onSelected: (_) => setState(() => _byReceipt = false),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_byReceipt)
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _orderIdController,
                        decoration: const InputDecoration(labelText: 'Номер чека'),
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        onSubmitted: (_) => _findByReceipt(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(onPressed: _loading ? null : _findByReceipt, child: const Text('Найти')),
                  ],
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _productController,
                        decoration: const InputDecoration(labelText: 'Название или штрихкод товара'),
                        onSubmitted: (_) => _searchByProduct(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(onPressed: _loading ? null : _searchByProduct, child: const Text('Найти')),
                  ],
                ),
              const SizedBox(height: 12),
              if (_loading) const Center(child: CircularProgressIndicator()),
              if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
              if (receipt == null && _receipts.isNotEmpty) ..._buildReceiptList(),
              if (receipt != null) ..._buildSelectedReceipt(receipt),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Закрыть')),
        if (receipt != null && _returnableLines.isNotEmpty) ...[
          OutlinedButton(
            onPressed: _loading ? null : _returnWholeOrder,
            child: Text(receipt.returnedAmount > 0
                ? 'Вернуть остаток чека (${moneyOrDash(receipt.returnableAmount)})'
                : 'Вернуть весь чек (${moneyOrDash(receipt.amount)})'),
          ),
          ElevatedButton(
            onPressed: _loading || _chosenLines.isEmpty ? null : _returnSelected,
            child: Text(_chosenLines.isEmpty ? 'Вернуть выбранное' : 'Вернуть выбранное (${moneyOrDash(_chosenAmount)})'),
          ),
        ],
      ],
    );
  }

  List<Widget> _buildReceiptList() {
    final total = _receipts.fold<double>(0, (s, r) => s + (r.amount ?? 0));
    final query = _productController.text.trim().toLowerCase();
    return [
      Text(
        'Найдено чеков: ${_receipts.length} на сумму ${formatMoney(total)}',
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 4),
      for (final r in _receipts)
        Card(
          margin: const EdgeInsets.symmetric(vertical: 3),
          child: ListTile(
            title: Text('Чек №${r.orderId}${r.createdAt != null ? ' от ${_dateTime(r.createdAt)}' : ''}'),
            subtitle: Text([
              '${r.lines.length} поз., ${r.itemCount} шт.',
              ..._matchingLines(r, query).map((l) => '${l.title} — ${moneyOrDash(l.price)} × ${l.quantity}'),
              if (r.fullyReturned)
                'Возвращён полностью'
              else if (r.returnedAmount > 0)
                'Уже возвращено ${formatMoney(r.returnedAmount)}',
            ].join('\n')),
            isThreeLine: true,
            trailing: Text(moneyOrDash(r.amount), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            onTap: () => _selectReceipt(r),
          ),
        ),
    ];
  }

  /// The searched-for product's lines, so the list shows what each receipt
  /// sold of it.
  Iterable<ReceiptLine> _matchingLines(ReturnReceipt r, String query) {
    if (query.isEmpty) return const [];
    return r.lines.where((l) =>
        l.name.toLowerCase().contains(query) || (l.barcode?.toLowerCase() == query));
  }

  List<Widget> _buildSelectedReceipt(ReturnReceipt receipt) {
    final grey = TextStyle(color: Colors.grey.shade700);
    return [
      const Divider(),
      if (_receipts.isNotEmpty)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() {
              _selectedReceipt = null;
              _lastResult = null;
            }),
            icon: const Icon(Icons.arrow_back),
            label: const Text('К списку чеков'),
          ),
        ),
      Text(
        'Чек №${receipt.orderId}${receipt.createdAt != null ? ' от ${_dateTime(receipt.createdAt)}' : ''}',
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
      ),
      Text(
        [
          if (receipt.status != null) orderStatusLabel(receipt.status),
          if (receipt.paymentMethod != null) _paymentMethodLabels[receipt.paymentMethod] ?? receipt.paymentMethod!,
          '${receipt.lines.length} поз., ${receipt.itemCount} шт.',
        ].join(' · '),
        style: grey,
      ),
      const SizedBox(height: 8),
      if (receipt.lines.isEmpty) const Text('В чеке нет позиций'),
      for (final line in receipt.lines)
        ReceiptLineView(
          line: line,
          leading: line.remainingQty > 0
              ? Checkbox(
                  value: _selected[line.id] ?? false,
                  onChanged: (v) => setState(() => _selected[line.id] = v ?? false),
                )
              : const SizedBox(width: 48),
          trailing: line.remainingQty > 0
              ? SizedBox(
                  width: 64,
                  child: TextFormField(
                    key: ValueKey('qty-${receipt.orderId}-${line.id}-${line.remainingQty}'),
                    initialValue: '${_quantities[line.id]}',
                    textAlign: TextAlign.center,
                    decoration: const InputDecoration(labelText: 'шт.', isDense: true),
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onChanged: (v) => setState(() {
                      _quantities[line.id] = (int.tryParse(v) ?? 0).clamp(0, line.remainingQty);
                      if ((_quantities[line.id] ?? 0) > 0) _selected[line.id] = true;
                    }),
                  ),
                )
              : const SizedBox(width: 76),
        ),
      const Divider(),
      _totalRow('Сумма чека', moneyOrDash(receipt.amount), bold: true),
      if (receipt.returnedAmount > 0) _totalRow('Уже возвращено', formatMoney(receipt.returnedAmount), color: Colors.deepOrange),
      if (receipt.returnedAmount > 0 && receipt.returnableAmount > 0)
        _totalRow('Можно вернуть', formatMoney(receipt.returnableAmount)),
      if (receipt.fullyReturned) const Text('Все позиции этого чека уже возвращены'),
      if (_chosenLines.isNotEmpty)
        _totalRow('Выбрано к возврату: $_chosenQty шт.', moneyOrDash(_chosenAmount), bold: true, color: Colors.blue.shade800),
      if (_lastResult != null) ...[
        const SizedBox(height: 8),
        Text(
          'Возвращено на сумму ${formatMoney((_lastResult!['total_refund'] as num?) ?? 0)}',
          style: const TextStyle(color: Colors.green, fontWeight: FontWeight.w600),
        ),
      ],
    ];
  }

  Widget _totalRow(String label, String value, {bool bold = false, Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(child: Text(label, style: TextStyle(color: color, fontWeight: bold ? FontWeight.w700 : null))),
          Text(value, style: TextStyle(color: color, fontWeight: bold ? FontWeight.w700 : FontWeight.w600)),
        ]),
      );
}
