import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/connectivity/connectivity_service.dart';
import '../../core/format/money.dart';
import '../receipt/receipt_data.dart';
import '../receipt/receipt_printer_service.dart';
import '../shift/shift_bar.dart';
import '../shift/shift_repository.dart' show apiErrorMessage;
import 'payment_dialog.dart';
import 'pos_repository.dart';

/// One row of the order list, whichever cart (server or offline) it came from.
class _CartLine {
  const _CartLine({
    this.itemId,
    required this.productId,
    required this.name,
    this.code,
    this.variant,
    required this.price,
    this.originalPrice,
    this.discountPercent = 0,
    required this.quantity,
  });

  /// Server cart item id (null for offline lines).
  final int? itemId;
  final int productId;
  final String name;
  final String? code;
  final String? variant;
  final double price;
  /// The price this line was added at (before any cashier discount) -
  /// null for offline lines, which have no server-side baseline yet.
  final double? originalPrice;
  final double discountPercent;
  final int quantity;

  double get lineTotal => price * quantity;
}

/// The POS screen. Search is live (as you type) and also accepts barcode
/// scanner input (scanner types the code + Enter): an exact match on barcode
/// or name goes straight into the order and the search field is cleared;
/// adding a product that's already in the order just bumps its quantity.
/// Online, the order lives in the server-side cart (`/admin/pos/*`);
/// offline, it's held in memory and checkout queues an `OutboxSale`.
class PosScreen extends StatefulWidget {
  const PosScreen({
    super.key,
    required this.repository,
    required this.connectivityService,
    required this.receiptPrinterService,
    this.shiftController,
  });

  final PosRepository repository;
  final ConnectivityService connectivityService;
  final ReceiptPrinterService receiptPrinterService;

  /// Refreshed after each sale so "заработано сегодня" picks up the new
  /// commission.
  final ShiftController? shiftController;

  @override
  State<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends State<PosScreen> {
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  Timer? _searchDebounce;
  int _searchSeq = 0;

  List<PosProduct> _searchResults = [];
  bool _searching = false;
  bool _searchedOnce = false;

  Map<String, dynamic>? _cart;
  final List<Map<String, dynamic>> _offlineCartItems = [];
  int _heldCount = 0;

  bool _busy = false;
  bool _isOnline = true;
  String? _errorMessage;

  PosRepository get _repo => widget.repository;

  @override
  void initState() {
    super.initState();
    widget.shiftController?.addListener(_onShiftChanged);
    _init();
  }

  void _onShiftChanged() {
    if (mounted) setState(() {});
  }

  /// No checkout without an open shift (once the server has said so).
  bool get _shiftBlocksSales => widget.shiftController?.blocksSales ?? false;

  @override
  void dispose() {
    widget.shiftController?.removeListener(_onShiftChanged);
    _searchDebounce?.cancel();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    if (await _refreshIsOnline()) {
      await Future.wait([_refreshCart(), _refreshHeldCount()]);
    }
  }

  Future<bool> _refreshIsOnline() async {
    final isOnline = await widget.connectivityService.isOnlineNow();
    if (mounted && isOnline != _isOnline) setState(() => _isOnline = isOnline);
    return isOnline;
  }

  void _focusSearch() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocusNode.requestFocus();
    });
  }

  void _setError(String? message) {
    if (mounted) setState(() => _errorMessage = message);
  }

  // ---------------------------------------------------------------- search

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    if (value.trim().isEmpty) {
      _searchSeq++;
      setState(() {
        _searchResults = [];
        _searching = false;
        _searchedOnce = false;
      });
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 300), () => _runSearch(value, fromEnter: false));
  }

  void _onSearchSubmitted(String value) {
    _searchDebounce?.cancel();
    _runSearch(value, fromEnter: true);
  }

  Future<void> _runSearch(String rawQuery, {required bool fromEnter}) async {
    final query = rawQuery.trim();
    if (query.isEmpty) return;
    final seq = ++_searchSeq;
    setState(() {
      _searching = true;
      _errorMessage = null;
    });
    try {
      final isOnline = await _refreshIsOnline();
      final results = isOnline ? await _repo.searchProduct(query) : await _repo.searchProductOffline(query);
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _searchResults = results;
        _searchedOnce = true;
      });
      final exact = _exactMatch(results, query, fromEnter: fromEnter);
      if (exact != null) {
        _clearSearch();
        await _addProduct(exact);
      }
    } catch (e) {
      if (!mounted || seq != _searchSeq) return;
      _setError(apiErrorMessage(e, 'Поиск товара не удался'));
    } finally {
      if (mounted && seq == _searchSeq) setState(() => _searching = false);
    }
  }

  /// A barcode/code that matches exactly one product is added right away
  /// (scanner or typing). An exact name match - or a single result - is
  /// added on Enter, so typing "Молоко" doesn't grab "Молоко" while the
  /// cashier is still on their way to "Молоко 3,2%".
  PosProduct? _exactMatch(List<PosProduct> results, String query, {required bool fromEnter}) {
    final q = query.toLowerCase();
    final byCode = results.where((p) => p.code.isNotEmpty && p.code.toLowerCase() == q).toList();
    if (byCode.length == 1) return byCode.first;
    if (!fromEnter) return null;
    final byName = results.where((p) => p.name.trim().toLowerCase() == q).toList();
    if (byName.length == 1) return byName.first;
    if (results.length == 1) return results.first;
    return null;
  }

  void _clearSearch() {
    _searchDebounce?.cancel();
    _searchSeq++;
    _searchController.clear();
    setState(() {
      _searchResults = [];
      _searching = false;
      _searchedOnce = false;
    });
    _focusSearch();
  }

  // ------------------------------------------------------------------ cart

  Future<void> _refreshCart() async {
    try {
      final cart = await _repo.getCart();
      if (mounted) setState(() => _cart = cart);
    } catch (e) {
      _setError(apiErrorMessage(e, 'Не удалось загрузить корзину'));
    }
  }

  Future<void> _refreshHeldCount() async {
    try {
      final held = await _repo.heldCarts();
      if (mounted) setState(() => _heldCount = held.length);
    } catch (_) {}
  }

  List<_CartLine> get _lines {
    if (_isOnline || _offlineCartItems.isEmpty) {
      final items = (_cart?['items'] as List?) ?? const [];
      return items.cast<Map<String, dynamic>>().map((item) {
        final productId = (item['product_id'] as num).toInt();
        return _CartLine(
          itemId: (item['id'] as num?)?.toInt(),
          productId: productId,
          name: item['product_name']?.toString() ?? 'Товар #$productId',
          code: item['product_code']?.toString(),
          variant: (item['variant']?.toString().isEmpty ?? true) ? null : item['variant'].toString(),
          price: (item['price'] as num?)?.toDouble() ?? 0,
          originalPrice: (item['original_price'] as num?)?.toDouble(),
          discountPercent: (item['discount_percent'] as num?)?.toDouble() ?? 0,
          quantity: (item['quantity'] as num?)?.toInt() ?? 1,
        );
      }).toList();
    }
    return _offlineCartItems
        .map((item) => _CartLine(
              productId: item['product_id'] as int,
              name: item['name']?.toString() ?? '',
              code: item['code']?.toString(),
              price: (item['unit_price'] as num).toDouble(),
              quantity: (item['quantity'] as num).toInt(),
            ))
        .toList();
  }

  bool get _usingOfflineCart => !_isOnline || _offlineCartItems.isNotEmpty;

  double get _total {
    if (_usingOfflineCart && _offlineCartItems.isNotEmpty) {
      return _lines.fold(0, (sum, l) => sum + l.lineTotal);
    }
    return (_cart?['total'] as num?)?.toDouble() ?? 0;
  }

  Future<void> _addProduct(PosProduct product) async {
    String? variant;
    if (product.hasVariants) {
      final isOnline = await _refreshIsOnline();
      if (!isOnline) {
        _setError('Товар с вариантами нельзя продать без связи с сервером');
        return;
      }
      final variants = product.inStockVariants;
      if (variants.isEmpty) {
        _setError('«${product.name}»: нет вариантов в наличии');
        return;
      }
      variant = variants.length == 1 ? variants.first.type : await _pickVariant(product, variants);
      if (variant == null) {
        _focusSearch();
        return;
      }
    }
    await _addToCart(product, variant);
    _focusSearch();
  }

  Future<String?> _pickVariant(PosProduct product, List<PosVariant> variants) {
    return showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text('Вариант: ${product.name}'),
        children: [
          for (final v in variants)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, v.type),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(v.type, style: const TextStyle(fontSize: 16)),
                    Text('Остаток: ${v.qty}', style: TextStyle(color: Colors.grey.shade700)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _addToCart(PosProduct product, String? variant) async {
    _setError(null);
    if (!await _refreshIsOnline()) {
      setState(() {
        final index = _offlineCartItems.indexWhere((item) => item['product_id'] == product.id);
        if (index == -1) {
          _offlineCartItems.add({
            'product_id': product.id,
            'name': product.name,
            'code': product.code,
            'quantity': 1,
            'unit_price': product.unitPrice,
          });
        } else {
          final item = _offlineCartItems[index];
          item['quantity'] = (item['quantity'] as int) + 1;
        }
      });
      return;
    }
    setState(() => _busy = true);
    try {
      final existing = _lines.where((l) => l.productId == product.id && l.variant == variant && l.itemId != null);
      final Map<String, dynamic> cart = existing.isNotEmpty
          ? await _repo.updateQuantity(existing.first.itemId!, existing.first.quantity + 1)
          : await _repo.addToCart(productId: product.id, variant: variant);
      if (mounted) setState(() => _cart = cart);
    } catch (e) {
      _setError(apiErrorMessage(e, 'Не удалось добавить товар'));
      await _refreshCart();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changeQuantity(_CartLine line, int quantity) async {
    if (quantity < 1) return;
    _setError(null);
    if (line.itemId == null) {
      setState(() {
        final item = _offlineCartItems.firstWhere((i) => i['product_id'] == line.productId);
        item['quantity'] = quantity;
      });
      return;
    }
    setState(() => _busy = true);
    try {
      final cart = await _repo.updateQuantity(line.itemId!, quantity);
      if (mounted) setState(() => _cart = cart);
    } catch (e) {
      _setError(apiErrorMessage(e, 'Не удалось изменить количество'));
      await _refreshCart();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _removeLine(_CartLine line) async {
    _setError(null);
    if (line.itemId == null) {
      setState(() => _offlineCartItems.removeWhere((i) => i['product_id'] == line.productId));
      return;
    }
    setState(() => _busy = true);
    try {
      final cart = await _repo.removeItem(line.itemId!);
      if (mounted) setState(() => _cart = cart);
    } catch (e) {
      _setError(apiErrorMessage(e, 'Не удалось удалить товар'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ------------------------------------------------------- deferred orders

  Future<void> _holdCart() async {
    setState(() => _busy = true);
    try {
      await _repo.holdCart();
      await Future.wait([_refreshCart(), _refreshHeldCount()]);
      _showSnack('Заказ отложен');
    } catch (e) {
      _setError(apiErrorMessage(e, 'Не удалось отложить заказ'));
    } finally {
      if (mounted) setState(() => _busy = false);
      _focusSearch();
    }
  }

  Future<void> _openHeldCarts() async {
    await showDialog<void>(
      context: context,
      builder: (context) => _HeldCartsDialog(
        repository: _repo,
        currentCartEmpty: _lines.isEmpty,
        onResumed: () async {
          await Future.wait([_refreshCart(), _refreshHeldCount()]);
        },
      ),
    );
    await _refreshHeldCount();
    _focusSearch();
  }

  // -------------------------------------------------------------- checkout

  Future<void> _checkout() async {
    final lines = _lines;
    if (lines.isEmpty) return;
    if (_shiftBlocksSales) {
      _setError('Сначала начните смену');
      return;
    }
    final total = _total;
    final isOnline = await _refreshIsOnline();
    if (!mounted) return;
    final payment = await showDialog<PaymentResult>(
      context: context,
      builder: (context) => PaymentDialog(total: total, allowNonCash: isOnline && !_usingOfflineCart),
    );
    if (payment == null) {
      _focusSearch();
      return;
    }

    setState(() {
      _busy = true;
      _errorMessage = null;
    });
    final cartSnapshot = _cart;
    String? orderCreatedAt;
    try {
      String receiptNumber;
      if (await _refreshIsOnline() && !_usingOfflineCart) {
        final result = await _repo.placeOrder(
          paymentMethod: payment.paymentMethod,
          paidAmount: payment.paidAmount,
          changeAmount: payment.changeAmount,
          cashAmount: payment.paymentMethod == 'mixed' ? payment.cashAmount : null,
        );
        final orderMap = result['order'] as Map<String, dynamic>?;
        receiptNumber = orderMap?['id']?.toString() ?? 'б/н';
        orderCreatedAt = orderMap?['created_at'] as String?;
        await _refreshCart();
      } else {
        if (payment.paymentMethod != 'cash_on_delivery') {
          throw StateError('offline non-cash');
        }
        final items = lines
            .map((l) => {'product_id': l.productId, 'name': l.name, 'quantity': l.quantity, 'unit_price': l.price})
            .toList();
        await _repo.placeOrderOffline({'items': items}, paidAmount: payment.paidAmount);
        setState(() => _offlineCartItems.clear());
        receiptNumber = 'офлайн-${DateTime.now().millisecondsSinceEpoch}';
      }

      _showSnack(
        payment.changeAmount > 0
            ? 'Заказ №$receiptNumber оформлен. Сдача: ${formatMoney(payment.changeAmount)}'
            : 'Заказ №$receiptNumber оформлен',
      );
      unawaited(widget.shiftController?.refresh());
      unawaited(_printReceipt(lines, cartSnapshot, payment, receiptNumber, total, orderCreatedAt));
      _clearSearch();
    } catch (e) {
      _setError(apiErrorMessage(e, 'Не удалось оформить заказ'));
    } finally {
      if (mounted) setState(() => _busy = false);
      _focusSearch();
    }
  }

  Future<void> _printReceipt(
    List<_CartLine> lines,
    Map<String, dynamic>? cartSnapshot,
    PaymentResult payment,
    String receiptNumber,
    double total,
    String? orderCreatedAt,
  ) async {
    double discount = 0;
    if (cartSnapshot != null && _offlineCartItems.isEmpty) {
      discount = ((cartSnapshot['item_discount'] as num?)?.toDouble() ?? 0) +
          ((cartSnapshot['ext_discount'] as num?)?.toDouble() ?? 0) +
          ((cartSnapshot['coupon_discount'] as num?)?.toDouble() ?? 0);
    }
    await widget.receiptPrinterService.printReceipt(
      items: [
        for (final l in lines)
          ReceiptLine(
            name: l.variant == null ? l.name : '${l.name} (${l.variant})',
            quantity: l.quantity,
            unitPrice: l.price,
            originalPrice: l.originalPrice,
            discountPercent: l.discountPercent,
          ),
      ],
      discount: discount,
      total: total,
      paymentMethod: payment.paymentMethod,
      cashAmount: payment.cashAmount,
      cardAmount: payment.cardAmount,
      changeAmount: payment.changeAmount > 0 ? payment.changeAmount : null,
      receiptNumber: receiptNumber,
      // The backend sends a naive UTC datetime ("2026-12-12 11:34:06", no
      // "Z") - DateTime.parse would read that as device-local as-is, which
      // is wrong by the device's UTC offset. Mark it explicitly UTC, then
      // convert to the device's own local time (not hardcoded to any one
      // city) for what actually gets printed. An offline sale has no
      // server order yet, so it keeps the default DateTime.now().
      timestamp: orderCreatedAt == null ? null : _parseServerUtc(orderCreatedAt)?.toLocal(),
    );
  }

  DateTime? _parseServerUtc(String raw) {
    final normalized = raw.replaceFirst(' ', 'T');
    final isoUtc = normalized.endsWith('Z') || RegExp(r'[+-]\d\d:\d\d$').hasMatch(normalized)
        ? normalized
        : '${normalized}Z';
    return DateTime.tryParse(isoUtc);
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message, style: const TextStyle(fontSize: 16))));
  }

  // ------------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(flex: 5, child: _buildSearchPanel()),
            const SizedBox(width: 16),
            Expanded(flex: 4, child: _buildOrderPanel()),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchPanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _searchController,
          focusNode: _searchFocusNode,
          autofocus: true,
          style: const TextStyle(fontSize: 18),
          decoration: InputDecoration(
            hintText: 'Поиск: название, артикул или штрихкод',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _searchController.text.isEmpty
                ? const Icon(Icons.qr_code_scanner)
                : IconButton(icon: const Icon(Icons.clear), onPressed: _clearSearch),
          ),
          onChanged: _onSearchChanged,
          onSubmitted: _onSearchSubmitted,
        ),
        SizedBox(height: 4, child: _searching ? const LinearProgressIndicator() : null),
        if (!_isOnline)
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text('Нет связи — поиск по локальному каталогу, оплата только наличными',
                style: TextStyle(color: Colors.orange)),
          ),
        if (_errorMessage != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_errorMessage!, style: const TextStyle(color: Colors.red, fontSize: 15)),
          ),
        const SizedBox(height: 8),
        Expanded(
          child: Card(
            margin: EdgeInsets.zero,
            child: _searchResults.isEmpty
                ? Center(
                    child: Text(
                      _searchedOnce && !_searching
                          ? 'Ничего не найдено'
                          : 'Начните вводить название или отсканируйте штрихкод',
                      style: TextStyle(color: Colors.grey.shade600, fontSize: 16),
                    ),
                  )
                : ListView.separated(
                    itemCount: _searchResults.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final product = _searchResults[index];
                      return ListTile(
                        title: Text(product.name, style: const TextStyle(fontSize: 16)),
                        subtitle: Text(
                          [
                            if (product.code.isNotEmpty) product.code,
                            'остаток ${product.currentStock} шт.',
                            if (product.hasVariants) 'есть варианты',
                          ].join(' · '),
                        ),
                        trailing: Text(formatMoney(product.unitPrice),
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                        onTap: _busy
                            ? null
                            : () {
                                _clearSearch();
                                _addProduct(product);
                              },
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildOrderPanel() {
    final lines = _lines;
    final online = _isOnline && !_usingOfflineCart;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text('Заказ', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(width: 8),
                if (lines.isNotEmpty)
                  Text('${lines.fold<int>(0, (s, l) => s + l.quantity)} шт.',
                      style: TextStyle(color: Colors.grey.shade700)),
                const Spacer(),
                TextButton.icon(
                  onPressed: online && !_busy ? _openHeldCarts : null,
                  icon: Badge(
                    isLabelVisible: _heldCount > 0,
                    label: Text('$_heldCount'),
                    child: const Icon(Icons.pause_circle_outline),
                  ),
                  label: const Text('Отложенные'),
                ),
              ],
            ),
            const Divider(),
            Expanded(
              child: lines.isEmpty
                  ? Center(
                      child: Text('Заказ пуст', style: TextStyle(color: Colors.grey.shade600, fontSize: 16)),
                    )
                  : ListView.separated(
                      itemCount: lines.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) => _buildLine(lines[index]),
                    ),
            ),
            const Divider(),
            ..._buildTotals(online),
            if (_shiftBlocksSales)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('Смена не начата — нажмите «Начать смену», чтобы оформлять заказы',
                    style: TextStyle(color: Colors.red.shade700, fontWeight: FontWeight.w600)),
              ),
            const SizedBox(height: 12),
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: online && lines.isNotEmpty && !_busy ? _holdCart : null,
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 56)),
                  icon: const Icon(Icons.pause),
                  label: const Text('Отложить'),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: lines.isNotEmpty && !_busy && !_shiftBlocksSales ? _checkout : null,
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 56)),
                    icon: const Icon(Icons.shopping_cart_checkout),
                    label: const Text('Оформить заказ', style: TextStyle(fontSize: 18)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLine(_CartLine line) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(line.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (line.variant != null)
                      Text('${line.variant!} · ', style: TextStyle(fontSize: 13, color: Colors.grey.shade700)),
                    if (line.itemId != null) ...[
                      // Server-cart lines: tap the price or the discount % to
                      // override either one - the server keeps them in sync
                      // against the line's fixed original_price.
                      if (line.originalPrice != null && line.originalPrice! > line.price) ...[
                        Text(
                          formatMoney(line.originalPrice!),
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.grey.shade500,
                            decoration: TextDecoration.lineThrough,
                          ),
                        ),
                        const SizedBox(width: 4),
                      ],
                      InkWell(
                        onTap: _busy ? null : () => _editPrice(line),
                        child: Text(
                          '${formatMoney(line.price)} / шт.',
                          style: TextStyle(
                            fontSize: 13,
                            color: Theme.of(context).colorScheme.primary,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
                      const Text(' · ', style: TextStyle(fontSize: 13, color: Colors.grey)),
                      InkWell(
                        onTap: _busy ? null : () => _editDiscountPercent(line),
                        child: Text(
                          'скидка ${line.discountPercent.toStringAsFixed(line.discountPercent % 1 == 0 ? 0 : 1)}%',
                          style: TextStyle(
                            fontSize: 13,
                            color: Theme.of(context).colorScheme.primary,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
                    ] else
                      Text('Цена: ${formatMoney(line.price)} / шт.',
                          style: TextStyle(fontSize: 13, color: Colors.grey.shade700)),
                  ],
                ),
              ],
            ),
          ),
          Text('Кол-во:', style: TextStyle(fontSize: 13, color: Colors.grey.shade700)),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: _busy || line.quantity <= 1 ? null : () => _changeQuantity(line, line.quantity - 1),
            icon: const Icon(Icons.remove_circle_outline),
          ),
          InkWell(
            onTap: _busy ? null : () => _editQuantity(line),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Text('${line.quantity}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: _busy ? null : () => _changeQuantity(line, line.quantity + 1),
            icon: const Icon(Icons.add_circle_outline),
          ),
          SizedBox(
            width: 96,
            child: Text(formatMoney(line.lineTotal),
                textAlign: TextAlign.right, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          ),
          IconButton(
            tooltip: 'Убрать',
            onPressed: _busy ? null : () => _removeLine(line),
            icon: Icon(Icons.delete_outline, color: Colors.red.shade400),
          ),
        ],
      ),
    );
  }

  Future<void> _editQuantity(_CartLine line) async {
    final controller = TextEditingController(text: '${line.quantity}');
    final value = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(line.name),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Количество'),
          onSubmitted: (v) => Navigator.pop(context, int.tryParse(v)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(context, int.tryParse(controller.text)), child: const Text('OK')),
        ],
      ),
    );
    if (value != null && value >= 1 && value != line.quantity) await _changeQuantity(line, value);
    _focusSearch();
  }

  Future<void> _editPrice(_CartLine line) async {
    final itemId = line.itemId;
    if (itemId == null) return;
    String fmt(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
    double? parse(String v) => double.tryParse(v.replaceAll(RegExp(r'\s'), '').replaceAll(',', '.'));
    final controller = TextEditingController(text: fmt(line.price));
    final price = await showDialog<double>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(line.name),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Цена за единицу'),
          onSubmitted: (v) => Navigator.pop(context, parse(v)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(context, parse(controller.text)), child: const Text('OK')),
        ],
      ),
    );
    controller.dispose();
    if (price != null && price >= 0 && price != line.price) {
      _setError(null);
      setState(() => _busy = true);
      try {
        final cart = await _repo.updatePrice(itemId, price);
        if (mounted) setState(() => _cart = cart);
      } catch (e) {
        _setError(apiErrorMessage(e, 'Не удалось изменить цену'));
        await _refreshCart();
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
    _focusSearch();
  }

  Future<void> _editDiscountPercent(_CartLine line) async {
    final itemId = line.itemId;
    if (itemId == null) return;
    final controller = TextEditingController(
      text: line.discountPercent % 1 == 0 ? line.discountPercent.toStringAsFixed(0) : line.discountPercent.toStringAsFixed(1),
    );
    final percent = await showDialog<double>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(line.name),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Скидка, % от исходной цены'),
          onSubmitted: (v) => Navigator.pop(context, double.tryParse(v)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(context, double.tryParse(controller.text)), child: const Text('OK')),
        ],
      ),
    );
    controller.dispose();
    if (percent != null && percent >= 0 && percent <= 100 && percent != line.discountPercent) {
      _setError(null);
      setState(() => _busy = true);
      try {
        final cart = await _repo.updateDiscountPercent(itemId, percent);
        if (mounted) setState(() => _cart = cart);
      } catch (e) {
        _setError(apiErrorMessage(e, 'Не удалось изменить скидку'));
        await _refreshCart();
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
    _focusSearch();
  }

  List<Widget> _buildTotals(bool online) {
    Widget row(String label, double value, {bool big = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label, style: TextStyle(fontSize: big ? 22 : 15, fontWeight: big ? FontWeight.w700 : null)),
              Text(formatMoney(value), style: TextStyle(fontSize: big ? 26 : 15, fontWeight: FontWeight.w700)),
            ],
          ),
        );
    final cart = _cart;
    final widgets = <Widget>[];
    if (online && cart != null) {
      final subtotal = (cart['subtotal'] as num?)?.toDouble() ?? 0;
      final tax = (cart['tax'] as num?)?.toDouble() ?? 0;
      final discount = ((cart['item_discount'] as num?)?.toDouble() ?? 0) +
          ((cart['ext_discount'] as num?)?.toDouble() ?? 0) +
          ((cart['coupon_discount'] as num?)?.toDouble() ?? 0);
      if (tax > 0 || discount > 0) widgets.add(row('Подытог', subtotal));
      if (tax > 0) widgets.add(row('Налог', tax));
      if (discount > 0) widgets.add(row('Скидка', -discount));
    }
    widgets.add(row('Итого', _total, big: true));
    return widgets;
  }
}

/// List of deferred (held) orders: resume one into the terminal's cart, or
/// cancel it for good.
class _HeldCartsDialog extends StatefulWidget {
  const _HeldCartsDialog({required this.repository, required this.currentCartEmpty, required this.onResumed});

  final PosRepository repository;
  final bool currentCartEmpty;
  final Future<void> Function() onResumed;

  @override
  State<_HeldCartsDialog> createState() => _HeldCartsDialogState();
}

class _HeldCartsDialogState extends State<_HeldCartsDialog> {
  List<Map<String, dynamic>>? _carts;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final carts = await widget.repository.heldCarts();
      if (mounted) setState(() => _carts = carts);
    } catch (e) {
      if (mounted) setState(() => _error = apiErrorMessage(e, 'Не удалось загрузить отложенные заказы'));
    }
  }

  Future<void> _resume(int id) async {
    setState(() => _busy = true);
    try {
      await widget.repository.resumeCart(id);
      await widget.onResumed();
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => _error = apiErrorMessage(e, 'Не удалось продолжить заказ'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _discard(int id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Отменить отложенный заказ?'),
        content: const Text('Заказ будет удалён без возможности восстановления.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Нет')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _busy = true);
    try {
      await widget.repository.discardCart(id);
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = apiErrorMessage(e, 'Не удалось отменить заказ'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final carts = _carts;
    return AlertDialog(
      title: const Text('Отложенные заказы'),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!widget.currentCartEmpty)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text('Чтобы продолжить отложенный заказ, сначала оформите или отложите текущий.',
                    style: TextStyle(color: Colors.orange)),
              ),
            if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
            if (carts == null)
              const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
            else if (carts.isEmpty)
              const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('Отложенных заказов нет')))
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: carts.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final cart = carts[index];
                    final id = (cart['id'] as num).toInt();
                    final itemCount = (cart['items'] as List?)?.length ?? (cart['item_count'] as num?)?.toInt();
                    return ListTile(
                      title: Text('Заказ #$id · ${formatMoney((cart['total'] as num?) ?? 0)}'),
                      subtitle: Text([
                        if (cart['customer_name'] != null) cart['customer_name'].toString(),
                        if (itemCount != null) 'позиций: $itemCount',
                      ].join(' · ')),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FilledButton(
                            onPressed: _busy || !widget.currentCartEmpty ? null : () => _resume(id),
                            child: const Text('Продолжить'),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            tooltip: 'Удалить',
                            onPressed: _busy ? null : () => _discard(id),
                            icon: Icon(Icons.delete_outline, color: Colors.red.shade400),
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
