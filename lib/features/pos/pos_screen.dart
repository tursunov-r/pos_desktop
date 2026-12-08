import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/barcode/barcode_wedge_listener.dart';
import 'pos_repository.dart';

/// Payment methods accepted by `POST /admin/pos/order/order-place`
/// (`PosPlaceOrderRequest.payment_method`). Online path only — the offline
/// path (Task 16) restricts this to cash.
const _paymentMethods = <String, String>{
  'cash_on_delivery': 'Наличные',
  'card_terminal': 'Карта (терминал)',
};

/// The POS screen's online path: search/scan a product, add it to the
/// server-side cart, then place the order through the same `/admin/pos/*`
/// endpoints the real Vue admin's POS page uses. The offline path (Task 16)
/// is a separate, not-yet-built code path.
class PosScreen extends StatefulWidget {
  const PosScreen({super.key, required this.repository});

  final PosRepository repository;

  @override
  State<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends State<PosScreen> {
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  late final BarcodeWedgeListener _wedgeListener;

  List<PosProduct> _searchResults = [];
  Map<String, dynamic>? _cart;
  String _paymentMethod = _paymentMethods.keys.first;
  bool _isLoading = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _wedgeListener = BarcodeWedgeListener(onCode: _onScannedCode);
    _refreshCart();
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
    await _searchProduct(code);
  }

  Future<void> _searchProduct(String query) async {
    if (query.isEmpty) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final results = await widget.repository.searchProduct(query);
      if (!mounted) return;
      setState(() => _searchResults = results);
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Поиск товара не удался');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _refreshCart() async {
    try {
      final cart = await widget.repository.getCart();
      if (!mounted) return;
      setState(() => _cart = cart);
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Не удалось загрузить корзину');
    }
  }

  Future<void> _addToCart(PosProduct product) async {
    setState(() => _isLoading = true);
    try {
      await widget.repository.addToCart(productId: product.id);
      await _refreshCart();
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Не удалось добавить товар в корзину');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _placeOrder() async {
    setState(() => _isLoading = true);
    try {
      await widget.repository.placeOrder(paymentMethod: _paymentMethod);
      await _refreshCart();
      if (!mounted) return;
      setState(() {
        _searchResults = [];
        _searchController.clear();
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Не удалось оформить заказ');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = (_cart?['items'] as List?) ?? const [];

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
                  if (_isLoading) const LinearProgressIndicator(),
                  if (_errorMessage != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(_errorMessage!, style: const TextStyle(color: Colors.red)),
                    ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: _searchResults.length,
                      itemBuilder: (context, index) {
                        final product = _searchResults[index];
                        return ListTile(
                          title: Text(product.name),
                          subtitle: Text('${product.code} · ${product.currentStock} шт.'),
                          trailing: Text(product.unitPrice.toStringAsFixed(2)),
                          onTap: () => _addToCart(product),
                        );
                      },
                    ),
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
                  const Text('Корзина', style: TextStyle(fontWeight: FontWeight.bold)),
                  Expanded(
                    child: ListView.builder(
                      itemCount: items.length,
                      itemBuilder: (context, index) {
                        final item = items[index] as Map<String, dynamic>;
                        return ListTile(
                          title: Text(item['name']?.toString() ?? ''),
                          trailing: Text(item['quantity']?.toString() ?? ''),
                        );
                      },
                    ),
                  ),
                  DropdownButton<String>(
                    value: _paymentMethod,
                    items: [
                      for (final entry in _paymentMethods.entries)
                        DropdownMenuItem(value: entry.key, child: Text(entry.value)),
                    ],
                    onChanged: (value) {
                      if (value != null) setState(() => _paymentMethod = value);
                    },
                  ),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: items.isEmpty ? null : _placeOrder,
                      child: const Text('Оформить заказ'),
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
}
