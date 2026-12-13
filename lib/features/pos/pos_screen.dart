import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/connectivity/connectivity_service.dart';
import '../../core/db/local_store.dart';
import '../../core/format/money.dart';
import '../../core/network/api_client.dart';
import '../receipt/receipt_data.dart';
import '../receipt/receipt_printer_service.dart';
import '../shift/shift_bar.dart';
import '../shift/shift_repository.dart' show apiErrorMessage;
import 'payment_dialog.dart';
import 'pos_repository.dart';
import 'quick_products_dialog.dart';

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

  /// The price this line was added at (before any cashier discount) - the
  /// fixed base the discount % is counted from (docs, section 4).
  final double? originalPrice;
  final double discountPercent;
  final int quantity;

  double get basePrice => originalPrice ?? price;
  double get lineTotal => price * quantity;

  /// Identity of the row across cart refreshes (keeps the row's text fields
  /// alive while the server answers).
  String get key => itemId != null ? 'i$itemId' : 'p$productId/${variant ?? ''}';
}

/// Trims "12.50" -> "12.5", "12.00" -> "12".
String _plain(double v, {int decimals = 2}) {
  var s = v.toStringAsFixed(decimals);
  if (s.contains('.')) s = s.replaceFirst(RegExp(r'\.?0+$'), '');
  return s;
}

double? _parseNum(String v) => double.tryParse(v.replaceAll(RegExp(r'\s'), '').replaceAll(',', '.'));

double _round2(double v) => (v * 100).roundToDouble() / 100;

/// The POS screen.
///
/// Left: the search field and, right under it, the order itself - one row
/// per product (name, barcode under it, then editable quantity / unit price
/// / discount %, where price and % recalculate each other live as you type).
/// Search results drop down over the list; an exact barcode/name match goes
/// straight into the order and clears the search.
///
/// Right: date/time, seller, register (the shift's warehouse), the totals
/// breakdown, and the actions (quick products, receipt discount, coupon,
/// deferred orders, checkout).
///
/// Online, the order lives in the server-side cart (`/admin/pos/*`);
/// offline, it's held in memory and checkout queues an `OutboxSale`.
class PosScreen extends StatefulWidget {
  const PosScreen({
    super.key,
    required this.repository,
    required this.connectivityService,
    required this.receiptPrinterService,
    this.shiftController,
    this.sellerName,
    this.adminId,
    this.store,
    this.onSaleCompleted,
    this.fetchOrderNumber,
  });

  final PosRepository repository;
  final ConnectivityService connectivityService;
  final ReceiptPrinterService receiptPrinterService;

  /// Refreshed after each sale so "заработано сегодня" picks up the new
  /// commission; also the source of the register (warehouse) name.
  final ShiftController? shiftController;

  /// The logged-in admin, shown as "Продавец".
  final String? sellerName;

  /// Offline sales are recorded under this admin.
  final int? adminId;

  /// Where the offline cart is kept, so it survives an app restart.
  final LocalStore? store;

  /// Called after every sale (`offline`: it was queued) - kicks the sync /
  /// the stock refresh.
  final void Function(bool offline)? onSaleCompleted;

  /// Sends a queued sale now and returns the server's order id, or null if
  /// it didn't arrive in time (SyncEngine.orderIdFor).
  final Future<int?> Function(String clientActionId)? fetchOrderNumber;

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
  /// The order while the server is unreachable (persisted in [_store]).
  final List<Map<String, dynamic>> _offlineCartItems = [];

  /// Server-cart lines that were taken over into the offline cart when the
  /// connection dropped - removed from the server cart once it's back, so
  /// they can't be sold a second time.
  final List<int> _serverCleanupIds = [];
  bool _reconciling = false;
  StreamSubscription<bool>? _onlineSub;
  int _heldCount = 0;

  bool _busy = false;
  bool _isOnline = true;
  String? _errorMessage;

  PosRepository get _repo => widget.repository;

  @override
  void initState() {
    super.initState();
    widget.shiftController?.addListener(_onShiftChanged);
    _onlineSub = widget.connectivityService.onlineStream.listen((_) => _refreshIsOnline());
    HardwareKeyboard.instance.addHandler(_routeKeyToSearch);
    _init();
  }

  /// Typing anywhere on the POS screen goes into the search box: a printable
  /// key while focus is NOT in some other text field (row qty/price/%) and
  /// no dialog is open is appended to the search and focus moves there -
  /// so the cashier (or a barcode scanner) never has to click it first.
  /// Backspace / Enter are forwarded too once there is search text.
  bool _routeKeyToSearch(KeyEvent event) {
    if (!mounted || event is KeyUpEvent) return false;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return false; // a dialog/screen is on top
    final focus = FocusManager.instance.primaryFocus;
    if (focus == _searchFocusNode) return false; // already there - normal typing
    if (focus?.context?.findAncestorStateOfType<EditableTextState>() != null) return false; // another field
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed || keyboard.isAltPressed || keyboard.isMetaPressed) return false;

    final text = _searchController.text;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.backspace) {
      if (text.isEmpty) return false;
      _setSearchText(text.substring(0, text.length - 1));
      return true;
    }
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) {
      if (text.trim().isEmpty) return false;
      _searchFocusNode.requestFocus();
      _onSearchSubmitted(text);
      return true;
    }
    final char = event.character;
    if (char == null || char.isEmpty || char.codeUnitAt(0) < 0x20 || char.codeUnitAt(0) == 0x7F) return false;
    _setSearchText(text + char);
    return true;
  }

  void _setSearchText(String value) {
    _searchController.value = TextEditingValue(text: value, selection: TextSelection.collapsed(offset: value.length));
    _searchFocusNode.requestFocus();
    _onSearchChanged(value);
  }

  void _onShiftChanged() {
    if (mounted) setState(() {});
  }

  /// No checkout without an open shift (once the server has said so).
  bool get _shiftBlocksSales => widget.shiftController?.blocksSales ?? false;

  @override
  void dispose() {
    widget.shiftController?.removeListener(_onShiftChanged);
    HardwareKeyboard.instance.removeHandler(_routeKeyToSearch);
    _onlineSub?.cancel();
    _searchDebounce?.cancel();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    await _loadOfflineCart();
    if (await _refreshIsOnline()) {
      await Future.wait([_refreshCart(), _refreshHeldCount()]);
      await _cleanupServerLines();
    }
  }

  Future<bool> _refreshIsOnline() async {
    final isOnline = await widget.connectivityService.isOnlineNow();
    if (mounted && isOnline != _isOnline) {
      setState(() => _isOnline = isOnline);
      if (isOnline) {
        unawaited(_cleanupServerLines());
      } else {
        _takeServerCartOffline();
      }
    }
    return isOnline;
  }

  // ---------------------------------------------------------- offline cart

  String get _offlineCartKey => 'pos.offline_cart.${widget.adminId ?? 0}';

  Future<void> _loadOfflineCart() async {
    final saved = await widget.store?.readMap(_offlineCartKey);
    if (saved == null || !mounted) return;
    setState(() {
      _offlineCartItems
        ..clear()
        ..addAll(((saved['items'] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)));
      _serverCleanupIds
        ..clear()
        ..addAll(((saved['cleanup'] as List?) ?? const []).map((e) => (e as num).toInt()));
    });
  }

  Future<void> _saveOfflineCart() async {
    final store = widget.store;
    if (store == null) return;
    if (_offlineCartItems.isEmpty && _serverCleanupIds.isEmpty) {
      await store.remove(_offlineCartKey);
    } else {
      await store.write(_offlineCartKey, {'items': _offlineCartItems, 'cleanup': _serverCleanupIds});
    }
  }

  /// Every change to the offline cart goes through here: UI + persisted.
  void _updateOffline(VoidCallback change) {
    setState(change);
    unawaited(_saveOfflineCart());
  }

  static String? _variantOf(Map<String, dynamic> item) {
    final v = item['variant']?.toString();
    return v == null || v.isEmpty ? null : v;
  }

  /// Connection lost with an order in the server cart: carry on with the
  /// same lines in the offline cart.
  void _takeServerCartOffline() {
    final items = ((_cart?['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
    if (items.isEmpty || _offlineCartItems.isNotEmpty || !mounted) return;
    _updateOffline(() {
      for (final item in items) {
        final price = (item['price'] as num?)?.toDouble() ?? 0;
        _offlineCartItems.add({
          'product_id': (item['product_id'] as num).toInt(),
          'name': item['product_name']?.toString() ?? '',
          'code': item['product_code']?.toString(),
          'variant': _variantOf(item),
          'quantity': (item['quantity'] as num?)?.toInt() ?? 1,
          'unit_price': price,
          'original_price': (item['original_price'] as num?)?.toDouble() ?? price,
        });
        final id = (item['id'] as num?)?.toInt();
        if (id != null) _serverCleanupIds.add(id);
      }
      _cart = null;
    });
  }

  /// Server back: clear the server-cart lines taken offline, then move the
  /// offline order (if any) into the server cart so it can be finished with
  /// any payment method, discounts, etc. Whatever can't be moved stays in
  /// the offline cart (and can still be sold for cash, queued).
  /// Server back: remove the server-cart lines that were taken into the
  /// local cart when the connection dropped (else they could be sold twice).
  Future<void> _cleanupServerLines() async {
    if (_serverCleanupIds.isEmpty || !mounted) return;
    for (final id in List.of(_serverCleanupIds)) {
      try {
        await _repo.removeItem(id);
      } catch (e) {
        if (ApiClient.isConnectionFailure(e)) return;
        // Already gone (sold/removed elsewhere) - nothing to clean up.
      }
      _updateOffline(() => _serverCleanupIds.remove(id));
    }
    await _refreshCart();
  }

  /// Receipt discount / coupon / «Отложить» exist only in the server cart:
  /// moves the local order there first. True = done (or nothing to move).
  Future<bool> _ensureServerCart() async {
    if (_offlineCartItems.isEmpty) return true;
    if (!await _refreshIsOnline()) {
      _setError('Нет связи с сервером — это действие сейчас недоступно');
      return false;
    }
    await _cleanupServerLines();
    await _reconcileOnline();
    if (_offlineCartItems.isNotEmpty) {
      _errorMessage ??= 'Не удалось перенести заказ на сервер — попробуйте ещё раз';
      if (mounted) setState(() {});
      return false;
    }
    return true;
  }

  /// Moves the local order into the server cart (add-to-cart + price-update
  /// for edited prices). Whatever can't be moved stays local.
  Future<void> _reconcileOnline() async {
    if (_reconciling || !mounted) return;
    if (_offlineCartItems.isEmpty) return;
    _reconciling = true;
    setState(() => _busy = true);
    try {
      for (final item in List.of(_offlineCartItems)) {
        final productId = item['product_id'] as int;
        final variant = item['variant'] as String?;
        Map<String, dynamic> cart;
        try {
          cart = await _repo.addToCart(
            productId: productId,
            variant: variant,
            quantity: (item['quantity'] as num).toInt(),
          );
          final price = (item['unit_price'] as num).toDouble();
          final original = (item['original_price'] as num?)?.toDouble() ?? price;
          if ((price - original).abs() > 0.004) {
            final line = ((cart['items'] as List?) ?? const []).cast<Map<String, dynamic>>().where(
                  (l) => (l['product_id'] as num).toInt() == productId && (l['variant'] ?? '') == (variant ?? ''),
                );
            if (line.isNotEmpty) await _repo.updatePrice((line.first['id'] as num).toInt(), price);
          }
        } catch (e) {
          if (!ApiClient.isConnectionFailure(e)) {
            _setError('«${item['name']}»: ${apiErrorMessage(e, 'не удалось перенести в корзину')} — позиция осталась в офлайн-заказе');
          }
          return;
        }
        _updateOffline(() => _offlineCartItems.remove(item));
      }
    } finally {
      _reconciling = false;
      await _refreshCart();
      if (mounted) setState(() => _busy = false);
    }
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
    setState(() {}); // clear-button visibility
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
    final warehouseId = widget.shiftController?.status.warehouseId;
    try {
      // 1) Local catalog first - instant, also on a slow connection.
      final local = await _repo.adjustStock(await _repo.searchProductOffline(query), warehouseId: warehouseId);
      if (!mounted || seq != _searchSeq) return;
      final localExact = _exactMatch(local, query, fromEnter: fromEnter);
      if (localExact != null) {
        _clearSearch();
        await _addProduct(localExact);
        return;
      }
      if (local.isNotEmpty) {
        setState(() {
          _searchResults = local;
          _searchedOnce = true;
        });
      }
      // 2) The server (fresh stock, products not in the local catalog yet) -
      // the list is updated only if the query hasn't changed meanwhile.
      if (!await _refreshIsOnline()) {
        if (mounted && seq == _searchSeq) setState(() => _searchedOnce = true);
        return;
      }
      List<PosProduct> remote;
      try {
        remote = await _repo.adjustStock(await _repo.searchProduct(query), warehouseId: warehouseId);
      } catch (e) {
        if (local.isNotEmpty || ApiClient.isConnectionFailure(e)) {
          if (mounted && seq == _searchSeq) setState(() => _searchedOnce = true);
          return;
        }
        rethrow;
      }
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _searchResults = remote.isNotEmpty ? remote : local;
        _searchedOnce = true;
      });
      final exact = _exactMatch(_searchResults, query, fromEnter: fromEnter);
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
    if (_offlineCartItems.isEmpty) {
      final items = (_isOnline ? (_cart?['items'] as List?) : null) ?? const [];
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
    return _offlineCartItems.map((item) {
      final price = (item['unit_price'] as num).toDouble();
      final original = (item['original_price'] as num?)?.toDouble() ?? price;
      return _CartLine(
        productId: item['product_id'] as int,
        name: item['name']?.toString() ?? '',
        code: item['code']?.toString(),
        variant: item['variant'] as String?,
        price: price,
        originalPrice: original,
        discountPercent: original > 0 ? math.max(0, (original - price) / original * 100) : 0,
        quantity: (item['quantity'] as num).toInt(),
      );
    }).toList();
  }

  bool get _usingOfflineCart => !_isOnline || _offlineCartItems.isNotEmpty || !_serverCartActive;

  /// The order lives in the server cart (resumed deferred order, receipt
  /// discount / coupon applied) rather than the local one.
  bool get _serverCartActive =>
      _offlineCartItems.isEmpty && _isOnline && ((_cart?['items'] as List?)?.isNotEmpty ?? false);

  double get _total {
    if (_usingOfflineCart && _offlineCartItems.isNotEmpty) {
      return _lines.fold(0, (sum, l) => sum + l.lineTotal);
    }
    return (_cart?['total'] as num?)?.toDouble() ?? 0;
  }

  Map<String, dynamic> _offlineItem(_CartLine line) => _offlineCartItems
      .firstWhere((i) => i['product_id'] == line.productId && i['variant'] == line.variant);

  Future<void> _addProduct(PosProduct product) async {
    String? variant;
    if (product.hasVariants) {
      final variants = product.inStockVariants;
      if (variants.isEmpty) {
        _setError('«${product.name}»: нет вариантов в наличии');
        return;
      }
      if (!mounted) return;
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
    // New orders are built locally (instant). The server cart is only used
    // while it already holds the order (resumed deferred order, discount /
    // coupon applied) - then edits go there.
    if (_serverCartActive && await _refreshIsOnline()) {
      final existing = _lines.where((l) => l.productId == product.id && l.variant == variant && l.itemId != null);
      final ok = await _mutateCart(
        () => existing.isNotEmpty
            ? _repo.updateQuantity(existing.first.itemId!, existing.first.quantity + 1)
            : _repo.addToCart(productId: product.id, variant: variant),
        'Не удалось добавить товар',
      );
      // Server dropped out mid-request: the cart is offline now, add there.
      if (ok || _isOnline) return;
    }
    _updateOffline(() {
      final index = _offlineCartItems.indexWhere((item) => item['product_id'] == product.id && item['variant'] == variant);
      if (index == -1) {
        _offlineCartItems.add({
          'product_id': product.id,
          'name': product.name,
          'code': product.code,
          'variant': variant,
          'quantity': 1,
          'unit_price': product.unitPrice,
          'original_price': product.unitPrice,
        });
      } else {
        final item = _offlineCartItems[index];
        item['quantity'] = (item['quantity'] as int) + 1;
      }
    });
  }

  Future<void> _changeQuantity(_CartLine line, int quantity) async {
    if (quantity < 1) return;
    if (line.itemId == null) {
      _updateOffline(() => _offlineItem(line)['quantity'] = quantity);
      return;
    }
    await _mutateCart(() => _repo.updateQuantity(line.itemId!, quantity), 'Не удалось изменить количество');
  }

  /// `PUT /price-update` - the cashier typed the unit price.
  Future<void> _changePrice(_CartLine line, double price) async {
    if (line.itemId == null) {
      _updateOffline(() => _offlineItem(line)['unit_price'] = _round2(price));
      return;
    }
    await _mutateCart(() => _repo.updatePrice(line.itemId!, price), 'Не удалось изменить цену');
  }

  /// `PUT /discount-percent-update` - the cashier typed the %; the server
  /// counts it from original_price, same as the live preview in the row.
  Future<void> _changePercent(_CartLine line, double percent) async {
    if (line.itemId == null) {
      _updateOffline(() => _offlineItem(line)['unit_price'] = _round2(line.basePrice * (1 - percent / 100)));
      return;
    }
    await _mutateCart(() => _repo.updateDiscountPercent(line.itemId!, percent), 'Не удалось изменить скидку');
  }

  Future<void> _removeLine(_CartLine line) async {
    if (line.itemId == null) {
      _updateOffline(() => _offlineCartItems.remove(_offlineItem(line)));
      return;
    }
    await _mutateCart(() => _repo.removeItem(line.itemId!), 'Не удалось удалить товар');
  }

  /// Runs a cart mutation; every `/admin/pos/*` cart call answers with the
  /// updated cart (if one ever doesn't, the cart is simply re-read).
  Future<bool> _mutateCart(Future<Map<String, dynamic>> Function() call, String errorFallback) async {
    _setError(null);
    setState(() => _busy = true);
    try {
      final result = await call();
      if (result['items'] is List) {
        if (mounted) setState(() => _cart = result);
      } else {
        await _refreshCart();
      }
      return true;
    } catch (e) {
      if (ApiClient.isConnectionFailure(e)) {
        // Lost the server: switch this order to the offline cart.
        if (mounted) setState(() => _isOnline = false);
        _takeServerCartOffline();
        _setError('Нет связи с сервером — заказ продолжается офлайн');
      } else {
        _setError(apiErrorMessage(e, errorFallback));
        await _refreshCart();
      }
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String? get _couponCode {
    final code = _cart?['coupon_code']?.toString();
    return code == null || code.isEmpty ? null : code;
  }

  /// Whole-receipt discount: flat amount or percent of the subtotal
  /// (`PUT /update-discount`); 0 removes it.
  Future<void> _editCartDiscount() async {
    if (!await _ensureServerCart()) return;
    if (!mounted) return;
    final cart = _cart;
    var type = cart?['ext_discount_type'] == 'percent' ? 'percent' : 'flat';
    final current = (cart?['ext_discount'] as num?)?.toDouble() ?? 0;
    final controller = TextEditingController(text: current > 0 && type == 'flat' ? _plain(current) : '');
    final result = await showDialog<(double, String)>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          void submit() {
            final value = _parseNum(controller.text);
            if (value == null || value < 0 || (type == 'percent' && value > 100)) return;
            Navigator.pop(context, (value, type));
          }

          return AlertDialog(
            title: const Text('Скидка на весь чек'),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'flat', label: Text('Сумма, тг')),
                      ButtonSegment(value: 'percent', label: Text('Процент, %')),
                    ],
                    selected: {type},
                    onSelectionChanged: (v) => setDialogState(() => type = v.first),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: controller,
                    autofocus: true,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: type == 'percent' ? 'Скидка, % от подытога' : 'Скидка, тг',
                      helperText: '0 — убрать скидку',
                    ),
                    onSubmitted: (_) => submit(),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
              FilledButton(onPressed: submit, child: const Text('Применить')),
            ],
          );
        },
      ),
    );
    if (result != null) {
      await _mutateCart(() => _repo.updateCartDiscount(result.$1, type: result.$2), 'Не удалось применить скидку');
    }
    _focusSearch();
  }

  Future<void> _applyCoupon() async {
    if (!await _ensureServerCart()) return;
    if (!mounted) return;
    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Купон'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Код купона'),
          onSubmitted: (v) => Navigator.pop(context, v.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('Применить')),
        ],
      ),
    );
    if (code != null && code.isNotEmpty) {
      await _mutateCart(() => _repo.applyCoupon(code), 'Купон не применён');
    }
    _focusSearch();
  }

  Future<void> _removeCoupon() async {
    await _mutateCart(_repo.removeCoupon, 'Не удалось убрать купон');
    _focusSearch();
  }

  Future<void> _openQuickProducts() async {
    await showDialog<void>(
      context: context,
      builder: (context) => QuickProductsDialog(repository: _repo, onAdd: _addProduct),
    );
    _focusSearch();
  }

  // ------------------------------------------------------- deferred orders

  Future<void> _holdCart() async {
    if (!await _ensureServerCart()) return;
    if (!mounted) return;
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
    // A row field edited right before the click commits on focus loss -
    // let that land first so the order is placed with the final numbers.
    FocusManager.instance.primaryFocus?.unfocus();
    await Future<void>.delayed(Duration.zero);
    while (_busy && mounted) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    if (!mounted) return;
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
      builder: (context) => PaymentDialog(total: total, offline: !isOnline),
    );
    if (payment == null) {
      _focusSearch();
      return;
    }

    setState(() {
      _busy = true;
      _errorMessage = null;
    });
    final cartSnapshot = _usingOfflineCart ? null : _cart;
    Map<String, dynamic>? orderMap;
    try {
      final receiptNumber = await _nextReceiptNumber();
      String? orderNumber;
      String? queuedId;
      var queuedOffline = false;
      if (!_usingOfflineCart && await _refreshIsOnline()) {
        try {
          final result = await _repo.placeOrder(
            paymentMethod: payment.paymentMethod,
            paidAmount: payment.paidAmount,
            changeAmount: payment.changeAmount,
            cashAmount: payment.paymentMethod == 'mixed' ? payment.cashAmount : null,
          );
          orderMap = result['order'] as Map<String, dynamic>?;
          orderNumber = orderMap?['id']?.toString();
          await _refreshCart();
        } catch (e) {
          // Only when the request never reached the server (no connection /
          // connect timeout) is it safe to fall back to an offline sale - a
          // lost RESPONSE may mean the order was in fact placed.
          final neverSent = e is DioException &&
              e.response == null &&
              (e.type == DioExceptionType.connectionError || e.type == DioExceptionType.connectionTimeout);
          if (!neverSent) rethrow;
          setState(() => _isOnline = false);
          _takeServerCartOffline();
          queuedId = await _queueOfflineSale(lines, payment);
          queuedOffline = true;
        }
      } else {
        // Local order: saved on the terminal and sent to the server in the
        // background - the cashier doesn't wait for a slow connection.
        queuedId = await _queueOfflineSale(lines, payment);
        queuedOffline = true;
      }
      if (queuedId == null) widget.onSaleCompleted?.call(queuedOffline);

      final label = orderNumber != null ? 'Заказ №$orderNumber' : 'Чек №$receiptNumber';
      _showSnack(
        payment.changeAmount > 0 ? '$label оформлен. Сдача: ${formatMoney(payment.changeAmount)}' : '$label оформлен',
      );
      unawaited(widget.shiftController?.refresh());
      unawaited(() async {
        // The server's order number if the background sync gets it in a few
        // seconds; otherwise the receipt goes out without it.
        if (queuedId != null) {
          final id = await widget.fetchOrderNumber?.call(queuedId);
          orderNumber = id?.toString();
          widget.onSaleCompleted?.call(true);
        }
        await _printReceipt(lines, cartSnapshot, orderMap, payment, receiptNumber, total, orderNumber);
      }());
      _clearSearch();
    } catch (e) {
      _setError(apiErrorMessage(e, 'Не удалось оформить заказ'));
    } finally {
      if (mounted) setState(() => _busy = false);
      _focusSearch();
    }
  }

  /// Writes the sale to the local outbox (synced later, see SyncEngine) and
  /// empties the offline cart.
  /// Terminal-wide running receipt number (persisted).
  Future<String> _nextReceiptNumber() async {
    final store = widget.store;
    if (store == null) return '${++_memoryReceiptCounter}';
    final next = (((await store.read('receipt.counter')) as num?)?.toInt() ?? 0) + 1;
    await store.write('receipt.counter', next);
    return '$next';
  }

  static int _memoryReceiptCounter = 0;

  Future<String> _queueOfflineSale(List<_CartLine> lines, PaymentResult payment) async {
    final items = [
      for (final l in lines)
        {'product_id': l.productId, 'name': l.name, 'variant': l.variant, 'quantity': l.quantity, 'unit_price': l.price},
    ];
    final id = await _repo.placeOrderOffline(
      {'items': items},
      paidAmount: payment.paidAmount,
      adminId: widget.adminId,
      paymentMethod: payment.paymentMethod,
      cashAmount: payment.cashAmount,
      cardAmount: payment.cardAmount,
      changeAmount: payment.changeAmount,
    );
    _updateOffline(_offlineCartItems.clear);
    return id;
  }

  /// Receipt data per the shared spec (docs, section 7): the line items and
  /// subtotal/discount breakdown come from the cart snapshot taken BEFORE
  /// `order-place` (it deletes the cart), the totals/payment split from the
  /// `order` the server returned. An offline sale has neither, so it falls
  /// back to what the cashier entered in the payment dialog.
  Future<void> _printReceipt(
    List<_CartLine> lines,
    Map<String, dynamic>? cartSnapshot,
    Map<String, dynamic>? order,
    PaymentResult payment,
    String receiptNumber,
    double total,
    String? orderNumber,
  ) async {
    double? num_(Map<String, dynamic>? m, String key) => (m?[key] as num?)?.toDouble();
    final orderCreatedAt = order?['created_at'] as String?;
    final change = num_(order, 'bring_change_amount') ?? payment.changeAmount;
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
      cartSubtotal: num_(cartSnapshot, 'subtotal'),
      itemDiscount: num_(cartSnapshot, 'item_discount') ?? 0,
      extDiscount: num_(cartSnapshot, 'ext_discount') ?? 0,
      couponDiscount: num_(cartSnapshot, 'coupon_discount') ?? 0,
      total: num_(order, 'order_amount') ?? total,
      paymentMethod: order?['payment_method']?.toString() ?? payment.paymentMethod,
      cashAmount: num_(order, 'cash_amount') ?? payment.cashAmount,
      cardAmount: num_(order, 'card_amount') ?? payment.cardAmount,
      paidAmount: num_(order, 'paid_amount') ?? payment.paidAmount,
      changeAmount: change > 0 ? change : null,
      receiptNumber: receiptNumber,
      cashierName: widget.sellerName,
      orderNumber: orderNumber,
      // The backend sends a naive UTC datetime ("2026-12-12 11:34:06", no
      // "Z") - mark it UTC, then convert to the device's local time. An
      // offline sale has no server order yet, so it keeps DateTime.now().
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
            Expanded(child: _buildOrderPanel()),
            const SizedBox(width: 16),
            SizedBox(width: 380, child: _buildSidePanel()),
          ],
        ),
      ),
    );
  }

  // ---- left: search + the order list

  Widget _buildOrderPanel() {
    final lines = _lines;
    final showResults = _searchResults.isNotEmpty || (_searchedOnce && !_searching && _searchController.text.isNotEmpty);
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): _clearSearch},
      child: Column(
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
              child: Text('Нет связи — поиск по локальному каталогу, заказы сохраняются на кассе до синхронизации',
                  style: TextStyle(color: Colors.orange)),
            ),
          if (_errorMessage != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(_errorMessage!, style: const TextStyle(color: Colors.red, fontSize: 15)),
            ),
          const SizedBox(height: 8),
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: Card(
                    margin: EdgeInsets.zero,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildHeaderRow(),
                        const Divider(height: 1),
                        Expanded(
                          child: lines.isEmpty
                              ? Center(
                                  child: Text(
                                    'Заказ пуст — отсканируйте штрихкод или найдите товар',
                                    style: TextStyle(color: Colors.grey.shade600, fontSize: 16),
                                  ),
                                )
                              : ListView.separated(
                                  itemCount: lines.length,
                                  separatorBuilder: (_, _) => const Divider(height: 1),
                                  itemBuilder: (context, index) {
                                    final line = lines[index];
                                    return _CartLineRow(
                                      key: ValueKey(line.key),
                                      line: line,
                                      enabled: !_busy,
                                      onQuantity: (q) => _changeQuantity(line, q),
                                      onPrice: (p) => _changePrice(line, p),
                                      onPercent: (p) => _changePercent(line, p),
                                      onRemove: () => _removeLine(line),
                                      onDone: _focusSearch,
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (showResults)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    child: _buildSearchResults(),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeaderRow() {
    final style = TextStyle(fontSize: 13, color: Colors.grey.shade700, fontWeight: FontWeight.w600);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      child: Row(
        children: [
          Expanded(child: Text('Товар', style: style)),
          SizedBox(width: _CartLineRow.qtyWidth, child: Text('Кол-во', style: style, textAlign: TextAlign.center)),
          const SizedBox(width: 12),
          SizedBox(width: _CartLineRow.priceWidth, child: Text('Цена, тг', style: style)),
          const SizedBox(width: 12),
          SizedBox(width: _CartLineRow.percentWidth, child: Text('Скидка, %', style: style)),
          const SizedBox(width: 12),
          SizedBox(width: _CartLineRow.totalWidth, child: Text('Сумма', style: style, textAlign: TextAlign.right)),
          const SizedBox(width: 48),
        ],
      ),
    );
  }

  Widget _buildSearchResults() {
    return Material(
      elevation: 8,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 380),
        child: _searchResults.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(20),
                child: Text('Ничего не найдено', style: TextStyle(color: Colors.grey.shade600, fontSize: 16)),
              )
            : ListView.separated(
                shrinkWrap: true,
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
    );
  }

  // ---- right: info, totals, actions

  Widget _buildSidePanel() {
    final lines = _lines;
    final online = _isOnline;
    final shift = widget.shiftController?.status;
    final startedAt = shift?.startedAt?.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');

    Widget info(IconData icon, String label, String value, {Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 18, color: Colors.grey.shade600),
              const SizedBox(width: 8),
              SizedBox(width: 82, child: Text(label, style: TextStyle(color: Colors.grey.shade700))),
              Expanded(
                child: Text(value, style: TextStyle(fontWeight: FontWeight.w600, color: color)),
              ),
            ],
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _Clock(),
                const Divider(height: 18),
                info(Icons.person_outline, 'Продавец', widget.sellerName ?? '—'),
                info(
                  Icons.point_of_sale,
                  'Касса',
                  shift?.open == true ? (shift?.warehouseName ?? 'склад смены') : 'смена не начата',
                  color: shift?.open == true ? null : Colors.red.shade700,
                ),
                if (shift?.open == true && startedAt != null)
                  info(Icons.schedule, 'Смена с', '${two(startedAt.hour)}:${two(startedAt.minute)}'),
                info(
                  _isOnline ? Icons.cloud_done_outlined : Icons.cloud_off,
                  'Связь',
                  _isOnline ? 'онлайн' : 'офлайн — данные в очереди',
                  color: _isOnline ? Colors.green.shade700 : Colors.orange.shade800,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: !_busy ? _openQuickProducts : null,
                        icon: const Icon(Icons.bolt),
                        label: const Text('Быстрые товары'),
                      ),
                      OutlinedButton.icon(
                        onPressed: online && !_busy ? _openHeldCarts : null,
                        icon: Badge(
                          isLabelVisible: _heldCount > 0,
                          label: Text('$_heldCount'),
                          child: const Icon(Icons.pause_circle_outline),
                        ),
                        label: const Text('Отложенные'),
                      ),
                      OutlinedButton.icon(
                        onPressed: online && lines.isNotEmpty && !_busy ? _editCartDiscount : null,
                        icon: const Icon(Icons.percent),
                        label: const Text('Скидка на чек'),
                      ),
                      if (_couponCode == null)
                        OutlinedButton.icon(
                          onPressed: online && lines.isNotEmpty && !_busy ? _applyCoupon : null,
                          icon: const Icon(Icons.confirmation_number_outlined),
                          label: const Text('Купон'),
                        )
                      else
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _removeCoupon,
                          icon: const Icon(Icons.close),
                          label: Text('Убрать купон $_couponCode'),
                        ),
                    ],
                  ),
                  const Divider(height: 20),
                  // Breakdown scrolls if the window is short; ИТОГО is pinned.
                  Expanded(child: SingleChildScrollView(child: Column(children: _buildTotals(!_usingOfflineCart, lines)))),
                  const Divider(height: 16),
                  _totalRow(),
                  if (_shiftBlocksSales)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text('Смена не начата — нажмите «Начать смену»',
                          style: TextStyle(color: Colors.red.shade700, fontWeight: FontWeight.w600)),
                    ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: online && lines.isNotEmpty && !_busy ? _holdCart : null,
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                    icon: const Icon(Icons.pause),
                    label: const Text('Отложить заказ'),
                  ),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: lines.isNotEmpty && !_busy && !_shiftBlocksSales ? _checkout : null,
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 64)),
                    icon: const Icon(Icons.shopping_cart_checkout),
                    label: const Text('Оформить заказ', style: TextStyle(fontSize: 20)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _buildTotals(bool online, List<_CartLine> lines) {
    Widget row(String label, String value, {Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label, style: const TextStyle(fontSize: 15)),
              Text(value, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: color)),
            ],
          ),
        );
    Widget minus(String label, double value) => row(label, '−${formatMoney(value)}', color: Colors.red.shade700);

    final widgets = <Widget>[
      row('Позиций', '${lines.length}'),
      row('Товаров', '${lines.fold<int>(0, (s, l) => s + l.quantity)} шт.'),
    ];
    final cart = _cart;
    if (online && cart != null) {
      double v(String key) => (cart[key] as num?)?.toDouble() ?? 0;
      // Line-level discounts already lowered each line's price; show how
      // much that saved against the prices the products were added at.
      final linesDiscount =
          lines.fold<double>(0, (s, l) => s + math.max(0, (l.basePrice - l.price) * l.quantity));
      if (linesDiscount > 0.004) {
        widgets.add(row('Без скидок', formatMoney(v('subtotal') + linesDiscount)));
        widgets.add(minus('Скидка на позиции', linesDiscount));
      }
      widgets.add(row('Подытог', formatMoney(v('subtotal'))));
      if (v('tax') > 0) widgets.add(row('Налог', formatMoney(v('tax'))));
      if (v('item_discount') > 0) widgets.add(minus('Скидка на товары', v('item_discount')));
      if (v('ext_discount') > 0) widgets.add(minus('Скидка на чек', v('ext_discount')));
      if (v('coupon_discount') > 0) {
        widgets.add(minus(_couponCode == null ? 'Купон' : 'Купон $_couponCode', v('coupon_discount')));
      }
    } else if (lines.isNotEmpty) {
      final full = lines.fold<double>(0, (s, l) => s + l.basePrice * l.quantity);
      final discount = full - _total;
      if (discount > 0.004) {
        widgets.add(row('Без скидок', formatMoney(full)));
        widgets.add(minus('Скидка на позиции', discount));
      }
    }
    return widgets;
  }

  Widget _totalRow() => Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const Text('Итого', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          Text(formatMoney(_total), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
        ],
      );
}

/// Date and time in the side panel - ticks on its own so the rest of the
/// screen doesn't rebuild every second.
class _Clock extends StatefulWidget {
  const _Clock();

  @override
  State<_Clock> createState() => _ClockState();
}

class _ClockState extends State<_Clock> {
  static const _weekdays = ['понедельник', 'вторник', 'среда', 'четверг', 'пятница', 'суббота', 'воскресенье'];
  static const _months = [
    'января', 'февраля', 'марта', 'апреля', 'мая', 'июня',
    'июля', 'августа', 'сентября', 'октября', 'ноября', 'декабря',
  ];

  Timer? _timer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() => _now = DateTime.now()));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String two(int v) => v.toString().padLeft(2, '0');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${two(_now.hour)}:${two(_now.minute)}:${two(_now.second)}',
          style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()]),
        ),
        Text(
          '${_now.day} ${_months[_now.month - 1]} ${_now.year}, ${_weekdays[_now.weekday - 1]}',
          style: TextStyle(color: Colors.grey.shade700),
        ),
      ],
    );
  }
}

/// One order row: name with the barcode under it, then editable quantity,
/// unit price and discount %. Price and % are two views of the same
/// discount against the line's original price, so typing one recalculates
/// the other on the spot; the change is sent to the server on Enter or when
/// the field loses focus (whichever of the two was typed last is the one
/// sent - `price-update` or `discount-percent-update`).
class _CartLineRow extends StatefulWidget {
  const _CartLineRow({
    super.key,
    required this.line,
    required this.enabled,
    required this.onQuantity,
    required this.onPrice,
    required this.onPercent,
    required this.onRemove,
    required this.onDone,
  });

  static const double qtyWidth = 132;
  static const double priceWidth = 110;
  static const double percentWidth = 84;
  static const double totalWidth = 110;

  final _CartLine line;
  final bool enabled;
  final ValueChanged<int> onQuantity;
  final ValueChanged<double> onPrice;
  final ValueChanged<double> onPercent;
  final VoidCallback onRemove;

  /// Enter in a field: commit and hand the keyboard back to the search.
  final VoidCallback onDone;

  @override
  State<_CartLineRow> createState() => _CartLineRowState();
}

class _CartLineRowState extends State<_CartLineRow> {
  final _qty = TextEditingController();
  final _price = TextEditingController();
  final _percent = TextEditingController();
  final _qtyFocus = FocusNode();
  final _priceFocus = FocusNode();
  final _percentFocus = FocusNode();

  /// 'price' | 'percent' - which of the two the cashier typed last.
  String? _edited;

  _CartLine get _line => widget.line;
  double get _base => _line.basePrice;

  static final _numberInput = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))];

  @override
  void initState() {
    super.initState();
    _syncFromLine(force: true);
    _qtyFocus.addListener(() {
      if (!_qtyFocus.hasFocus) _commitQuantity();
    });
    _priceFocus.addListener(() {
      if (!_priceFocus.hasFocus) _commitPrice();
    });
    _percentFocus.addListener(() {
      if (!_percentFocus.hasFocus) _commitPrice();
    });
  }

  @override
  void didUpdateWidget(_CartLineRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    final a = oldWidget.line, b = widget.line;
    if (a.quantity != b.quantity || a.price != b.price || a.discountPercent != b.discountPercent) {
      _syncFromLine();
    }
  }

  @override
  void dispose() {
    for (final c in [_qty, _price, _percent]) {
      c.dispose();
    }
    for (final f in [_qtyFocus, _priceFocus, _percentFocus]) {
      f.dispose();
    }
    super.dispose();
  }

  /// Puts the line's current numbers into the fields - but never under the
  /// cashier's cursor.
  void _syncFromLine({bool force = false}) {
    if (force || !_qtyFocus.hasFocus) _qty.text = '${_line.quantity}';
    final editing = _priceFocus.hasFocus || _percentFocus.hasFocus;
    if (force || !editing) {
      _price.text = _plain(_line.price);
      _percent.text = _plain(_line.discountPercent);
      _edited = null;
    }
  }

  void _onPriceChanged(String value) {
    _edited = 'price';
    final price = _parseNum(value);
    if (price != null && _base > 0) {
      _percent.text = _plain(math.max(0, (_base - price) / _base * 100));
    }
    setState(() {});
  }

  void _onPercentChanged(String value) {
    _edited = 'percent';
    final percent = _parseNum(value);
    if (percent != null && percent >= 0 && percent <= 100) {
      _price.text = _plain(_round2(_base * (1 - percent / 100)));
    }
    setState(() {});
  }

  void _commitQuantity() {
    if (!mounted) return;
    final q = int.tryParse(_qty.text.trim());
    if (q == null || q < 1) {
      setState(() => _qty.text = '${_line.quantity}');
      return;
    }
    if (q != _line.quantity) widget.onQuantity(q);
  }

  void _commitPrice() {
    if (!mounted) return;
    final edited = _edited;
    if (edited == null) return;
    _edited = null;
    if (edited == 'price') {
      final price = _parseNum(_price.text);
      if (price == null || price < 0) return _revertPrice();
      if ((price - _line.price).abs() > 0.004) widget.onPrice(_round2(price));
    } else {
      final percent = _parseNum(_percent.text);
      if (percent == null || percent < 0 || percent > 100) return _revertPrice();
      if ((percent - _line.discountPercent).abs() > 0.004) widget.onPercent(percent);
    }
  }

  void _revertPrice() {
    setState(() {
      _price.text = _plain(_line.price);
      _percent.text = _plain(_line.discountPercent);
    });
  }

  void _submit(VoidCallback commit) {
    commit();
    widget.onDone();
  }

  /// Live line total while a field is being typed in.
  double get _previewTotal {
    final q = int.tryParse(_qty.text.trim()) ?? _line.quantity;
    final p = _parseNum(_price.text) ?? _line.price;
    return q * p;
  }

  InputDecoration _fieldDecoration({String? suffix}) => InputDecoration(
        isDense: true,
        suffixText: suffix,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        border: const OutlineInputBorder(),
      );

  @override
  Widget build(BuildContext context) {
    final line = _line;
    final enabled = widget.enabled;
    final discounted = line.basePrice - line.price > 0.004;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.variant == null ? line.name : '${line.name} (${line.variant})',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Icon(Icons.qr_code_2, size: 14, color: Colors.grey.shade600),
                    const SizedBox(width: 4),
                    Text(
                      (line.code == null || line.code!.isEmpty) ? 'без штрихкода' : line.code!,
                      style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
                    ),
                    if (discounted) ...[
                      const SizedBox(width: 12),
                      Text(
                        formatMoney(line.basePrice),
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.grey.shade500,
                          decoration: TextDecoration.lineThrough,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          SizedBox(
            width: _CartLineRow.qtyWidth,
            child: Row(
              children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Меньше',
                  onPressed: enabled && line.quantity > 1 ? () => widget.onQuantity(line.quantity - 1) : null,
                  icon: const Icon(Icons.remove),
                ),
                Expanded(
                  child: TextField(
                    key: const ValueKey('qty'),
                    controller: _qty,
                    focusNode: _qtyFocus,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: _fieldDecoration(),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _submit(_commitQuantity),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Больше',
                  onPressed: enabled ? () => widget.onQuantity(line.quantity + 1) : null,
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: _CartLineRow.priceWidth,
            child: TextField(
              key: const ValueKey('price'),
              controller: _price,
              focusNode: _priceFocus,
              style: const TextStyle(fontSize: 16),
              inputFormatters: _numberInput,
              decoration: _fieldDecoration(),
              onChanged: _onPriceChanged,
              onSubmitted: (_) => _submit(_commitPrice),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: _CartLineRow.percentWidth,
            child: TextField(
              key: const ValueKey('percent'),
              controller: _percent,
              focusNode: _percentFocus,
              style: const TextStyle(fontSize: 16),
              inputFormatters: _numberInput,
              decoration: _fieldDecoration(suffix: '%'),
              onChanged: _onPercentChanged,
              onSubmitted: (_) => _submit(_commitPrice),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: _CartLineRow.totalWidth,
            child: Text(
              formatMoney(_previewTotal),
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
          IconButton(
            tooltip: 'Убрать',
            onPressed: enabled ? widget.onRemove : null,
            icon: Icon(Icons.delete_outline, color: Colors.red.shade400),
          ),
        ],
      ),
    );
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
