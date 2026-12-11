import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/barcode/barcode_wedge_listener.dart';
import '../../core/connectivity/connectivity_service.dart';
import '../receipt/receipt_data.dart';
import '../receipt/receipt_printer_service.dart';
import 'pos_repository.dart';

/// Payment methods accepted by `POST /admin/pos/order/order-place`
/// (`PosPlaceOrderRequest.payment_method`). When offline, the picker is
/// restricted to cash (`cash_on_delivery`) — a card-terminal or mixed
/// charge needs connectivity.
const _paymentMethods = <String, String>{
  'cash_on_delivery': 'Наличные',
  'card_terminal': 'Карта (терминал)',
  'mixed': 'Смешанная оплата',
};

/// The POS screen: search/scan a product then place the order. Online, this
/// goes through the server-side cart and the real `/admin/pos/*` endpoints
/// the Vue admin's POS page uses. Offline, search reads the local
/// `ProductCache`, the cart is held in memory, and checkout queues an
/// `OutboxSale` via [PosRepository.placeOrderOffline] instead.
class PosScreen extends StatefulWidget {
  const PosScreen({
    super.key,
    required this.repository,
    required this.connectivityService,
    required this.receiptPrinterService,
  });

  final PosRepository repository;
  final ConnectivityService connectivityService;
  final ReceiptPrinterService receiptPrinterService;

  @override
  State<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends State<PosScreen> {
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  final _mixedCashController = TextEditingController();
  late final BarcodeWedgeListener _wedgeListener;

  List<PosProduct> _searchResults = [];
  Map<String, dynamic>? _cart;
  final List<Map<String, dynamic>> _offlineCartItems = [];
  String _paymentMethod = _paymentMethods.keys.first;
  bool _isLoading = false;
  bool _isOnline = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _wedgeListener = BarcodeWedgeListener(onCode: _onScannedCode);
    _refreshConnectivityAndCart();
  }

  @override
  void dispose() {
    _wedgeListener.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    _mixedCashController.dispose();
    super.dispose();
  }

  Future<void> _refreshConnectivityAndCart() async {
    final isOnline = await _refreshIsOnline();
    if (isOnline) await _refreshCart();
  }

  /// Re-checks connectivity fresh (never trusts the cached [_isOnline] from
  /// a previous check) and updates [_isOnline] to match, so every
  /// online/offline branch decision — search, add-to-cart, checkout — acts
  /// on the device's current state, not whatever it was at screen init.
  Future<bool> _refreshIsOnline() async {
    final isOnline = await widget.connectivityService.isOnlineNow();
    if (!mounted) return isOnline;
    setState(() {
      _isOnline = isOnline;
      if (!isOnline) _paymentMethod = 'cash_on_delivery';
    });
    return isOnline;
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
      final isOnline = await _refreshIsOnline();
      final results = isOnline
          ? await widget.repository.searchProduct(query)
          : await widget.repository.searchProductOffline(query);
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
    if (!await _refreshIsOnline()) {
      setState(() {
        final existingIndex =
            _offlineCartItems.indexWhere((item) => item['product_id'] == product.id);
        if (existingIndex == -1) {
          _offlineCartItems.add({
            'product_id': product.id,
            'name': product.name,
            'quantity': 1,
            'unit_price': product.unitPrice,
          });
        } else {
          final item = _offlineCartItems[existingIndex];
          item['quantity'] = (item['quantity'] as int) + 1;
        }
      });
      return;
    }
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
      // Fresh check — connectivity may have dropped since init or since the
      // last search/add-to-cart, and checkout must never rely on a stale
      // _isOnline from an earlier moment.
      final wasOnline = _isOnline;
      final isOnline = await _refreshIsOnline();
      // Snapshot the cart's own data for the receipt BEFORE placing the
      // order — the online branch's _refreshCart() below reloads _cart as
      // the now-empty server cart, which would otherwise be what the
      // receipt sees.
      final cartSnapshot = _cart;
      final offlineItemsSnapshot = List<Map<String, dynamic>>.from(_offlineCartItems);

      if (isOnline) {
        Map<String, dynamic> result;
        double cashAmount = _cartTotal;
        double cardAmount = 0;
        double? changeAmount;
        if (_paymentMethod == 'mixed') {
          final received = double.tryParse(_mixedCashController.text) ?? 0;
          final total = _cartTotal;
          cashAmount = _mixedCashAmount(received, total);
          cardAmount = total - cashAmount;
          changeAmount = _mixedChangeAmount(received, total);
          result = await widget.repository.placeOrder(
            paymentMethod: 'mixed',
            paidAmount: received,
            changeAmount: changeAmount,
            cashAmount: cashAmount,
          );
        } else {
          result = await widget.repository.placeOrder(paymentMethod: _paymentMethod);
          if (_paymentMethod == 'card_terminal') {
            cashAmount = 0;
            cardAmount = _cartTotal;
          }
        }
        await _refreshCart();
        await _printReceiptForSale(
          cartSnapshot: cartSnapshot,
          paymentMethod: _paymentMethod,
          cashAmount: cashAmount,
          cardAmount: cardAmount,
          changeAmount: changeAmount,
          receiptNumber: (result['order'] as Map<String, dynamic>?)?['id']?.toString() ?? 'б/н',
        );
      } else {
        // If connectivity just dropped (was online a moment ago), the sale
        // lives in the online cart, not _offlineCartItems — queue that, but
        // normalized to the offline cart item shape first: the server
        // cart's items use 'price'/'product_name' (see backend
        // pos_service.py's _build_cart_item_dict), not 'unit_price'/'name'
        // that _saleToSyncAction expects, so passing them through as-is
        // would sync a null price.
        final items = wasOnline
            ? _normalizeServerCartItems((cartSnapshot?['items'] as List?) ?? const [])
            : offlineItemsSnapshot;
        await widget.repository.placeOrderOffline({'items': items});
        if (!mounted) return;
        setState(() => _offlineCartItems.clear());
        // Offline sales are cash-only by design (Task 16) — there's no
        // real order id yet, since nothing has synced to the server.
        await _printReceiptForSale(
          cartSnapshot: wasOnline ? cartSnapshot : null,
          offlineItems: wasOnline ? null : offlineItemsSnapshot,
          paymentMethod: 'cash_on_delivery',
          cashAmount: wasOnline ? (cartSnapshot?['total'] as num?)?.toDouble() ?? 0 : _offlineItemsTotal(offlineItemsSnapshot),
          cardAmount: 0,
          receiptNumber: 'офлайн-${DateTime.now().millisecondsSinceEpoch}',
        );
      }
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

  Future<void> _editPrice(Map<String, dynamic> item) async {
    final controller = TextEditingController(text: '${item['price']}');
    final price = await showDialog<double>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Цена за единицу'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Цена'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
          FilledButton(
            onPressed: () => Navigator.pop(context, double.tryParse(controller.text)),
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
    if (price == null || price < 0) return;
    try {
      final cart = await widget.repository.updatePrice(item['id'] as int, price);
      if (!mounted) return;
      setState(() => _cart = cart);
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Не удалось изменить цену');
    }
  }

  double get _cartTotal => (_cart?['total'] as num?)?.toDouble() ?? 0;

  double _offlineItemsTotal(List<Map<String, dynamic>> items) => items.fold(
        0,
        (sum, item) => sum + (item['unit_price'] as num).toDouble() * (item['quantity'] as num).toInt(),
      );

  /// Builds the receipt lines from whichever snapshot the sale actually
  /// used (server cart or the in-memory offline cart) and sends it to the
  /// printer — a printing failure is swallowed by
  /// [ReceiptPrinterService.printReceipt] itself and must never surface as
  /// a checkout error, since the sale is already placed/queued by now.
  Future<void> _printReceiptForSale({
    Map<String, dynamic>? cartSnapshot,
    List<Map<String, dynamic>>? offlineItems,
    required String paymentMethod,
    required double cashAmount,
    required double cardAmount,
    double? changeAmount,
    required String receiptNumber,
  }) async {
    final List<ReceiptLine> lines;
    double discount = 0;
    double total;
    if (cartSnapshot != null) {
      final items = (cartSnapshot['items'] as List?) ?? const [];
      lines = items
          .map((raw) => raw as Map<String, dynamic>)
          .map((item) => ReceiptLine(
                name: item['product_name']?.toString() ?? '',
                quantity: (item['quantity'] as num).toInt(),
                unitPrice: (item['price'] as num).toDouble(),
              ))
          .toList();
      discount = ((cartSnapshot['item_discount'] as num?)?.toDouble() ?? 0) +
          ((cartSnapshot['ext_discount'] as num?)?.toDouble() ?? 0) +
          ((cartSnapshot['coupon_discount'] as num?)?.toDouble() ?? 0);
      total = (cartSnapshot['total'] as num?)?.toDouble() ?? (cashAmount + cardAmount);
    } else {
      final items = offlineItems ?? const [];
      lines = items
          .map((item) => ReceiptLine(
                name: item['name']?.toString() ?? '',
                quantity: (item['quantity'] as num).toInt(),
                unitPrice: (item['unit_price'] as num).toDouble(),
              ))
          .toList();
      total = cashAmount + cardAmount;
    }
    if (lines.isEmpty) return;

    await widget.receiptPrinterService.printReceipt(
      items: lines,
      discount: discount,
      total: total,
      paymentMethod: paymentMethod,
      cashAmount: cashAmount,
      cardAmount: cardAmount,
      changeAmount: changeAmount,
      receiptNumber: receiptNumber,
    );
  }

  /// How much of the total `received` covers in cash: everything up to the
  /// total, the rest (if any) is charged to card.
  double _mixedCashAmount(double received, double total) => received < total ? received : total;

  /// Change is only owed if the cashier received more than the total — a
  /// mixed payment's card share always charges exactly its own remainder,
  /// so overpayment can only come from the cash side.
  double _mixedChangeAmount(double received, double total) =>
      received > total ? received - total : 0;

  void _onPaymentMethodChanged(String method) {
    setState(() {
      _paymentMethod = method;
      if (method == 'mixed') _mixedCashController.text = _cartTotal.toStringAsFixed(2);
    });
  }

  /// Cash amount defaults to the full total — editing it down leaves the
  /// remainder to card automatically; editing it above the total is a cash
  /// overpayment with change, same as the pure-cash flow.
  Widget _buildMixedPaymentFields() {
    final total = _cartTotal;
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _mixedCashController,
      builder: (context, value, _) {
        final received = double.tryParse(value.text) ?? 0;
        final cardAmount = total - _mixedCashAmount(received, total);
        final changeAmount = _mixedChangeAmount(received, total);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _mixedCashController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Наличными'),
            ),
            Text('Картой: ${cardAmount.toStringAsFixed(2)}'),
            if (changeAmount > 0) Text('Сдача: ${changeAmount.toStringAsFixed(2)}'),
          ],
        );
      },
    );
  }

  /// Maps server cart items (GET /admin/pos/cart shape) to the same shape
  /// the offline cart already uses, so `SyncEngine._saleToSyncAction` finds
  /// the keys it expects regardless of which path queued the sale.
  List<Map<String, dynamic>> _normalizeServerCartItems(List items) {
    return items.map((rawItem) {
      final item = rawItem as Map<String, dynamic>;
      return {
        'product_id': item['product_id'],
        'name': item['product_name'],
        'quantity': item['quantity'],
        'unit_price': item['price'],
      };
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final items = _isOnline ? ((_cart?['items'] as List?) ?? const []) : _offlineCartItems;
    final availablePaymentMethods = _isOnline
        ? _paymentMethods
        : {'cash_on_delivery': _paymentMethods['cash_on_delivery']!};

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
                          subtitle: _isOnline
                              ? Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Text('Цена: '),
                                    GestureDetector(
                                      onTap: () => _editPrice(item),
                                      child: Text(
                                        '${item['price']}',
                                        style: const TextStyle(decoration: TextDecoration.underline),
                                      ),
                                    ),
                                  ],
                                )
                              : null,
                          trailing: Text('Кол-во: ${item['quantity'] ?? ''}'),
                        );
                      },
                    ),
                  ),
                  DropdownButton<String>(
                    value: _paymentMethod,
                    items: [
                      for (final entry in availablePaymentMethods.entries)
                        DropdownMenuItem(value: entry.key, child: Text(entry.value)),
                    ],
                    onChanged: (value) {
                      if (value != null) _onPaymentMethodChanged(value);
                    },
                  ),
                  if (_paymentMethod == 'mixed') _buildMixedPaymentFields(),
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
