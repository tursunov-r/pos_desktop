import 'package:flutter_test/flutter_test.dart';
import 'package:pos_desktop/features/shift/cash_check.dart';
import 'package:pos_desktop/features/sync/sync_engine.dart';

Map<String, dynamic> _register() => {
      'register': {'balance': 50000},
      'transactions': [
        {'type': 'sale', 'payment_method': 'card', 'amount': 5000, 'status': 'completed', 'reference_type': 'order', 'reference_id': 12, 'created_at': '2026-12-30 12:00:00'},
        {'type': 'sale', 'payment_method': 'cash', 'amount': 3000, 'status': 'completed', 'reference_type': 'order', 'reference_id': 11, 'created_at': '2026-12-30 11:00:00'},
        {'type': 'sale', 'payment_method': 'cash', 'amount': 5000, 'status': 'completed', 'reference_id': 10, 'created_at': '2026-12-30 10:00:00'},
        {'type': 'recount', 'payment_method': 'cash', 'amount': 0, 'created_at': '2026-12-30 09:00:00'},
        // Before the last recount - already reconciled, never a suspect.
        {'type': 'sale', 'payment_method': 'cash', 'amount': 3000, 'reference_id': 9, 'created_at': '2026-12-29 18:00:00'},
      ],
    };

void main() {
  test('expected cash, difference and suspects of that exact amount', () {
    final check = CashCheck.fromRegister(_register(), pendingCash: 1000);
    expect(check.expected, 51000);
    expect(check.asOf, isNull);
    expect(check.difference(48000), -3000);

    // Shortage 3000 -> a cash sale of 3000 (maybe really paid by card).
    expect(check.suspects(48000).map((s) => s.orderId), [11]);
    // Surplus 5000 -> the card sale of 5000 (maybe the terminal payment failed).
    expect(check.suspects(56000).map((s) => s.orderId), [12]);
    // Shortage 5000 -> the cash sale of 5000.
    expect(check.suspects(46000).map((s) => s.orderId), [10]);
    // Matches the books / no order of that amount.
    expect(check.suspects(51000), isEmpty);
    expect(check.suspects(50300), isEmpty);
  });

  test('no balance -> nothing expected', () {
    final check = CashCheck.fromRegister({'transactions': []});
    expect(check.expected, isNull);
    expect(check.difference(100), isNull);
    expect(check.suspects(100), isEmpty);
  });

  test('cash part of a queued sale', () {
    expect(SyncEngine.saleCashPart('{"payment_method":"card_terminal","cart":{"items":[{"unit_price":500,"quantity":2}]}}'), 0);
    expect(SyncEngine.saleCashPart('{"payment_method":"mixed","cash_amount":300,"cart":{"items":[{"unit_price":500,"quantity":2}]}}'), 300);
    expect(SyncEngine.saleCashPart('{"cart":{"items":[{"unit_price":500,"quantity":2}]}}'), 1000);
  });

  test('what the previous shift left: the latest shift-end recount, or the newer local record', () {
    final check = CashCheck.fromRegister({
      'register': {'balance': 30000},
      'transactions': [
        {'type': 'recount', 'reference_type': 'admin_shift_end', 'balance_after': 25000, 'created_at': '2026-12-30 18:00:00', 'created_by_admin_name': 'Наталья'},
        {'type': 'recount', 'reason': 'Факт на начало смены', 'balance_after': 26000, 'created_at': '2026-12-30 09:00:00'},
        {'type': 'recount', 'reason': 'Факт на конец смены', 'balance_after': 20000, 'created_at': '2026-12-29 18:00:00'},
      ],
    });
    expect(check.lastShiftEnd!.amount, 25000);
    expect(check.lastShiftEnd!.by, 'Наталья');

    final newer = ShiftEndCount(amount: 24000, at: DateTime.utc(2026, 12, 31, 13));
    expect(check.withLocalShiftEnd(newer).lastShiftEnd!.amount, 24000);
    final older = ShiftEndCount(amount: 1, at: DateTime.utc(2026, 12, 1));
    expect(check.withLocalShiftEnd(older).lastShiftEnd!.amount, 25000);
    expect(ShiftEndCount.fromJson(newer.toJson()).amount, 24000);
  });
}
