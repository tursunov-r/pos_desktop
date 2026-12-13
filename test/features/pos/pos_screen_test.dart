import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_desktop/core/auth/credential_store.dart';
import 'package:pos_desktop/core/connectivity/connectivity_service.dart';
import 'package:pos_desktop/core/format/money.dart';
import 'package:pos_desktop/core/db/app_database.dart';
import 'package:pos_desktop/core/db/local_store.dart';
import 'package:drift/native.dart';
import 'package:pos_desktop/core/network/api_client.dart';
import 'package:pos_desktop/core/printer/printer_backend.dart';
import 'package:pos_desktop/features/pos/pos_repository.dart';
import 'package:pos_desktop/features/pos/pos_screen.dart';
import 'package:pos_desktop/features/receipt/receipt_printer_service.dart';
import 'package:pos_desktop/features/shift/shift_bar.dart';
import 'package:pos_desktop/features/shift/shift_repository.dart';

/// Fake implementation of [ConnectivitySource] for tests — avoids touching
/// the real connectivity_plus platform channel. Mirrors the pattern used in
/// test/core/connectivity/connectivity_service_test.dart.
class FakeConnectivitySource implements ConnectivitySource {
  FakeConnectivitySource(this._initial);

  List<ConnectivityResult> _initial;
  final _controller = StreamController<List<ConnectivityResult>>.broadcast();

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async => _initial;

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged => _controller.stream;

  void emit(List<ConnectivityResult> result) {
    _initial = result;
    _controller.add(result);
  }
}

/// Minimal in-memory [SecureStorageLike] — only needed to satisfy
/// [CredentialStore]'s constructor; the fake repository below never reaches
/// the network, so nothing is ever read from or written to it.
class FakeSecureStorage implements SecureStorageLike {
  final Map<String, String> _data = {};

  @override
  Future<void> write({required String key, required String? value}) async {
    if (value == null) {
      _data.remove(key);
    } else {
      _data[key] = value;
    }
  }

  @override
  Future<String?> read({required String key}) async => _data[key];

  @override
  Future<void> delete({required String key}) async => _data.remove(key);

  @override
  Future<void> deleteAll() async => _data.clear();
}

/// Minimal fake — no test here configures a printer, so printReceipt()
/// always short-circuits to "nothing configured" without ever reaching
/// this backend; it only exists to satisfy PosScreen's constructor.
class FakePrinterBackend implements PrinterBackend {
  @override
  List<Printer> listPrinters() => const [];

  @override
  Future<bool> printRaw(String printerName, Uint8List data, {String docName = 'Receipt'}) async => true;
}

ReceiptPrinterService _fakeReceiptPrinterService() => ReceiptPrinterService(
      apiClient: ApiClient(
        dio: Dio(),
        credentialStore: CredentialStore(secureStorage: FakeSecureStorage(), iterations: 1, memoryPowerOf2: 8),
      ),
      secureStorage: FakeSecureStorage(),
      printerBackend: FakePrinterBackend(),
    );

/// Hand-written fake repository (no mocking library in this repo). Keeps a
/// server-shaped cart (`id`/`product_id`/`product_name`/`price`/`quantity`)
/// and records every call the screen makes.
class FakePosRepository extends PosRepository {
  FakePosRepository({this.products = const [_testProduct]})
      : super(
          apiClient: ApiClient(
            dio: Dio(),
            credentialStore: CredentialStore(
              secureStorage: FakeSecureStorage(),
              iterations: 1,
              memoryPowerOf2: 8,
            ),
          ),
        );

  final List<PosProduct> products;

  int searchProductCallCount = 0;
  int addToCartCallCount = 0;
  int updateQuantityCallCount = 0;
  int placeOrderCallCount = 0;
  int placeOrderOfflineCallCount = 0;
  int holdCallCount = 0;
  Map<String, dynamic>? lastOfflineCart;
  String? lastPaymentMethod;
  double? lastCashAmount;
  double? lastPaidAmount;
  double? lastChangeAmount;
  final List<Map<String, dynamic>> _items = [];
  double _extDiscount = 0;
  String _extDiscountType = 'flat';
  String? _couponCode;
  String? lastExtDiscountType;

  double _subtotal() => _items.fold(0.0, (s, i) => s + (i['price'] as double) * (i['quantity'] as int));

  double _ext() => _extDiscountType == 'percent' ? _subtotal() * _extDiscount / 100 : _extDiscount;

  double _coupon() => _couponCode == null ? 0 : 5;

  Map<String, dynamic> _cart() => {
        'items': [
          for (final i in _items)
            {
              ...i,
              'discount_percent': ((i['original_price'] as double) - (i['price'] as double)) /
                  (i['original_price'] as double) *
                  100,
            },
        ],
        'subtotal': _subtotal(),
        'tax': 0,
        'item_discount': 0,
        'ext_discount': _ext(),
        'ext_discount_type': _extDiscountType,
        'coupon_code': _couponCode,
        'coupon_discount': _coupon(),
        'total': _total(),
      };

  double _total() => _subtotal() - _ext() - _coupon();

  @override
  Future<Map<String, dynamic>> updateCartDiscount(double amount, {required String type}) async {
    _extDiscount = amount;
    _extDiscountType = type;
    lastExtDiscountType = type;
    return _cart();
  }

  @override
  Future<Map<String, dynamic>> applyCoupon(String code) async {
    _couponCode = code;
    return _cart();
  }

  @override
  Future<Map<String, dynamic>> removeCoupon() async {
    _couponCode = null;
    return _cart();
  }

  @override
  Future<List<PosProduct>> searchProduct(String query, {int page = 1, int limit = 20}) async {
    searchProductCallCount++;
    final q = query.toLowerCase();
    return products.where((p) => p.code.contains(q) || p.name.toLowerCase().contains(q)).toList();
  }

  @override
  Future<Map<String, dynamic>> getCart() async => _cart();

  @override
  Future<Map<String, dynamic>> addToCart({required int productId, String? variant, int quantity = 1}) async {
    addToCartCallCount++;
    final product = products.firstWhere((p) => p.id == productId);
    _items.add({
      'id': 100 + _items.length,
      'product_id': productId,
      'product_name': product.name,
      'price': product.unitPrice,
      'original_price': product.unitPrice,
      'product_code': product.code,
      'quantity': quantity,
      'variant': variant,
    });
    return _cart();
  }

  @override
  Future<Map<String, dynamic>> updateQuantity(int itemId, int quantity) async {
    updateQuantityCallCount++;
    _items.firstWhere((i) => i['id'] == itemId)['quantity'] = quantity;
    return _cart();
  }

  double? lastPrice;
  double? lastPercent;
  final List<PosProduct> quick = [];

  @override
  Future<Map<String, dynamic>> updatePrice(int itemId, double price) async {
    lastPrice = price;
    _items.firstWhere((i) => i['id'] == itemId)['price'] = price;
    return _cart();
  }

  @override
  Future<Map<String, dynamic>> updateDiscountPercent(int itemId, double percent) async {
    lastPercent = percent;
    final item = _items.firstWhere((i) => i['id'] == itemId);
    item['price'] = ((item['original_price'] as double) * (1 - percent / 100) * 100).roundToDouble() / 100;
    return _cart();
  }

  @override
  Future<List<PosProduct>> quickProducts() async => List.of(quick);

  @override
  Future<List<PosProduct>> addQuickProduct(int productId) async {
    quick.add(products.firstWhere((p) => p.id == productId));
    return List.of(quick);
  }

  @override
  Future<List<PosProduct>> removeQuickProduct(int productId) async {
    quick.removeWhere((p) => p.id == productId);
    return List.of(quick);
  }

  @override
  Future<Map<String, dynamic>> removeItem(int itemId) async {
    _items.removeWhere((i) => i['id'] == itemId);
    return _cart();
  }

  @override
  Future<void> holdCart() async {
    holdCallCount++;
    _items.clear();
  }

  @override
  Future<List<Map<String, dynamic>>> heldCarts() async => [];

  @override
  Future<List<PosProduct>> searchProductOffline(String query) async =>
      products.where((p) => p.code == query || p.name.toLowerCase().contains(query.toLowerCase())).toList();

  @override
  Future<Map<String, dynamic>> placeOrder({
    String paymentMethod = 'cash_on_delivery',
    double? paidAmount,
    double changeAmount = 0,
    double? cashAmount,
  }) async {
    placeOrderCallCount++;
    lastPaymentMethod = paymentMethod;
    lastPaidAmount = paidAmount;
    lastChangeAmount = changeAmount;
    lastCashAmount = cashAmount;
    _items.clear();
    return {
      'order': {'id': 42},
    };
  }

  @override
  Future<String> placeOrderOffline(
    Map<String, dynamic> cart, {
    double? paidAmount,
    int? adminId,
    String paymentMethod = 'cash_on_delivery',
    double? cashAmount,
    double? cardAmount,
    double changeAmount = 0,
  }) async {
    placeOrderOfflineCallCount++;
    lastPaymentMethod = paymentMethod;
    lastCashAmount = cashAmount;
    lastOfflineCart = cart;
    lastPaidAmount = paidAmount;
    lastChangeAmount = changeAmount;
    return 'action-$placeOrderOfflineCallCount';
  }
}

const _testProduct = PosProduct(
  id: 1,
  name: 'Test product',
  code: '999999',
  thumbnail: null,
  unitPrice: 10,
  currentStock: 5,
  tax: 0,
  taxModel: 'flat',
  variation: null,
);

class FakeShiftRepository extends ShiftRepository {
  FakeShiftRepository({required this.open})
      : super(
          apiClient: ApiClient(
            dio: Dio(),
            credentialStore: CredentialStore(secureStorage: FakeSecureStorage(), iterations: 1, memoryPowerOf2: 8),
          ),
        );

  bool open;

  @override
  Future<ShiftStatus> status() async => ShiftStatus(open: open);

  @override
  Future<ShiftPayout> payoutPreview() async =>
      const ShiftPayout(wageAmount: 0, commissionAmount: 0, totalAmount: 0, applicablePercent: 0);
}

Future<void> _pumpPos(
  WidgetTester tester,
  FakePosRepository repository,
  ConnectivityService connectivity, {
  ShiftController? shiftController,
  String? sellerName,
  LocalStore? store,
  int? adminId,
  Future<int?> Function(String clientActionId)? fetchOrderNumber,
}) async {
  await tester.binding.setSurfaceSize(const Size(1400, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: PosScreen(
        repository: repository,
        connectivityService: connectivity,
        receiptPrinterService: _fakeReceiptPrinterService(),
        shiftController: shiftController,
        sellerName: sellerName,
        store: store,
        adminId: adminId,
        fetchOrderNumber: fetchOrderNumber,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// A barcode scanner types the code into the focused search field and
/// presses Enter.
Future<void> _scan(WidgetTester tester, String code) async {
  await tester.enterText(find.byType(TextField).first, code);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

ConnectivityService _online() =>
    ConnectivityService(connectivitySource: FakeConnectivitySource([ConnectivityResult.wifi]));

Future<void> _openPayment(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(FilledButton, 'Оформить заказ'));
  await tester.pumpAndSettle();
}

Finder _confirmButton() =>
    find.descendant(of: find.byType(AlertDialog), matching: find.widgetWithText(FilledButton, 'Оформить заказ'));

Finder _rowField(String key) => find.byKey(ValueKey(key));

void main() {
  testWidgets('offline order is kept in the local database and is still there after a restart',
      (WidgetTester tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final store = LocalStore(db);
    ConnectivityService offline() =>
        ConnectivityService(connectivitySource: FakeConnectivitySource([ConnectivityResult.none]));

    await tester.runAsync(() async {
      await _pumpPos(tester, FakePosRepository(), offline(), store: store, adminId: 7);
      await _scan(tester, '999999');
      await _scan(tester, '999999');
      await Future<void>.delayed(const Duration(milliseconds: 100)); // persisted
    });
    expect(find.text('Test product'), findsOneWidget);

    // "Restart": a brand-new screen + repository, same local database.
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await _pumpPos(tester, FakePosRepository(), offline(), store: store, adminId: 7);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    expect(find.text('Test product'), findsOneWidget);
    expect(tester.widget<TextField>(_rowField('qty')).controller!.text, '2');

    final saved = await tester.runAsync(() => store.readMap('pos.offline_cart.7'));
    expect((saved!['items'] as List).single['quantity'], 2);
  });

  testWidgets('order row: name + barcode, editable qty; price and % recalculate each other live',
      (WidgetTester tester) async {
    final repository = FakePosRepository(products: const [
      PosProduct(
        id: 1,
        name: 'Test product',
        code: '999999',
        thumbnail: null,
        unitPrice: 200,
        currentStock: 5,
        tax: 0,
        taxModel: 'flat',
        variation: null,
      ),
    ]);
    await _pumpPos(tester, repository, _online(), sellerName: 'Анна');
    await _scan(tester, '999999');

    expect(find.text('Test product'), findsOneWidget);
    expect(find.text('999999'), findsOneWidget); // barcode under the name
    expect(find.text('Анна'), findsOneWidget); // seller in the side panel

    // Typing a price recalculates the % right away (before any server call).
    await tester.enterText(_rowField('price'), '150');
    await tester.pump();
    expect(tester.widget<TextField>(_rowField('percent')).controller!.text, '25');
    expect(repository.lastPrice, isNull);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text(formatMoney(150)), findsWidgets);
    expect(repository.lastPrice, isNull); // local order: no server round-trip

    // Typing a % recalculates the price from the ORIGINAL price (200), not 150.
    await tester.enterText(_rowField('percent'), '10');
    await tester.pump();
    expect(tester.widget<TextField>(_rowField('price')).controller!.text, '180');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text(formatMoney(180)), findsWidgets); // line total + Итого

    // Quantity is a field too.
    await tester.enterText(_rowField('qty'), '3');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text(formatMoney(540)), findsWidgets);
  });

  testWidgets('quick products: add to the list via search, tap to put into the order',
      (WidgetTester tester) async {
    final repository = FakePosRepository();
    await _pumpPos(tester, repository, _online());

    await tester.tap(find.widgetWithText(OutlinedButton, 'Быстрые товары'));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    await tester.enterText(find.descendant(of: dialog, matching: find.byType(TextField)), 'test');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: dialog, matching: find.byIcon(Icons.add)));
    await tester.pumpAndSettle();
    expect(repository.quick, hasLength(1));

    await tester.tap(find.descendant(of: dialog, matching: find.byIcon(Icons.close)).first, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(repository.quick, isEmpty);
    await tester.enterText(find.descendant(of: dialog, matching: find.byType(TextField)), 'test');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: dialog, matching: find.byIcon(Icons.add)));
    await tester.pumpAndSettle();
    await tester.enterText(find.descendant(of: dialog, matching: find.byType(TextField)), '');
    await tester.pumpAndSettle();

    await tester.tap(find.descendant(of: dialog, matching: find.text('Test product')));
    await tester.pumpAndSettle();
    expect(repository.addToCartCallCount, 0); // into the local order, instantly
    expect(find.textContaining('Добавлено в заказ'), findsOneWidget);
  });

  testWidgets('whole-receipt discount and coupon show up as separate total rows', (WidgetTester tester) async {
    final repository = FakePosRepository();
    await _pumpPos(tester, repository, _online());
    await _scan(tester, '999999');
    await _scan(tester, '999999'); // subtotal 20

    await tester.tap(find.text('Скидка на чек'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Процент, %'));
    await tester.pumpAndSettle();
    await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), '10');
    await tester.tap(find.widgetWithText(FilledButton, 'Применить'));
    await tester.pumpAndSettle();

    expect(repository.lastExtDiscountType, 'percent');
    expect(find.text('Подытог'), findsOneWidget);
    expect(find.text('Скидка на чек'), findsNWidgets(2)); // button + total row

    await tester.tap(find.text('Купон'));
    await tester.pumpAndSettle();
    await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), 'SALE5');
    await tester.tap(find.widgetWithText(FilledButton, 'Применить'));
    await tester.pumpAndSettle();

    expect(find.text('Купон SALE5'), findsOneWidget);
    expect(find.text('Убрать купон SALE5'), findsOneWidget);
    expect(find.text(formatMoney(13)), findsOneWidget); // 20 - 2 - 5
  });

  testWidgets('scanning an exact barcode searches once, adds the product and clears the search field',
      (WidgetTester tester) async {
    final repository = FakePosRepository();
    await _pumpPos(tester, repository, _online());

    await _scan(tester, '999999');

    // Found in the local catalog: no waiting for the server at all.
    expect(repository.searchProductCallCount, 0);
    expect(repository.addToCartCallCount, 0);
    expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, isEmpty);
    expect(find.text('Test product'), findsOneWidget); // in the order list
  });

  testWidgets('adding the same product again bumps its quantity instead of a second line',
      (WidgetTester tester) async {
    final repository = FakePosRepository();
    await _pumpPos(tester, repository, _online());

    await _scan(tester, '999999');
    await _scan(tester, '999999');

    expect(repository.addToCartCallCount, 0);
    expect(repository.updateQuantityCallCount, 0);
    expect(find.text('Test product'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('typing searches live, and Enter on an exact name adds it', (WidgetTester tester) async {
    final repository = FakePosRepository();
    await _pumpPos(tester, repository, _online());

    await tester.enterText(find.byType(TextField).first, 'test');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(repository.searchProductCallCount, 1);
    expect(find.byType(ListTile), findsOneWidget); // search result shown, not auto-added
    expect(repository.addToCartCallCount, 0);

    await tester.enterText(find.byType(TextField).first, 'Test product');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, isEmpty);
    expect(tester.widget<TextField>(_rowField('qty')).controller!.text, '1'); // in the order
  });

  testWidgets('cash payment needs the received amount, then sends paid amount and change',
      (WidgetTester tester) async {
    final repository = FakePosRepository();
    await _pumpPos(tester, repository, _online());
    await _scan(tester, '999999');

    await _openPayment(tester);
    await tester.tap(find.text('Наличные'));
    await tester.pumpAndSettle();

    // Nothing received yet - checkout can't continue.
    expect(tester.widget<FilledButton>(_confirmButton()).onPressed, isNull);

    await tester.tap(find.text('500'));
    await tester.pumpAndSettle();
    expect(find.textContaining('490'), findsOneWidget); // change shown

    await tester.tap(_confirmButton());
    await tester.pumpAndSettle();

    // Saved on the terminal and sent in the background - no waiting.
    expect(repository.placeOrderOfflineCallCount, 1);
    expect(repository.lastPaymentMethod, 'cash_on_delivery');
    expect(repository.lastPaidAmount, 500.0);
    expect(repository.lastChangeAmount, 490.0);
  });

  testWidgets('"Без сдачи" fills in the exact order total', (WidgetTester tester) async {
    final repository = FakePosRepository();
    await _pumpPos(tester, repository, _online());
    await _scan(tester, '999999');

    await _openPayment(tester);
    await tester.tap(find.text('Наличные'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Без сдачи'));
    await tester.pumpAndSettle();
    await tester.tap(_confirmButton());
    await tester.pumpAndSettle();

    expect(repository.lastPaidAmount, 10.0);
    expect(repository.lastChangeAmount, 0.0);
  });

  testWidgets('mixed payment splits a partial cash amount to card', (WidgetTester tester) async {
    final repository = FakePosRepository();
    await _pumpPos(tester, repository, _online());
    await _scan(tester, '999999');

    await _openPayment(tester);
    await tester.tap(find.text('Смешанная'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Наличными получено'), '4');
    await tester.pumpAndSettle();
    expect(find.textContaining('6'), findsWidgets);

    await tester.tap(_confirmButton());
    await tester.pumpAndSettle();

    expect(repository.lastPaymentMethod, 'mixed');
    expect(repository.lastCashAmount, 4.0);
    expect(repository.lastPaidAmount, 4.0);
    expect(repository.lastChangeAmount, 0.0);
  });

  testWidgets('"Отложить" parks the current order', (WidgetTester tester) async {
    final repository = FakePosRepository();
    await _pumpPos(tester, repository, _online());
    await _scan(tester, '999999');

    await tester.tap(find.widgetWithText(OutlinedButton, 'Отложить заказ'));
    await tester.pumpAndSettle();

    expect(repository.holdCallCount, 1);
    expect(find.textContaining('Заказ пуст'), findsOneWidget);
  });

  testWidgets('when connectivity drops mid-session, checkout queues the sale offline (cash)',
      (WidgetTester tester) async {
    final repository = FakePosRepository();
    final connectivitySource = FakeConnectivitySource([ConnectivityResult.wifi]);
    await _pumpPos(tester, repository, ConnectivityService(connectivitySource: connectivitySource));
    await _scan(tester, '999999');

    connectivitySource.emit([ConnectivityResult.none]);

    await _openPayment(tester);
    // Every method stays available offline (the card terminal works on its own).
    expect(tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Картой')).onPressed, isNotNull);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Наличные'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Без сдачи'));
    await tester.pumpAndSettle();
    await tester.tap(_confirmButton());
    await tester.pumpAndSettle();

    expect(repository.placeOrderCallCount, 0);
    expect(repository.placeOrderOfflineCallCount, 1);
    // Normalized to the offline cart shape the sync engine expects.
    final items = repository.lastOfflineCart!['items'] as List;
    expect(items.single, {
      'product_id': 1,
      'name': 'Test product',
      'variant': null,
      'quantity': 1,
      'unit_price': 10.0,
    });
  });

  testWidgets('checkout is blocked until a shift is open', (WidgetTester tester) async {
    final repository = FakePosRepository();
    final shiftRepository = FakeShiftRepository(open: false);
    final shiftController = ShiftController(repository: shiftRepository);
    await shiftController.refresh();
    await _pumpPos(tester, repository, _online(), shiftController: shiftController);
    await _scan(tester, '999999');

    FilledButton checkoutButton() => tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Оформить заказ'));
    expect(checkoutButton().onPressed, isNull);
    expect(find.textContaining('Смена не начата'), findsOneWidget);

    shiftRepository.open = true;
    await shiftController.refresh();
    await tester.pumpAndSettle();
    expect(checkoutButton().onPressed, isNotNull);
  });

  testWidgets('offline: card and mixed payments are queued too, with their split', (WidgetTester tester) async {
    final repository = FakePosRepository();
    await _pumpPos(
      tester,
      repository,
      ConnectivityService(connectivitySource: FakeConnectivitySource([ConnectivityResult.none])),
    );
    await _scan(tester, '999999');
    await _scan(tester, '999999'); // 20 тг

    await _openPayment(tester);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Смешанная'));
    await tester.pumpAndSettle();
    // On-screen keypad: clear, then type 5.
    await tester.tap(find.byKey(const ValueKey('keypad-C')));
    await tester.tap(find.byKey(const ValueKey('keypad-5')));
    await tester.pumpAndSettle();
    await tester.tap(_confirmButton());
    await tester.pumpAndSettle();

    expect(repository.placeOrderCallCount, 0);
    expect(repository.placeOrderOfflineCallCount, 1);
    expect(repository.lastPaymentMethod, 'mixed');
    expect(repository.lastCashAmount, 5);
  });

  testWidgets('cash: amount can be typed on the on-screen keypad, change is calculated', (WidgetTester tester) async {
    final repository = FakePosRepository();
    await _pumpPos(tester, repository, _online());
    await _scan(tester, '999999'); // 10 тг

    await _openPayment(tester);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Наличные'));
    await tester.pumpAndSettle();
    for (final k in ['1', '5', '.', '5', '⌫', '⌫']) {
      await tester.tap(find.byKey(ValueKey('keypad-$k')));
    }
    await tester.pumpAndSettle();
    expect(find.text(formatMoney(5)), findsOneWidget); // 15 - 10

    await tester.tap(_confirmButton());
    await tester.pumpAndSettle();
    expect(repository.lastPaidAmount, 15);
    expect(repository.lastChangeAmount, 5);
  });

  testWidgets('typing anywhere on the POS screen goes into the search box', (WidgetTester tester) async {
    final repository = FakePosRepository();
    await _pumpPos(tester, repository, _online());
    FocusManager.instance.primaryFocus?.unfocus(); // e.g. after clicking a button
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.digit9);
    await tester.pump();

    final search = tester.widget<TextField>(find.byType(TextField).first);
    // The first key lands in search and moves focus there...
    expect(search.controller!.text, '9');
    expect(search.focusNode!.hasFocus, isTrue);
    // ...the rest is ordinary typing into the focused field.
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(text: '9999', selection: TextSelection.collapsed(offset: 4)),
    );
    await tester.pump();
    expect(search.controller!.text, '9999');
    await tester.pump(const Duration(milliseconds: 400)); // search debounce
    await tester.pumpAndSettle();
    expect(repository.searchProductCallCount, greaterThan(0));
  });

  testWidgets('typing in a row field (qty) stays there, not in search', (WidgetTester tester) async {
    await _pumpPos(tester, FakePosRepository(), _online());
    await _scan(tester, '999999');
    await tester.tap(_rowField('qty'));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.digit5);
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, isEmpty);
  });

  testWidgets('mixed payment: the cash amount starts empty', (WidgetTester tester) async {
    await _pumpPos(tester, FakePosRepository(), _online());
    await _scan(tester, '999999');
    await _openPayment(tester);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Смешанная'));
    await tester.pumpAndSettle();
    final amount = tester.widgetList<TextField>(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)));
    expect(amount.single.controller!.text, isEmpty);
  });

  testWidgets('online sale: queued instantly, the server order number is fetched in the background',
      (WidgetTester tester) async {
    final repository = FakePosRepository();
    final asked = <String>[];
    await _pumpPos(tester, repository, _online(), fetchOrderNumber: (id) async {
      asked.add(id);
      return 4567;
    });
    await _scan(tester, '999999');
    await _openPayment(tester);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Картой'));
    await tester.pumpAndSettle();
    await tester.tap(_confirmButton());
    await tester.pumpAndSettle();

    expect(repository.placeOrderCallCount, 0);
    expect(repository.placeOrderOfflineCallCount, 1);
    expect(repository.lastPaymentMethod, 'card_terminal');
    expect(asked, ['action-1']);
    expect(find.textContaining(RegExp(r'^Чек №\d+ оформлен')), findsOneWidget); // no "офлайн"
    expect(find.text('Test product'), findsNothing); // order cleared
  });
}
