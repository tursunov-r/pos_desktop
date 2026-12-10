import 'package:material_ui/material_ui.dart';

import '../../core/i18n/labels.dart';
import 'pos_repository.dart';

/// Looks up a POS receipt by its order/receipt number, or by searching for
/// a product to find every receipt containing it, then returns either the
/// whole receipt or just the selected lines - mirrors the web admin's
/// `PosReturnModal.vue`.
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

  List<Map<String, dynamic>> _receipts = [];
  Map<String, dynamic>? _selectedReceipt;
  final Map<int, bool> _selected = {};
  final Map<int, int> _quantities = {};
  Map<String, dynamic>? _lastResult;

  @override
  void dispose() {
    _orderIdController.dispose();
    _productController.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get _returnableItems {
    final receipt = _selectedReceipt;
    if (receipt == null) return const [];
    return (receipt['items'] as List)
        .cast<Map<String, dynamic>>()
        .where((i) => (i['remaining_qty'] as int) > 0)
        .toList();
  }

  Future<void> _findByReceipt() async {
    final orderId = int.tryParse(_orderIdController.text);
    if (orderId == null) return;
    setState(() {
      _loading = true;
      _error = null;
      _receipts = [];
    });
    try {
      final receipt = await widget.repository.findReceipt(orderId);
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
      final receipts = await widget.repository.searchReceiptsByProduct(query);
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

  void _selectReceipt(Map<String, dynamic> receipt) {
    setState(() {
      _selectedReceipt = receipt;
      _selected.clear();
      _quantities.clear();
      _lastResult = null;
      for (final item in (receipt['items'] as List).cast<Map<String, dynamic>>()) {
        _quantities[item['id'] as int] = item['remaining_qty'] as int;
      }
    });
  }

  Future<void> _submitReturn(List<Map<String, dynamic>>? items) async {
    final orderId = (_selectedReceipt!['order'] as Map<String, dynamic>)['id'] as int;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.repository.processReturn(orderId, items);
      final refreshed = await widget.repository.findReceipt(orderId);
      _selectReceipt(refreshed);
      setState(() => _lastResult = result);
    } catch (_) {
      setState(() => _error = 'Не удалось выполнить возврат');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _returnSelected() async {
    final items = _returnableItems
        .where((i) => _selected[i['id'] as int] == true)
        .map((i) => {
              'order_detail_id': i['id'],
              'quantity': _quantities[i['id'] as int] ?? 0,
            })
        .where((i) => (i['quantity'] as int) > 0)
        .toList();
    if (items.isEmpty) return;
    await _submitReturn(items);
  }

  Future<void> _returnWholeOrder() => _submitReturn(null);

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Возврат товара'),
      content: SizedBox(
        width: 480,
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
                        decoration: const InputDecoration(labelText: 'Название или код товара'),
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
              if (_selectedReceipt == null && _receipts.isNotEmpty)
                Column(
                  children: [
                    for (final r in _receipts)
                      ListTile(
                        title: Text('Чек №${(r['order'] as Map)['id']}'),
                        subtitle: Text('${(r['order'] as Map)['order_amount']}'),
                        onTap: () => _selectReceipt(r),
                      ),
                  ],
                ),
              if (_selectedReceipt != null) ..._buildSelectedReceipt(),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Закрыть')),
        if (_selectedReceipt != null && _returnableItems.isNotEmpty) ...[
          OutlinedButton(onPressed: _loading ? null : _returnWholeOrder, child: const Text('Вернуть весь чек')),
          ElevatedButton(onPressed: _loading ? null : _returnSelected, child: const Text('Вернуть выбранное')),
        ],
      ],
    );
  }

  List<Widget> _buildSelectedReceipt() {
    final order = _selectedReceipt!['order'] as Map<String, dynamic>;
    final items = _returnableItems;
    return [
      const Divider(),
      Text('Чек №${order['id']} (${orderStatusLabel(order['order_status']?.toString())})', style: const TextStyle(fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      if (items.isEmpty) const Text('Все позиции этого чека уже возвращены'),
      for (final item in items)
        Row(
          children: [
            Checkbox(
              value: _selected[item['id'] as int] ?? false,
              onChanged: (v) => setState(() => _selected[item['id'] as int] = v ?? false),
            ),
            Expanded(child: Text('Товар #${item['product_id']} (остаток к возврату: ${item['remaining_qty']})')),
            SizedBox(
              width: 72,
              child: TextFormField(
                initialValue: '${_quantities[item['id'] as int]}',
                keyboardType: TextInputType.number,
                onChanged: (v) => _quantities[item['id'] as int] = int.tryParse(v) ?? 0,
              ),
            ),
          ],
        ),
      if (_lastResult != null) ...[
        const SizedBox(height: 8),
        Text(
          'Возвращено на сумму ${(_lastResult!['total_refund'] as num).toStringAsFixed(2)}',
          style: const TextStyle(color: Colors.green),
        ),
      ],
    ];
  }
}
