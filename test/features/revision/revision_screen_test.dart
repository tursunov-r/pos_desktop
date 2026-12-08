import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_desktop/core/auth/credential_store.dart';
import 'package:pos_desktop/core/network/api_client.dart';
import 'package:pos_desktop/features/revision/revision_repository.dart';
import 'package:pos_desktop/features/revision/revision_screen.dart';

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
/// records how many times [searchProducts] is called — used to prove a
/// single Enter press triggers exactly one search, not two (the exact
/// double-fire bug a reviewer caught in Task 15's PosScreen).
class FakeRevisionRepository extends RevisionRepository {
  FakeRevisionRepository()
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

  int searchProductsCallCount = 0;

  @override
  Future<List<RevisionSearchProduct>> searchProducts({
    required int warehouseId,
    required String query,
  }) async {
    searchProductsCallCount++;
    return const [
      RevisionSearchProduct(
        id: 1,
        name: 'Test product',
        code: '999999',
        currentStock: 5,
        thumbnail: null,
        variantTypes: [],
        stockByVariant: {},
      ),
    ];
  }

  @override
  Future<List<RevisionItem>> getRevision({
    required int warehouseId,
    required int revisionId,
  }) async =>
      const [];
}

void main() {
  testWidgets(
    'typing a query and pressing Enter once calls searchProducts exactly once',
    (WidgetTester tester) async {
      final repository = FakeRevisionRepository();

      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: RevisionScreen(repository: repository, warehouseId: 5, revisionId: 9),
        ),
      );
      await tester.pumpAndSettle();

      // Mirrors a single real keypress sequence: on desktop, each character
      // key reaches the focused field via two independent channels — the
      // raw hardware KeyEvent (feeds the wedge listener's buffer via
      // _onKeyEvent) and the platform text-input protocol (updates the
      // TextField's displayed value). Both must be driven here to reproduce
      // that coupling, and only the wedge listener's Enter path must fire
      // the search — not also a TextField.onSubmitted.
      await tester.enterText(find.byType(TextField), '999999');
      for (final digit in '999999'.split('')) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.digit9, character: digit);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.digit9);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(repository.searchProductsCallCount, 1);
    },
  );

  testWidgets(
    'items already in the revision (from a prior session) are shown on open',
    (WidgetTester tester) async {
      final repository = _FakeRevisionRepositoryWithExistingItems();

      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: RevisionScreen(repository: repository, warehouseId: 5, revisionId: 9),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Already counted'), findsOneWidget);
    },
  );

  testWidgets(
    'a search result defaults its counted quantity field to stock_by_variant, not a hardcoded 1',
    (WidgetTester tester) async {
      final repository = _FakeRevisionRepositoryWithStock();

      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: RevisionScreen(repository: repository, warehouseId: 5, revisionId: 9),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), '999999');
      for (final digit in '999999'.split('')) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.digit9, character: digit);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.digit9);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      final qtyField = tester.widget<TextFormField>(
        find.byKey(const ValueKey('search-result-qty-1')),
      );
      expect(qtyField.initialValue, '42');
    },
  );
}

class _FakeRevisionRepositoryWithExistingItems extends FakeRevisionRepository {
  @override
  Future<List<RevisionItem>> getRevision({
    required int warehouseId,
    required int revisionId,
  }) async =>
      const [
        RevisionItem(
          id: 50,
          productName: 'Already counted',
          productCode: 'SKU-OLD',
          variant: null,
          systemQtySnapshot: 3,
          countedQty: 3,
        ),
      ];
}

class _FakeRevisionRepositoryWithStock extends FakeRevisionRepository {
  @override
  Future<List<RevisionSearchProduct>> searchProducts({
    required int warehouseId,
    required String query,
  }) async {
    searchProductsCallCount++;
    return const [
      RevisionSearchProduct(
        id: 1,
        name: 'Test product',
        code: '999999',
        currentStock: 42,
        thumbnail: null,
        variantTypes: [],
        stockByVariant: {'': 42},
      ),
    ];
  }
}
