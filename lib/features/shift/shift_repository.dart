import '../../core/network/api_client.dart';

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
  });

  final bool open;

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
    );
  }
}

/// `GET /admin/shifts/payout-preview` and `POST /admin/shifts/finish-work`
/// both return this breakdown.
class ShiftPayout {
  const ShiftPayout({
    required this.wageAmount,
    required this.commissionAmount,
    required this.totalAmount,
    required this.applicablePercent,
  });

  final double wageAmount;
  final double commissionAmount;
  final double totalAmount;
  final double applicablePercent;

  factory ShiftPayout.fromJson(Map<String, dynamic> json) => ShiftPayout(
        wageAmount: _num(json['wage_amount']),
        commissionAmount: _num(json['commission_amount']),
        totalAmount: _num(json['total_amount']),
        applicablePercent: _num(json['applicable_percent']),
      );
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
  Future<void> start({int? warehouseId}) async {
    await _apiClient.post<dynamic>('/admin/shifts/start', data: {'warehouse_id': warehouseId});
  }

  /// Closes the open shift; the server accrues the shift wage at this point
  /// (before that, `payout-preview` doesn't include the running shift).
  Future<void> end() async {
    await _apiClient.post<dynamic>('/admin/shifts/end');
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
