import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_desktop/core/auth/credential_store.dart';
import 'package:pos_desktop/core/format/money.dart';
import 'package:pos_desktop/core/network/api_client.dart';
import 'package:pos_desktop/features/pos/pos_repository.dart';
import 'package:pos_desktop/features/pos/pos_return_dialog.dart';
import 'package:pos_desktop/features/pos/return_receipt.dart';

import 'pos_screen_test.dart' show FakeSecureStorage;

class _ReturnsRepository extends PosRepository {
  _ReturnsRepository()
      : super(
          apiClient: ApiClient(
            dio: Dio(),
            credentialStore: CredentialStore(secureStorage: FakeSecureStorage(), iterations: 1, memoryPowerOf2: 8),
          ),
        );

  static final receipt = {
    'order': {'id': 501, 'order_amount': 4000, 'order_status': 'delivered', 'payment_method': 'cash'},
    'items': [
      {'id': 11, 'product_id': 5, 'product_name': 'Кубики', 'barcode': '4870001', 'qty': 2, 'price': 1500, 'remaining_qty': 2},
      {'id': 12, 'product_id': 6, 'qty': 1, 'price': 1000, 'remaining_qty': 0},
    ],
  };

  @override
  Future<List<Map<String, dynamic>>> searchReceiptsByProduct(String query) async => [receipt];

  @override
  Future<Map<String, dynamic>> findReceipt(int orderId) async => receipt;

  @override
  Future<Map<int, CatalogInfo>> catalogInfo(Iterable<int> productIds) async =>
      const {6: CatalogInfo(name: 'Мяч', code: '4870002', unitPrice: 1000)};
}

void main() {
  testWidgets('receipts show their amount, an opened receipt lists names, barcodes and prices', (tester) async {
    tester.view.physicalSize = const Size(1400, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: PosReturnDialog(repository: _ReturnsRepository()))));
    await tester.tap(find.text('По товару'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'кубик');
    await tester.tap(find.text('Найти'));
    await tester.pumpAndSettle();

    expect(find.text('Найдено чеков: 1 на сумму ${formatMoney(4000)}'), findsOneWidget);
    expect(find.text(formatMoney(4000)), findsOneWidget);

    await tester.tap(find.text('Чек №501'));
    await tester.pumpAndSettle();

    expect(find.text('Кубики'), findsOneWidget);
    expect(find.text('Штрихкод: 4870001'), findsOneWidget);
    expect(find.text('${formatMoney(1500)} × 2 шт.'), findsOneWidget);
    expect(find.text(formatMoney(3000)), findsNWidgets(2));
    // The second line's name/barcode come from the local catalog.
    expect(find.text('Мяч'), findsOneWidget);
    expect(find.text('Штрихкод: 4870002'), findsOneWidget);
    expect(find.text('Уже возвращено'), findsOneWidget);

    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    expect(find.text('Выбрано к возврату: 2 шт.'), findsOneWidget);
    expect(find.text('Вернуть выбранное (${formatMoney(3000)})'), findsOneWidget);
  });
}
