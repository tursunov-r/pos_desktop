import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_desktop/core/format/money.dart';
import 'package:pos_desktop/features/pos/receipt_line_view.dart';
import 'package:pos_desktop/features/pos/return_receipt.dart';

void main() {
  test('reads name, barcode and price from product_details JSON', () {
    final r = ReturnReceipt.fromJson({
      'order': {'id': 77, 'order_amount': 2500, 'order_status': 'delivered', 'created_at': '2026-12-24 10:00:00'},
      'items': [
        {
          'id': 1,
          'product_id': 5,
          'qty': 2,
          'price': 1000,
          'discount': 0,
          'remaining_qty': 1,
          'product_details': '{"name":"Кубики","code":"4870001"}',
        },
        {'id': 2, 'product_id': 6, 'quantity': 1, 'remaining_qty': 1},
      ],
    }, catalog: const {6: CatalogInfo(name: 'Мяч', code: '4870002', unitPrice: 500)});

    expect(r.orderId, 77);
    expect(r.amount, 2500);
    expect(r.lines[0].name, 'Кубики');
    expect(r.lines[0].barcode, '4870001');
    expect(r.lines[0].lineTotal, 2000);
    expect(r.lines[0].returnedQty, 1);
    // Missing fields come from the local catalog.
    expect(r.lines[1].name, 'Мяч');
    expect(r.lines[1].barcode, '4870002');
    expect(r.lines[1].price, 500);
    expect(r.itemCount, 3);
    expect(r.returnedAmount, 1000);
    expect(r.returnableAmount, 1500);
    expect(r.fullyReturned, isFalse);
  });

  test('line discount is spread over the units when refunding', () {
    final line = ReceiptLine.fromJson({'id': 1, 'product_id': 1, 'qty': 4, 'price': 100, 'discount': 40});
    expect(line.lineTotal, 360);
    expect(line.refundFor(1), 90);
  });

  test('order amount falls back to the sum of the lines', () {
    final r = ReturnReceipt.fromJson({
      'order': {'id': 1},
      'items': [
        {'id': 1, 'product_id': 1, 'qty': 3, 'price': 200},
      ],
    });
    expect(r.amount, 600);
    expect(r.returnableAmount, 600);
  });

  testWidgets('a line shows name, barcode and amounts', (tester) async {
    final line = ReceiptLine.fromJson({
      'id': 1,
      'product_id': 1,
      'product_name': 'Кубики',
      'barcode': '4870001',
      'qty': 2,
      'price': 1500,
      'remaining_qty': 2,
    });
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ReceiptLineView(line: line))));
    expect(find.text('Кубики'), findsOneWidget);
    expect(find.text('Штрихкод: 4870001'), findsOneWidget);
    expect(find.text('${formatMoney(1500)} × 2 шт.'), findsOneWidget);
    expect(find.text(formatMoney(3000)), findsOneWidget);
  });
}
