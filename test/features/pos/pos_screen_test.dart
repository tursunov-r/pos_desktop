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

/// Hand-written fake repository (no mocking library in this repo) that
/// records how many times [searchProduct] is called — used to prove a
/// single Enter press triggers exactly one search, not two.
class FakePosRepository extends PosRepository {
  FakePosRepository()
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

  int searchProductCallCount = 0;
  int placeOrderCallCount = 0;
  int placeOrderOfflineCallCount = 0;
  Map<String, dynamic>? lastOfflineCart;
  String? lastPaymentMethod;
  double? lastCashAmount;
  double? lastPaidAmount;
  double? lastChangeAmount;
  bool _hasCartItem = false;

  @override
  Future<List<PosProduct>> searchProduct(String query, {int page = 1, int limit = 20}) async {
    searchProductCallCount++;
    return const [
      PosProduct(
        id: 1,
        name: 'Test product',
        code: '999999',
        thumbnail: null,
        unitPrice: 10,
        currentStock: 5,
        tax: 0,
        taxModel: 'flat',
        variation: null,
      ),
    ];
  }

  // Shaped like the real GET /admin/pos/cart response (backend
  // pos_service.py's _build_cart_item_dict): 'price'/'product_name', not
  // 'unit_price'/'name'.
  @override
  Future<Map<String, dynamic>> getCart() async => {
        'items': _hasCartItem
            ? [
                {'product_id': 1, 'product_name': 'Test product', 'price': 10.0, 'quantity': 1},
              ]
            : [],
        'total': _hasCartItem ? 10.0 : 0.0,
      };

  @override
  Future<void> addToCart({required int productId, String? variant, int quantity = 1}) async {
    _hasCartItem = true;
  }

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
    return {};
  }

  @override
  Future<void> placeOrderOffline(Map<String, dynamic> cart, {double? paidAmount}) async {
    placeOrderOfflineCallCount++;
    lastOfflineCart = cart;
  }
}

void main() {
  testWidgets(
    'typing a query and pressing Enter once calls searchProduct exactly once',
    (WidgetTester tester) async {
      final repository = FakePosRepository();
      final connectivityService = ConnectivityService(
        connectivitySource: FakeConnectivitySource([ConnectivityResult.wifi]),
      );

      // The cart panel's payment-method dropdown overflows at the default
      // test surface size — unrelated to what this test checks — so use a
      // wider surface, matching this screen's real desktop usage.
      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: PosScreen(repository: repository, connectivityService: connectivityService, receiptPrinterService: _fakeReceiptPrinterService()),
        ),
      );
      await tester.pumpAndSettle();

      // Mirrors a single real keypress sequence: on desktop, each character
      // key reaches the focused field via two independent channels — the
      // raw hardware KeyEvent (feeds the wedge listener's buffer via
      // _onKeyEvent) and the platform text-input protocol (updates the
      // TextField's displayed value, driving onSubmitted). Both must be
      // driven here to reproduce that coupling.
      await tester.enterText(find.byType(TextField), '999999');
      for (final digit in '999999'.split('')) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.digit9, character: digit);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.digit9);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(repository.searchProductCallCount, 1);
    },
  );

  testWidgets(
    'when offline, the payment-method picker shows only the cash option',
    (WidgetTester tester) async {
      final repository = FakePosRepository();
      final connectivityService = ConnectivityService(
        connectivitySource: FakeConnectivitySource([ConnectivityResult.none]),
      );

      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: PosScreen(repository: repository, connectivityService: connectivityService, receiptPrinterService: _fakeReceiptPrinterService()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(DropdownButton<String>));
      await tester.pumpAndSettle();

      expect(find.text('Наличные'), findsWidgets);
      expect(find.text('Карта (терминал)'), findsNothing);
    },
  );

  testWidgets(
    'when connectivity drops mid-session, checkout queues offline instead of calling online placeOrder',
    (WidgetTester tester) async {
      final repository = FakePosRepository();
      final connectivitySource = FakeConnectivitySource([ConnectivityResult.wifi]);
      final connectivityService = ConnectivityService(connectivitySource: connectivitySource);

      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: PosScreen(repository: repository, connectivityService: connectivityService, receiptPrinterService: _fakeReceiptPrinterService()),
        ),
      );
      await tester.pumpAndSettle();

      // Search and add a product to the cart while still online.
      await tester.enterText(find.byType(TextField), '999999');
      for (final digit in '999999'.split('')) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.digit9, character: digit);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.digit9);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      await tester.tap(find.byType(ListTile).first);
      await tester.pumpAndSettle();

      // The venue's wifi drops mid-session, after the screen's initial
      // connectivity check — simulated via the fake's emit(), the same
      // helper a real `onlineStream` subscriber would react to.
      connectivitySource.emit([ConnectivityResult.none]);

      await tester.tap(find.widgetWithText(ElevatedButton, 'Оформить заказ'));
      await tester.pumpAndSettle();

      expect(repository.placeOrderCallCount, 0);
      expect(repository.placeOrderOfflineCallCount, 1);

      // The queued items must be normalized to the offline cart item shape
      // ('unit_price'/'name') the sync engine expects — passing the server
      // cart's raw 'price'/'product_name' keys through unnormalized is what
      // sent a null price to the backend and poisoned the whole outbox batch.
      final items = repository.lastOfflineCart!['items'] as List;
      expect(items.single, {
        'product_id': 1,
        'name': 'Test product',
        'quantity': 1,
        'unit_price': 10.0,
      });
    },
  );

  testWidgets(
    'selecting mixed payment defaults cash to the total, then splits a partial cash edit to card',
    (WidgetTester tester) async {
      final repository = FakePosRepository();
      final connectivityService = ConnectivityService(
        connectivitySource: FakeConnectivitySource([ConnectivityResult.wifi]),
      );

      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: PosScreen(repository: repository, connectivityService: connectivityService, receiptPrinterService: _fakeReceiptPrinterService()),
        ),
      );
      await tester.pumpAndSettle();

      // Search and add the one product (unit price 10, so cart total is
      // 10.0) to the cart while online.
      await tester.enterText(find.byType(TextField), '999999');
      for (final digit in '999999'.split('')) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.digit9, character: digit);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.digit9);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      await tester.tap(find.byType(ListTile).first);
      await tester.pumpAndSettle();

      await tester.tap(find.byType(DropdownButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Смешанная оплата').last);
      await tester.pumpAndSettle();

      // Cash defaults to the full total (10.0), card covers nothing yet.
      expect(find.text('Картой: 0.00'), findsOneWidget);

      // Cashier edits cash down to 4 — the remainder (6) goes to card, no
      // change since cash never exceeded the total.
      await tester.enterText(find.widgetWithText(TextField, 'Наличными'), '4');
      await tester.pumpAndSettle();
      expect(find.text('Картой: 6.00'), findsOneWidget);
      expect(find.textContaining('Сдача'), findsNothing);

      await tester.tap(find.widgetWithText(ElevatedButton, 'Оформить заказ'));
      await tester.pumpAndSettle();

      expect(repository.placeOrderCallCount, 1);
      expect(repository.lastPaymentMethod, 'mixed');
      expect(repository.lastCashAmount, 4.0);
      expect(repository.lastPaidAmount, 4.0);
      expect(repository.lastChangeAmount, 0.0);
    },
  );
}
