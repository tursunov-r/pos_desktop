import '../../core/network/api_client.dart';
import 'shift_repository.dart' show parseServerTime;

double? _num(dynamic v) => v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '');

/// A sale line from the register history - cash or card part of an order.
class RegisterSale {
  const RegisterSale({required this.orderId, required this.amount, required this.method, required this.createdAt});

  final int? orderId;
  final double amount;

  /// 'cash' | 'card'.
  final String method;
  final DateTime? createdAt;

  bool get isCard => method == 'card';
}

/// Cash counted at the end of a shift («Факт на конец смены»): what the
/// cashier left in the drawer.
class ShiftEndCount {
  const ShiftEndCount({required this.amount, required this.at, this.by});

  factory ShiftEndCount.fromJson(Map<String, dynamic> json) => ShiftEndCount(
        amount: _num(json['amount']) ?? 0,
        at: DateTime.tryParse(json['at']?.toString() ?? ''),
        by: json['by']?.toString(),
      );

  final double amount;
  final DateTime? at;
  final String? by;

  Map<String, dynamic> toJson() => {'amount': amount, 'at': at?.toUtc().toIso8601String(), 'by': by};

  /// The later of two counts.
  static ShiftEndCount? latest(ShiftEndCount? a, ShiftEndCount? b) {
    if (a == null) return b;
    if (b == null) return a;
    if (a.at == null) return b;
    if (b.at == null) return a;
    return b.at!.isAfter(a.at!) ? b : a;
  }
}

/// A recount booked at a shift end (`reference_type=admin_shift_end`, or
/// the «конец смены» note) - `balance_after` is the counted amount.
bool _isShiftEndRecount(Map<String, dynamic> t) {
  if (t['type'] != 'recount') return false;
  if (t['reference_type']?.toString() == 'admin_shift_end') return true;
  final text = '${t['reason'] ?? ''} ${t['note'] ?? ''}'.toLowerCase();
  return text.contains('конец смены') || text.contains('конце смены');
}

/// What the register should hold right now (by the books) and the recent
/// sales - to show the expected cash next to the counted amount and point
/// at orders whose amount equals the difference (a payment possibly booked
/// with the wrong method: «убедитесь в терминале»).
class CashCheck {
  const CashCheck({required this.expected, required this.asOf, required this.sales, this.lastShiftEnd});

  /// From `GET /admin/cash-register/{owner_type}/{owner_id}` (`register` +
  /// first page of `transactions`). [pendingCash] - cash the server doesn't
  /// know about yet (unsynced offline sales minus unsynced payouts).
  factory CashCheck.fromRegister(Map<String, dynamic> data, {double pendingCash = 0}) {
    final register = data['register'];
    final balance = register is Map ? _num(register['balance']) : null;
    final txns = (data['transactions'] as List? ?? const []).whereType<Map>().map((t) => t.cast<String, dynamic>());

    // Only sales after the last recount: anything before it was already
    // reconciled by that count.
    DateTime? lastRecount;
    for (final t in txns) {
      if (t['type'] != 'recount') continue;
      final at = parseServerTime(t['created_at']);
      if (at != null && (lastRecount == null || at.isAfter(lastRecount))) lastRecount = at;
    }
    ShiftEndCount? lastShiftEnd;
    for (final t in txns) {
      if (!_isShiftEndRecount(t)) continue;
      final amount = _num(t['balance_after']);
      if (amount == null) continue;
      lastShiftEnd = ShiftEndCount.latest(
        lastShiftEnd,
        ShiftEndCount(
          amount: amount,
          at: parseServerTime(t['created_at']),
          by: t['created_by_admin_name']?.toString(),
        ),
      );
    }
    final sales = <RegisterSale>[];
    for (final t in txns) {
      if (t['type'] != 'sale') continue;
      if (t['status'] != null && t['status'] != 'completed') continue;
      final at = parseServerTime(t['created_at']);
      if (lastRecount != null && at != null && !at.isAfter(lastRecount)) continue;
      final amount = _num(t['amount']);
      if (amount == null || amount <= 0) continue;
      final refType = t['reference_type']?.toString();
      final orderId = _num(t['order_id'] ?? ((refType == null || refType.contains('order')) ? t['reference_id'] : null));
      sales.add(RegisterSale(
        orderId: orderId?.toInt(),
        amount: amount,
        method: t['payment_method']?.toString() == 'card' ? 'card' : 'cash',
        createdAt: at,
      ));
    }
    return CashCheck(
      expected: balance == null ? null : balance + pendingCash,
      asOf: ApiClient.cachedAt(data),
      sales: sales,
      lastShiftEnd: lastShiftEnd,
    );
  }

  /// The same check with [count] as the last shift-end count if it's newer
  /// (the terminal's own record - when the server's first page doesn't
  /// have it or there's no connection).
  CashCheck withLocalShiftEnd(ShiftEndCount? count) =>
      CashCheck(expected: expected, asOf: asOf, sales: sales, lastShiftEnd: ShiftEndCount.latest(lastShiftEnd, count));

  /// The cash the previous shift left (docs: «фактические наличные с
  /// последней закрытой смены»).
  final ShiftEndCount? lastShiftEnd;

  /// Cash by the books; null if unknown.
  final double? expected;

  /// Set when the figures are a saved copy (no connection) - when fetched.
  final DateTime? asOf;
  final List<RegisterSale> sales;

  /// counted − expected: negative = shortage, positive = surplus.
  double? difference(double counted) => expected == null ? null : counted - expected!;

  /// Orders whose amount equals the difference:
  /// - shortage → cash sales (maybe actually paid by card);
  /// - surplus → card sales (maybe the terminal payment didn't go through
  ///   and the customer paid cash).
  List<RegisterSale> suspects(double counted) {
    final diff = difference(counted);
    if (diff == null || diff.abs() < 1) return const [];
    final wantCard = diff > 0;
    return sales.where((s) => s.isCard == wantCard && (s.amount - diff.abs()).abs() < 1).toList();
  }
}
