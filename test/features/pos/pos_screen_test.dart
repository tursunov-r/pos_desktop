import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_desktop/core/auth/credential_store.dart';
import 'package:pos_desktop/core/connectivity/connectivity_service.dart';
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

  Map<String, dynamic> _cart() => {
        'items': [for (final i in _items) Map<String, dynamic>.from(i)],
        'subtotal': _total(),
        'tax': 0,
        'item_discount': 0,
        'ext_discount': 0,
        'coupon_discount': 0,
        'total': _total(),
      };

  double _total() => _items.fold(0.0, (s, i) => s + (i['price'] as double) * (i['quantity'] as int));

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
  Future<List<PosProduct>> searchProductOffline(String query) async => [];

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
  Future<void> placeOrderOffline(Map<String, dynamic> cart, {double? paidAmount}) async {
    placeOrderOfflineCallCount++;
    lastOfflineCart = cart;
    lastPaidAmount = paidAmount;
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

void main() {
  testWidgets('scanning an exact barcode searches once, adds the product and clears the search field',
      (WidgetTester tester) async {
    final repository = FakePosRepository();
    await _pumpPos(tester, repository, _online());

    await _scan(tester, '999999');

    expect(repository.searchProductCallCount, 1);
    expect(repository.addToCartCallCount, 1);
    expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, isEmpty);
    expect(find.text('Test product'), findsOneWidget); // in the order list
  });

  testWidgets('adding the same product again bumps its quantity instead of a second line',
      (WidgetTester tester) async {
    final repository = FakePosRepository();
    await _pumpPos(tester, repository, _online());

    await _scan(tester, '999999');
    await _scan(tester, '999999');

    expect(repository.addToCartCallCount, 1);
    expect(repository.updateQuantityCallCount, 1);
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
    expect(repository.addToCartCallCount, 1);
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

    expect(repository.placeOrderCallCount, 1);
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

    await tester.tap(find.widgetWithText(OutlinedButton, 'Отложить'));
    await tester.pumpAndSettle();

    expect(repository.holdCallCount, 1);
    expect(find.text('Заказ пуст'), findsOneWidget);
  });

  testWidgets('when connectivity drops mid-session, checkout queues the sale offline (cash only)',
      (WidgetTester tester) async {
    final repository = FakePosRepository();
    final connectivitySource = FakeConnectivitySource([ConnectivityResult.wifi]);
    await _pumpPos(tester, repository, ConnectivityService(connectivitySource: connectivitySource));
    await _scan(tester, '999999');

    connectivitySource.emit([ConnectivityResult.none]);

    await _openPayment(tester);
    // Card / mixed need a connection.
    expect(tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Картой')).onPressed, isNull);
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
}
