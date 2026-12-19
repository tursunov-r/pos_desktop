import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_desktop/core/auth/credential_store.dart';
import 'package:pos_desktop/core/network/api_client.dart';
import 'package:pos_desktop/features/receipt/payout_slip_formatter.dart';
import 'package:pos_desktop/features/shift/payout_dialog.dart';
import 'package:pos_desktop/features/shift/shift_repository.dart';

class _MemoryStorage implements SecureStorageLike {
  final Map<String, String> _data = {};
  @override
  Future<void> write({required String key, required String? value}) async =>
      value == null ? _data.remove(key) : _data[key] = value;
  @override
  Future<String?> read({required String key}) async => _data[key];
  @override
  Future<void> delete({required String key}) async => _data.remove(key);
  @override
  Future<void> deleteAll() async => _data.clear();
}

/// Answers by path; an unknown path is a 403 (like status-history for a
/// cashier).
class _RoutesAdapter implements HttpClientAdapter {
  _RoutesAdapter(this.routes);
  final Map<String, Object> routes;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final body = routes[options.path];
    return ResponseBody.fromString(jsonEncode(body ?? {'detail': 'Forbidden'}), body == null ? 403 : 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

ShiftRepository _repository(Map<String, Object> routes) {
  final dio = Dio(BaseOptions(baseUrl: 'http://test'))..httpClientAdapter = _RoutesAdapter(routes);
  return ShiftRepository(
    apiClient: ApiClient(
      dio: dio,
      credentialStore: CredentialStore(secureStorage: _MemoryStorage(), iterations: 1, memoryPowerOf2: 8),
    ),
  );
}

/// Section 14.3 response shape.
final _payoutJson = <String, dynamic>{
  'wage_amount': 5000,
  'commission_amount': 600,
  'total_amount': 5100,
  'today_sales': 20000,
  'applicable_percent': 3,
  'commission_orders': [
    {
      'order_id': 101,
      'created_at': '2026-12-20 05:15:00',
      'order_amount': 12000,
      'order_status': 'delivered',
      'payment_method': 'cash_on_delivery',
      'cash_amount': 12000,
      'card_amount': 0,
      'refund_amount': 2000,
      'net_amount': 10000,
      'commission_earned': 300,
    },
    {
      'order_id': 102,
      'created_at': '2026-12-20 07:40:00',
      'order_amount': 10000,
      'order_status': 'delivered',
      'payment_method': 'card_terminal',
      'cash_amount': 0,
      'card_amount': 10000,
      'refund_amount': 0,
      'net_amount': 10000,
      'commission_earned': 300,
    },
  ],
  'penalties': [
    {
      'clawback_id': 7,
      'order_id': 88,
      'reason': 'Полный возврат чека №88 от 2026-12-16 на сумму 10000',
      'amount_consumed': 500,
      'created_at': '2026-12-18 10:00:00',
    },
  ],
  'clawback_pending': 1000,
  'clawback_applied': 500,
};

void main() {
  test('ShiftPayout parses commission orders, penalties and clawback totals', () {
    final p = ShiftPayout.fromJson(_payoutJson);
    expect(p.todaySales, 20000);
    expect(p.commissionOrders.map((o) => o.orderId), [101, 102]);
    expect(p.commissionOrders.first.refundAmount, 2000);
    expect(p.commissionOrders.first.commissionEarned, 300);
    expect(p.commissionOrders.first.createdAt, DateTime.utc(2026, 12, 20, 5, 15).toLocal());
    expect(p.penalties.single.orderId, 88);
    expect(p.penalties.single.amount, 500);
    expect(p.clawbackApplied, 500);
    expect(p.clawbackPending, 1000);
  });

  test('older backend without the breakdown still parses', () {
    final p = ShiftPayout.fromJson({'wage_amount': 1, 'commission_amount': 2, 'total_amount': 3, 'applicable_percent': 0});
    expect(p.commissionOrders, isEmpty);
    expect(p.penalties, isEmpty);
    expect(p.clawbackApplied, 0);
  });

  test('payout slip lists totals, orders, penalties and signature lines, within the paper width', () {
    final lines = buildPayoutSlipLines(
      PayoutSlipData(
        payout: ShiftPayout.fromJson(_payoutJson),
        shopName: 'Домикоша',
        timestamp: DateTime(2026, 12, 20, 18, 5),
        cashierName: 'Иванова Анна',
        warehouseName: 'Центральный',
      ),
      charsPerLine: 32,
    );
    final text = lines.join('\n');
    expect(lines.every((l) => l.length <= 32), isTrue, reason: text);
    expect(text, contains(payoutSlipTitle));
    expect(text, contains('Продавец: Иванова Анна'));
    expect(text, contains('Склад: Центральный'));
    expect(text, matches(RegExp(r'Ставка \(ЗП за смену\): +5000\.00')));
    expect(text, matches(RegExp(r'Комиссия 3%: +600\.00')));
    expect(text, matches(RegExp(r'Штрафы: +-500\.00')));
    expect(text, matches(RegExp(r'ИТОГО К ВЫДАЧЕ: +5100\.00')));
    expect(text, contains('№101'));
    expect(text, contains('возврат 2000.00'));
    expect(text, contains('Полный возврат чека №88'));
    expect(text, matches(RegExp(r'Остаток штрафов: +1000\.00')));
    expect(text, contains('Получил:'));
    expect(text, contains('Выдал:'));
  });

  testWidgets('payout dialog expands commission orders and penalties, opens an order', (tester) async {
    tester.view.physicalSize = const Size(1400, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repository = _repository({
      '/admin/pos/returns/receipt/101': {
        'order': {'id': 101, 'order_amount': 12000, 'order_status': 'delivered'},
        'items': [
          {'id': 1, 'product_id': 5, 'product_name': 'Кубики', 'quantity': 2, 'price': 6000, 'remaining_qty': 1},
        ],
      },
    });
    var printed = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PayoutDialog(
          payout: ShiftPayout.fromJson(_payoutJson),
          repository: repository,
          paid: true,
          onPrint: () async {
            printed++;
            return true;
          },
        ),
      ),
    ));

    expect(find.text('Выплата оформлена'), findsOneWidget);
    expect(find.text('Заказ №101'), findsNothing);
    await tester.tap(find.textContaining('Комиссия 3%'));
    await tester.pumpAndSettle();
    expect(find.text('Заказ №101'), findsOneWidget);
    expect(find.text('Заказ №102'), findsOneWidget);

    await tester.tap(find.text('Штрафы за возвраты'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Полный возврат чека №88'), findsOneWidget);
    expect(find.textContaining('Остаток штрафов'), findsOneWidget);

    await tester.tap(find.text('Печать расписки'));
    await tester.pumpAndSettle();
    expect(printed, 1);
    expect(find.text('Расписка отправлена на печать'), findsOneWidget);

    await tester.tap(find.text('Заказ №101'));
    await tester.pumpAndSettle();
    expect(find.text('Кубики'), findsOneWidget);
    expect(find.text('Комиссия с заказа'), findsOneWidget);
    // status history is super-admin only (403 here) - just not shown
    expect(find.text('История'), findsNothing);
  });
}
