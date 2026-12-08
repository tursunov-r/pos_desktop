import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/barcode/barcode_wedge_listener.dart';
import 'revision_repository.dart';

/// The stock-revision screen: search/scan a product to add it to the
/// revision, or work through the "not included" list — products at this
/// warehouse with no item in the revision yet — confirming each with either
/// its system quantity ("Добавить") or zero ("Обнулить"). Mirrors
/// `RevisionForm.vue`'s behavior; online path only (Task 17) — offline is
/// Task 18.
class RevisionScreen extends StatefulWidget {
  const RevisionScreen({
    super.key,
    required this.repository,
    required this.warehouseId,
    required this.revisionId,
  });

  final RevisionRepository repository;
  final int warehouseId;
  final int revisionId;

  @override
  State<RevisionScreen> createState() => _RevisionScreenState();
}

class _RevisionScreenState extends State<RevisionScreen> {
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  late final BarcodeWedgeListener _wedgeListener;

  List<RevisionSearchProduct> _searchResults = [];
  List<NotIncludedProduct> _notIncluded = [];
  final Map<String, int> _notIncludedCountedQty = {};
  final List<RevisionItem> _addedItems = [];

  bool _showNotIncluded = false;
  bool _notIncludedLoaded = false;
  bool _isLoading = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _wedgeListener = BarcodeWedgeListener(onCode: _onScannedCode);
  }

  @override
  void dispose() {
    _wedgeListener.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _onKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) return;
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      _wedgeListener.onEnter();
    } else if (event.character != null) {
      _wedgeListener.onKey(event.character!);
    }
  }

  Future<void> _onScannedCode(String code) async {
    _searchController.text = code;
    await _searchProducts(code);
  }

  Future<void> _searchProducts(String query) async {
    if (query.isEmpty) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final results = await widget.repository.searchProducts(
        warehouseId: widget.warehouseId,
        query: query,
      );
      if (!mounted) return;
      setState(() => _searchResults = results);
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Поиск товара не удался');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _addSearchResult(RevisionSearchProduct product) async {
    setState(() => _isLoading = true);
    try {
      final defaultVariant = product.variantTypes.isNotEmpty ? product.variantTypes.first : null;
      final item = await widget.repository.addItem(
        warehouseId: widget.warehouseId,
        revisionId: widget.revisionId,
        productId: product.id,
        countedQty: 1,
        variant: defaultVariant,
      );
      if (!mounted) return;
      setState(() {
        _addedItems.add(item);
        _searchResults = [];
        _searchController.clear();
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Не удалось добавить позицию');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _openNotIncludedTab() async {
    setState(() => _showNotIncluded = true);
    if (_notIncludedLoaded) return;
    setState(() => _isLoading = true);
    try {
      final products = await widget.repository.listNotIncluded(
        warehouseId: widget.warehouseId,
        revisionId: widget.revisionId,
      );
      if (!mounted) return;
      setState(() {
        _notIncluded = products;
        for (final product in products) {
          _notIncludedCountedQty[_notIncludedKey(product.productId, product.variant)] =
              product.systemQty;
        }
        _notIncludedLoaded = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Не удалось загрузить список');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String _notIncludedKey(int productId, String variant) => '$productId-$variant';

  Future<void> _addNotIncluded(NotIncludedProduct product) async {
    setState(() => _isLoading = true);
    try {
      final countedQty =
          _notIncludedCountedQty[_notIncludedKey(product.productId, product.variant)] ??
              product.systemQty;
      final item = await widget.repository.addItem(
        warehouseId: widget.warehouseId,
        revisionId: widget.revisionId,
        productId: product.productId,
        countedQty: countedQty,
        variant: product.variant.isEmpty ? null : product.variant,
      );
      if (!mounted) return;
      setState(() {
        _addedItems.add(item);
        _notIncluded.remove(product);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Не удалось добавить позицию');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _zeroNotIncluded(NotIncludedProduct product) async {
    setState(() => _isLoading = true);
    try {
      final item = await widget.repository.zeroItem(
        warehouseId: widget.warehouseId,
        revisionId: widget.revisionId,
        productId: product.productId,
        variant: product.variant.isEmpty ? null : product.variant,
      );
      if (!mounted) return;
      setState(() {
        _addedItems.add(item);
        _notIncluded.remove(product);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Не удалось обнулить позицию');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 2,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      ChoiceChip(
                        label: const Text('Позиции'),
                        selected: !_showNotIncluded,
                        onSelected: (_) => setState(() => _showNotIncluded = false),
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        label: const Text('Не вошедшие в ревизию'),
                        selected: _showNotIncluded,
                        onSelected: (_) => _openNotIncludedTab(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_isLoading) const LinearProgressIndicator(),
                  if (_errorMessage != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(_errorMessage!, style: const TextStyle(color: Colors.red)),
                    ),
                  Expanded(
                    child: _showNotIncluded ? _buildNotIncludedTab() : _buildItemsTab(),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              flex: 1,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Добавлено в этой сессии', style: TextStyle(fontWeight: FontWeight.bold)),
                  Expanded(
                    child: ListView.builder(
                      itemCount: _addedItems.length,
                      itemBuilder: (context, index) {
                        final item = _addedItems[index];
                        return ListTile(
                          title: Text(item.productName),
                          subtitle: Text(item.variant ?? item.productCode),
                          trailing: Text('${item.countedQty}'),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildItemsTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        KeyboardListener(
          focusNode: _searchFocusNode,
          onKeyEvent: _onKeyEvent,
          child: TextField(
            controller: _searchController,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Поиск товара / штрих-код',
              prefixIcon: Icon(Icons.search),
            ),
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: _searchResults.length,
            itemBuilder: (context, index) {
              final product = _searchResults[index];
              return ListTile(
                title: Text(product.name),
                subtitle: Text('${product.code} · ${product.currentStock} шт.'),
                onTap: () => _addSearchResult(product),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildNotIncludedTab() {
    if (_notIncluded.isEmpty) {
      return const Center(child: Text('Все товары склада уже в ревизии'));
    }
    return ListView.builder(
      itemCount: _notIncluded.length,
      itemBuilder: (context, index) {
        final product = _notIncluded[index];
        final key = _notIncludedKey(product.productId, product.variant);
        return ListTile(
          title: Text(product.productName),
          subtitle: Text(
            product.variant.isEmpty
                ? '${product.productCode} · на складе: ${product.systemQty}'
                : '${product.productCode} (${product.variant}) · на складе: ${product.systemQty}',
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 72,
                child: TextFormField(
                  initialValue: '${_notIncludedCountedQty[key] ?? product.systemQty}',
                  decoration: const InputDecoration(labelText: 'Фактически'),
                  keyboardType: TextInputType.number,
                  onChanged: (value) {
                    final parsed = int.tryParse(value);
                    if (parsed != null) _notIncludedCountedQty[key] = parsed;
                  },
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: () => _addNotIncluded(product),
                child: const Text('Добавить'),
              ),
              TextButton(
                onPressed: () => _zeroNotIncluded(product),
                child: const Text('Обнулить'),
              ),
            ],
          ),
        );
      },
    );
  }
}
