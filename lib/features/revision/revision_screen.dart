import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/barcode/barcode_wedge_listener.dart';
import '../../core/connectivity/connectivity_service.dart';
import 'revision_repository.dart';

/// The stock-revision screen: search/scan a product to add it to the
/// revision, or work through the "not included" list — products at this
/// warehouse with no item in the revision yet — confirming each with either
/// its system quantity ("Добавить") or zero ("Обнулить"). Mirrors
/// `RevisionForm.vue`'s behavior (Task 17, online). Offline (Task 18): search
/// reads the local `WarehouseStockCache` and a count is queued via
/// `RevisionRepository.addCountOffline` instead. The "not included" list and
/// the "already counted on server" resume-on-open feature are inherently
/// online-only (both need a live server round-trip), so they're unavailable
/// while offline.
class RevisionScreen extends StatefulWidget {
  const RevisionScreen({
    super.key,
    required this.repository,
    required this.warehouseId,
    required this.revisionId,
    required this.connectivityService,
  });

  final RevisionRepository repository;
  final int warehouseId;
  final int revisionId;
  final ConnectivityService connectivityService;

  @override
  State<RevisionScreen> createState() => _RevisionScreenState();
}

class _RevisionScreenState extends State<RevisionScreen> {
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  late final BarcodeWedgeListener _wedgeListener;

  List<RevisionSearchProduct> _searchResults = [];
  final Map<int, int> _searchResultCountedQty = {};
  List<NotIncludedProduct> _notIncluded = [];
  final Map<String, int> _notIncludedCountedQty = {};

  /// `fromServer: true` for items the revision already had on open (loaded
  /// via [RevisionRepository.getRevision]); `false` for items added during
  /// this session. Kept distinct only to label the two in the UI — both
  /// mean "already in the revision" for dedup-awareness purposes.
  final List<({RevisionItem item, bool fromServer})> _addedItems = [];

  bool _showNotIncluded = false;
  bool _notIncludedLoaded = false;
  bool _isLoading = false;
  bool _isOnline = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _wedgeListener = BarcodeWedgeListener(onCode: _onScannedCode);
    _init();
  }

  Future<void> _init() async {
    final isOnline = await _refreshIsOnline();
    // Resuming already-counted items requires a live server round-trip
    // (RevisionRepository.getRevision) — skip it while offline rather than
    // attempting a call that can only fail.
    if (isOnline) await _loadExistingItems();
  }

  /// Re-checks connectivity fresh (never trusts the cached [_isOnline] from
  /// a previous check) and updates [_isOnline] to match, so every
  /// online/offline branch decision — search, add-count — acts on the
  /// device's current state, not whatever it was at screen init. Mirrors
  /// `PosScreen._refreshIsOnline`.
  Future<bool> _refreshIsOnline() async {
    final isOnline = await widget.connectivityService.isOnlineNow();
    if (!mounted) return isOnline;
    setState(() {
      _isOnline = isOnline;
      if (!isOnline) _showNotIncluded = false;
    });
    return isOnline;
  }

  Future<void> _loadExistingItems() async {
    setState(() => _isLoading = true);
    try {
      final items = await widget.repository.getRevision(
        warehouseId: widget.warehouseId,
        revisionId: widget.revisionId,
      );
      if (!mounted) return;
      setState(() {
        _addedItems.addAll(items.map((item) => (item: item, fromServer: true)));
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Не удалось загрузить ревизию');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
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
      final isOnline = await _refreshIsOnline();
      final results = isOnline
          ? await widget.repository.searchProducts(
              warehouseId: widget.warehouseId,
              query: query,
            )
          : await widget.repository.searchProductsOffline(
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

  /// Default counted quantity for a search result: the real current stock
  /// at this warehouse for its (first) variant, falling back to `1` only
  /// when the backend has no stock figure for it — mirrors
  /// `RevisionForm.vue`'s `addProduct`. Can be overridden before adding via
  /// the inline field in `_buildItemsTab`.
  int _defaultSearchResultQty(RevisionSearchProduct product) {
    final defaultVariant = product.variantTypes.isNotEmpty ? product.variantTypes.first : '';
    return product.stockByVariant[defaultVariant] ?? 1;
  }

  Future<void> _addSearchResult(RevisionSearchProduct product) async {
    setState(() => _isLoading = true);
    try {
      final defaultVariant = product.variantTypes.isNotEmpty ? product.variantTypes.first : null;
      final countedQty = _searchResultCountedQty[product.id] ?? _defaultSearchResultQty(product);
      final isOnline = await _refreshIsOnline();
      final item = isOnline
          ? await widget.repository.addItem(
              warehouseId: widget.warehouseId,
              revisionId: widget.revisionId,
              productId: product.id,
              countedQty: countedQty,
              variant: defaultVariant,
            )
          : await _addCountOfflineAndBuildItem(
              product: product,
              variant: defaultVariant,
              countedQty: countedQty,
            );
      if (!mounted) return;
      setState(() {
        _addedItems.add((item: item, fromServer: false));
        _searchResults = [];
        _searchResultCountedQty.clear();
        _searchController.clear();
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Не удалось добавить позицию');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Queues the count via [RevisionRepository.addCountOffline] and builds a
  /// local [RevisionItem] to show in the "already counted" panel — the
  /// offline path has no server response to build one from, and `id: 0`
  /// marks it as not yet assigned a real server id (it only gets one once a
  /// future sync engine submits the queued `OutboxRevisionItem`).
  Future<RevisionItem> _addCountOfflineAndBuildItem({
    required RevisionSearchProduct product,
    required String? variant,
    required int countedQty,
  }) async {
    await widget.repository.addCountOffline(
      warehouseId: widget.warehouseId,
      revisionId: widget.revisionId,
      productId: product.id,
      variant: variant,
      countedQty: countedQty,
    );
    return RevisionItem(
      id: 0,
      productName: product.name,
      productCode: product.code,
      variant: variant,
      systemQtySnapshot: product.currentStock,
      countedQty: countedQty,
    );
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
        _addedItems.add((item: item, fromServer: false));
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
        _addedItems.add((item: item, fromServer: false));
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
                        // Needs a live server round-trip — unavailable offline.
                        onSelected: _isOnline ? (_) => _openNotIncludedTab() : null,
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
                  const Text('Учтено в ревизии', style: TextStyle(fontWeight: FontWeight.bold)),
                  Expanded(
                    child: ListView.builder(
                      itemCount: _addedItems.length,
                      itemBuilder: (context, index) {
                        final entry = _addedItems[index];
                        final item = entry.item;
                        return ListTile(
                          title: Text(item.productName),
                          subtitle: Text(
                            entry.fromServer
                                ? '${item.variant ?? item.productCode} · ранее'
                                : '${item.variant ?? item.productCode} · сейчас',
                          ),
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
              final qty = _searchResultCountedQty[product.id] ?? _defaultSearchResultQty(product);
              return ListTile(
                title: Text(product.name),
                subtitle: Text('${product.code} · на складе: ${product.currentStock}'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 72,
                      child: TextFormField(
                        key: ValueKey('search-result-qty-${product.id}'),
                        initialValue: '$qty',
                        decoration: const InputDecoration(labelText: 'Фактически'),
                        keyboardType: TextInputType.number,
                        onChanged: (value) {
                          final parsed = int.tryParse(value);
                          if (parsed != null) _searchResultCountedQty[product.id] = parsed;
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () => _addSearchResult(product),
                      child: const Text('Добавить'),
                    ),
                  ],
                ),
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
