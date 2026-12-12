import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/format/money.dart';
import '../shift/shift_repository.dart' show apiErrorMessage;
import 'pos_repository.dart';

/// "Быстрые товары" - same as the web POS modal: tap a product to put it in
/// the order (the dialog stays open so several can be added in a row),
/// search to add new products to the list, × to remove one from it.
class QuickProductsDialog extends StatefulWidget {
  const QuickProductsDialog({super.key, required this.repository, required this.onAdd});

  final PosRepository repository;
  final Future<void> Function(PosProduct product) onAdd;

  @override
  State<QuickProductsDialog> createState() => _QuickProductsDialogState();
}

class _QuickProductsDialogState extends State<QuickProductsDialog> {
  List<PosProduct>? _products;
  List<PosProduct> _searchResults = [];
  final _searchController = TextEditingController();
  Timer? _debounce;
  bool _searching = false;
  String? _error;
  String? _added;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _run(Future<List<PosProduct>> Function() call, String fallback) async {
    try {
      final products = await call();
      if (mounted) setState(() => _products = products);
    } catch (e) {
      if (mounted) setState(() => _error = apiErrorMessage(e, fallback));
    }
  }

  Future<void> _load() => _run(widget.repository.quickProducts, 'Не удалось загрузить быстрые товары');

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    if (value.trim().isEmpty) {
      setState(() => _searchResults = []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 400), () => _search(value.trim()));
  }

  Future<void> _search(String query) async {
    setState(() => _searching = true);
    try {
      final results = await widget.repository.searchProduct(query, limit: 10);
      if (mounted && _searchController.text.trim() == query) setState(() => _searchResults = results);
    } catch (e) {
      if (mounted) setState(() => _error = apiErrorMessage(e, 'Не удалось загрузить товары'));
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  bool _inList(PosProduct p) => _products?.any((q) => q.id == p.id) ?? false;

  Future<void> _tapProduct(PosProduct product) async {
    await widget.onAdd(product);
    if (mounted) setState(() => _added = product.name);
  }

  @override
  Widget build(BuildContext context) {
    final products = _products;
    return AlertDialog(
      title: const Text('Быстрые товары'),
      content: SizedBox(
        width: 560,
        height: 560,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Найти товар, чтобы добавить в быстрые',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searching
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                      )
                    : null,
              ),
              onChanged: _onSearchChanged,
            ),
            if (_searchResults.isNotEmpty)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 200),
                child: Card(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final p in _searchResults)
                        ListTile(
                          dense: true,
                          title: Text(p.name),
                          subtitle: Text([if (p.code.isNotEmpty) p.code, formatMoney(p.unitPrice)].join(' · ')),
                          trailing: _inList(p)
                              ? const Icon(Icons.check, color: Colors.green)
                              : IconButton(
                                  tooltip: 'Добавить в быстрые',
                                  icon: const Icon(Icons.add),
                                  onPressed: () =>
                                      _run(() => widget.repository.addQuickProduct(p.id), 'Не удалось добавить товар в быстрые'),
                                ),
                        ),
                    ],
                  ),
                ),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!, style: const TextStyle(color: Colors.red)),
              ),
            if (_added != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('Добавлено в заказ: $_added', style: TextStyle(color: Colors.green.shade700)),
              ),
            const SizedBox(height: 8),
            Expanded(
              child: products == null
                  ? const Center(child: CircularProgressIndicator())
                  : products.isEmpty
                      ? Center(
                          child: Text('Список пуст — найдите товар выше и нажмите +',
                              style: TextStyle(color: Colors.grey.shade600)),
                        )
                      : ListView.separated(
                          itemCount: products.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, index) {
                            final p = products[index];
                            return ListTile(
                              onTap: () => _tapProduct(p),
                              title: Text(p.name, style: const TextStyle(fontSize: 15)),
                              subtitle: Text([
                                if (p.code.isNotEmpty) p.code,
                                'ост. ${p.currentStock}',
                              ].join(' · ')),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(formatMoney(p.unitPrice), style: const TextStyle(fontWeight: FontWeight.w600)),
                                  IconButton(
                                    tooltip: 'Убрать из быстрых',
                                    icon: Icon(Icons.close, color: Colors.red.shade400),
                                    onPressed: () => _run(
                                      () => widget.repository.removeQuickProduct(p.id),
                                      'Не удалось убрать товар из быстрых',
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Закрыть'))],
    );
  }
}
