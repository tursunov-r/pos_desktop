import '../../core/network/api_client.dart';
import 'offline_payout.dart';

double _num(dynamic v) => (v as num?)?.toDouble() ?? 0;

/// `GET /admin/shifts/status` - the caller's own shift state plus today's
/// running earnings (same fields the web admin's MyShift/POS pages read).
class ShiftStatus {
  const ShiftStatus({
    required this.open,
    this.startedAt,
    this.warehouseName,
    this.warehouseId,
    this.todayWage = 0,
    this.commissionAmount = 0,
    this.todaySales = 0,
    this.applicablePercent = 0,
    this.wageSettings,
  });

  final bool open;

  /// Wage mode/rates snapshotted when the open shift started (if the server
  /// sends them) - used to compute the payout offline.
  final WageSettings? wageSettings;

  /// UTC start of the open shift (server sends naive UTC `YYYY-MM-DD HH:MM:SS`).
  final DateTime? startedAt;
  final String? warehouseName;

  /// Warehouse of the open shift - its stock is what the POS shows.
  final int? warehouseId;
  final double todayWage;
  final double commissionAmount;
  final double todaySales;
  final double applicablePercent;

  /// What the seller has earned today so far: shift wage + sales commission.
  double get earnedToday => todayWage + commissionAmount;

  static const closed = ShiftStatus(open: false);

  /// Local snapshot (LocalStore) - same field names as `/status`.
  Map<String, dynamic> toSnapshot({int? warehouseId}) => {
        'open': open,
        'started_at': startedAt?.toUtc().toIso8601String(),
        'warehouse_id': warehouseId ?? this.warehouseId,
        'warehouse_name': warehouseName,
        'today_wage': todayWage,
        'commission_amount': commissionAmount,
        'today_sales': todaySales,
        'applicable_percent': applicablePercent,
        if (wageSettings != null) 'wage_settings': wageSettings!.toJson(),
      };

  factory ShiftStatus.fromSnapshot(Map<String, dynamic> json) => ShiftStatus(
        open: json['open'] == true,
        startedAt: DateTime.tryParse(json['started_at']?.toString() ?? ''),
        warehouseName: json['warehouse_name'] as String?,
        warehouseId: (json['warehouse_id'] as num?)?.toInt(),
        todayWage: _num(json['today_wage']),
        commissionAmount: _num(json['commission_amount']),
        todaySales: _num(json['today_sales']),
        applicablePercent: _num(json['applicable_percent']),
        wageSettings: WageSettings.fromJson((json['wage_settings'] as Map?)?.cast<String, dynamic>()),
      );

  factory ShiftStatus.fromJson(Map<String, dynamic> json) {
    final shift = json['shift'] as Map<String, dynamic>?;
    final rawStart = shift?['started_at'] as String?;
    DateTime? startedAt;
    if (rawStart != null) {
      final normalized = rawStart.replaceFirst(' ', 'T');
      startedAt = DateTime.tryParse(
        normalized.endsWith('Z') || normalized.contains('+') ? normalized : '${normalized}Z',
      );
    }
    return ShiftStatus(
      open: json['open'] == true,
      startedAt: startedAt,
      warehouseName: shift?['warehouse_name'] as String?,
      warehouseId: (shift?['warehouse_id'] as num?)?.toInt(),
      todayWage: _num(json['today_wage']),
      commissionAmount: _num(json['commission_amount']),
      todaySales: _num(json['today_sales']),
      applicablePercent: _num(json['applicable_percent']),
      wageSettings: shift == null ? null : WageSettings.fromServer(shift),
    );
  }
}

/// Server timestamps are naive UTC (`YYYY-MM-DD HH:MM:SS`) - parsed as UTC
/// and returned in local time.
DateTime? parseServerTime(dynamic raw) {
  if (raw == null) return null;
  final normalized = raw.toString().replaceFirst(' ', 'T');
  if (normalized.isEmpty) return null;
  final hasZone = normalized.endsWith('Z') || RegExp(r'[+-]\d\d:?\d\d$').hasMatch(normalized);
  return DateTime.tryParse(hasZone ? normalized : '${normalized}Z')?.toLocal();
}

/// One of today's own POS orders the commission was earned on
/// (`commission_orders` of payout-preview / finish-work).
class CommissionOrder {
  const CommissionOrder({
    required this.orderId,
    this.createdAt,
    this.orderAmount = 0,
    this.orderStatus,
    this.paymentMethod,
    this.cashAmount = 0,
    this.cardAmount = 0,
    this.refundAmount = 0,
    this.netAmount = 0,
    this.commissionEarned = 0,
  });

  final int orderId;
  final DateTime? createdAt;
  final double orderAmount;
  final String? orderStatus;
  final String? paymentMethod;
  final double cashAmount;
  final double cardAmount;
  final double refundAmount;

  /// Order amount minus what was returned - what the commission counts.
  final double netAmount;
  final double commissionEarned;

  factory CommissionOrder.fromJson(Map<String, dynamic> json) => CommissionOrder(
        orderId: (json['order_id'] as num?)?.toInt() ?? 0,
        createdAt: parseServerTime(json['created_at']),
        orderAmount: _num(json['order_amount']),
        orderStatus: json['order_status']?.toString(),
        paymentMethod: json['payment_method']?.toString(),
        cashAmount: _num(json['cash_amount']),
        cardAmount: _num(json['card_amount']),
        refundAmount: _num(json['refund_amount']),
        netAmount: _num(json['net_amount']),
        commissionEarned: _num(json['commission_earned']),
      );
}

/// A commission clawback ("штраф") taken from this payout: a sale of this
/// seller returned on a later day (`penalties` of payout-preview /
/// finish-work).
class PayoutPenalty {
  const PayoutPenalty({required this.clawbackId, this.orderId, this.reason = '', this.amount = 0, this.createdAt});

  final int clawbackId;
  final int? orderId;

  /// Human-readable, e.g. «Полный возврат чека №123 от 2026-12-16 на сумму 10000».
  final String reason;

  /// How much of the penalty THIS payout covered (`amount_consumed`).
  final double amount;
  final DateTime? createdAt;

  factory PayoutPenalty.fromJson(Map<String, dynamic> json) => PayoutPenalty(
        clawbackId: (json['clawback_id'] as num?)?.toInt() ?? 0,
        orderId: (json['order_id'] as num?)?.toInt(),
        reason: json['reason']?.toString() ?? '',
        amount: _num(json['amount_consumed']),
        createdAt: parseServerTime(json['created_at']),
      );
}

/// `GET /admin/shifts/payout-preview` and `POST /admin/shifts/finish-work`
/// both return this breakdown (preview = simulation, finish-work = what was
/// actually paid out and taken from the till).
class ShiftPayout {
  const ShiftPayout({
    required this.wageAmount,
    required this.commissionAmount,
    required this.totalAmount,
    required this.applicablePercent,
    this.todaySales = 0,
    this.commissionOrders = const [],
    this.penalties = const [],
    this.clawbackPending = 0,
    this.clawbackApplied = 0,
  });

  final double wageAmount;
  final double commissionAmount;
  final double totalAmount;
  final double applicablePercent;
  final double todaySales;

  /// Today's orders the commission came from (empty on an older backend).
  final List<CommissionOrder> commissionOrders;

  /// Penalties deducted by this payout.
  final List<PayoutPenalty> penalties;

  /// Penalty debt still left after this payout (carried to next payouts).
  final double clawbackPending;

  /// Penalty debt this payout covered.
  final double clawbackApplied;

  factory ShiftPayout.fromJson(Map<String, dynamic> json) {
    List<Map<String, dynamic>> list(String key) =>
        (json[key] as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
    return ShiftPayout(
      wageAmount: _num(json['wage_amount']),
      commissionAmount: _num(json['commission_amount']),
      totalAmount: _num(json['total_amount']),
      applicablePercent: _num(json['applicable_percent']),
      todaySales: _num(json['today_sales']),
      commissionOrders: list('commission_orders').map(CommissionOrder.fromJson).toList(),
      penalties: list('penalties').map(PayoutPenalty.fromJson).toList(),
      clawbackPending: _num(json['clawback_pending']),
      clawbackApplied: _num(json['clawback_applied']),
    );
  }
}

class WarehouseOption {
  const WarehouseOption({required this.id, required this.name});
  final int id;
  final String name;
}

/// `/admin/shifts/*` - the same calls the web admin's POS page makes for its
/// "Начать смену" / "Завершить смену" buttons.
class ShiftRepository {
  ShiftRepository({required ApiClient apiClient}) : _apiClient = apiClient;

  final ApiClient _apiClient;

  Future<ShiftStatus> status() async {
    final response = await _apiClient.get<Map<String, dynamic>>('/admin/shifts/status');
    return ShiftStatus.fromJson(response.data!);
  }

  /// [warehouseId] null lets the server use the admin's single pinned
  /// warehouse.
  /// [actualCash] - cash counted in the register right now (docs §16): the
  /// server books it as a recount «Факт на начало смены».
  Future<void> start({int? warehouseId, double? actualCash}) async {
    await _apiClient.post<dynamic>('/admin/shifts/start', data: {
      'warehouse_id': warehouseId,
      'actual_cash': ?actualCash,
    });
  }

  /// Closes the open shift; the server accrues the shift wage at this point
  /// (before that, `payout-preview` doesn't include the running shift).
  /// No `actual_cash` here on purpose - see [recordActualCash].
  Future<void> end() async {
    await _apiClient.post<dynamic>('/admin/shifts/end');
  }

  /// The register of [warehouseId] (or of the admin's active warehouse,
  /// `cash-register/mine`): `{register: {balance}, transactions: [...]}`.
  /// null if there's no warehouse to resolve. Served from the saved copy
  /// when offline (ApiClient response cache).
  Future<Map<String, dynamic>?> cashRegister({int? warehouseId}) async {
    var ownerType = 'warehouse';
    var ownerId = warehouseId;
    if (ownerId == null) {
      final mine = (await _apiClient.get<Map<String, dynamic>>('/admin/cash-register/mine')).data;
      ownerId = (mine?['owner_id'] as num?)?.toInt();
      ownerType = mine?['owner_type']?.toString() ?? ownerType;
      if (ownerId == null) return null;
    }
    return (await _apiClient.get<Map<String, dynamic>>('/admin/cash-register/$ownerType/$ownerId')).data;
  }

  Future<ShiftPayout> payoutPreview() async {
    final response = await _apiClient.get<Map<String, dynamic>>('/admin/shifts/payout-preview');
    return ShiftPayout.fromJson(response.data!);
  }

  /// Closes the open shift and fixes the payout amount (wage + commission).
  Future<ShiftPayout> finishWork() async {
    final response = await _apiClient.post<Map<String, dynamic>>('/admin/shifts/finish-work');
    return ShiftPayout.fromJson(response.data!);
  }

  /// Counted cash AFTER the payout above (docs §16): the cashier takes their
  /// wage first, then counts what's left and reports that - never before,
  /// or the payout debits it a second time from an already-net count.
  Future<void> recordActualCash(double actualCash) async {
    await _apiClient.post<dynamic>('/admin/shifts/record-actual-cash', data: {'actual_cash': actualCash});
  }

  /// `GET /admin/pos/returns/receipt/{orderId}` - the order with its lines
  /// (the same lookup the return dialog uses; open to any cashier).
  Future<Map<String, dynamic>> orderReceipt(int orderId) async {
    final response = await _apiClient.get<Map<String, dynamic>>('/admin/pos/returns/receipt/$orderId');
    return response.data!;
  }

  /// `GET /admin/orders/status-history/{orderId}` - who sold / who returned.
  /// Super-admin only on the server: callers treat a failure as "not shown".
  Future<List<Map<String, dynamic>>> orderStatusHistory(int orderId) async {
    final response = await _apiClient.get<dynamic>('/admin/orders/status-history/$orderId');
    final data = response.data;
    final list = data is List ? data : (data is Map ? (data['history'] ?? data['data'] ?? data['items']) : null);
    return (list as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
  }

  /// `GET /admin/auth/profile` - the admin's own record (wage settings are
  /// cached from it for the offline payout).
  Future<dynamic> profile() async => (await _apiClient.get<dynamic>('/admin/auth/profile')).data;

  /// `GET /admin/employee/commission-tiers/{adminId}` - the commission
  /// scale. May be forbidden for a plain cashier.
  Future<dynamic> commissionTiers(int adminId) async =>
      (await _apiClient.get<dynamic>('/admin/employee/commission-tiers/$adminId')).data;

  /// `POST /admin/shifts/finish-work` with the terminal's own estimate
  /// (docs 14.4) - used when replaying an offline payout.
  static Map<String, dynamic> finishWorkBody(OfflinePayoutEstimate? estimate) =>
      estimate == null ? {} : {'offline_estimate': estimate.toRequestJson()};

  Future<List<WarehouseOption>> warehouses() async {
    final response = await _apiClient.get<Map<String, dynamic>>(
      '/admin/warehouses',
      queryParameters: {'limit': 100},
    );
    final list = (response.data!['warehouses'] as List? ?? const []).cast<Map<String, dynamic>>();
    return list
        .map((w) => WarehouseOption(id: (w['id'] as num).toInt(), name: w['name']?.toString() ?? '#${w['id']}'))
        .toList();
  }
}

/// Pulls the backend's `message`/`detail` out of a failed request, falling
/// back to [fallback].
String apiErrorMessage(Object error, String fallback) {
  try {
    final data = (error as dynamic).response?.data;
    if (data is Map) {
      final message = data['message'] ?? data['detail'];
      if (message is String && message.isNotEmpty) return message;
    }
  } catch (_) {}
  if (error is StateError) return error.message;
  return fallback;
}
