import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_desktop/core/auth/credential_store.dart';
import 'package:pos_desktop/core/connectivity/connectivity_service.dart';
import 'package:pos_desktop/core/network/api_client.dart';
import 'package:pos_desktop/features/pos/pos_repository.dart';
import 'package:pos_desktop/features/pos/pos_screen.dart';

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

  @override
  Future<List<PosProduct>> searchProduct(String query, {int page = 1, int limit = 20}) async {
    searchProductCallCount++;
    return [];
  }

  @override
  Future<Map<String, dynamic>> getCart() async => {'items': []};

  @override
  Future<List<PosProduct>> searchProductOffline(String query) async => [];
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
          home: PosScreen(repository: repository, connectivityService: connectivityService),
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
          home: PosScreen(repository: repository, connectivityService: connectivityService),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(DropdownButton<String>));
      await tester.pumpAndSettle();

      expect(find.text('Наличные'), findsWidgets);
      expect(find.text('Карта (терминал)'), findsNothing);
    },
  );
}
