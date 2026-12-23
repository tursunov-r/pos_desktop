import 'dart:math' as math;

import '../../core/db/local_store.dart';
import 'shift_repository.dart';

double _n(dynamic v) => v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '') ?? 0;
double _r2(double v) => (v * 100).round() / 100;

/// Calendar day (UTC - the server's "today") as `YYYY-MM-DD`.
String utcDay(DateTime t) => t.toUtc().toIso8601String().substring(0, 10);

/// How the seller is paid (`Admin.wage_mode` / the shift's snapshots).
class WageSettings {
  const WageSettings({required this.mode, this.hourlyWage = 0, this.shiftWage = 0});

  /// 'hourly' | 'per_shift'
  final String mode;
  final double hourlyWage;
  final double shiftWage;

  bool get perShift => mode == 'per_shift';

  Map<String, dynamic> toJson() => {'mode': mode, 'hourly_wage': hourlyWage, 'shift_wage': shiftWage};

  static WageSettings? fromJson(Map<String, dynamic>? json) {
    if (json == null || json['mode'] == null) return null;
    return WageSettings(mode: '${json['mode']}', hourlyWage: _n(json['hourly_wage']), shiftWage: _n(json['shift_wage']));
  }

  /// From an admin profile / shift dict: `wage_mode`, `hourly_wage`,
  /// `shift_wage` (or their `*_snapshot` variants), possibly nested under
  /// `admin` / `data` / `profile`. Null without a wage mode.
  static WageSettings? fromServer(dynamic raw) {
    if (raw is! Map) return null;
    for (final nested in ['admin', 'data', 'profile', 'shift']) {
      final inner = raw[nested];
      if (inner is Map) {
        final found = fromServer(inner);
        if (found != null) return found;
      }
    }
    dynamic pick(String key) => raw['${key}_snapshot'] ?? raw[key];
    final mode = pick('wage_mode');
    final hourly = pick('hourly_wage');
    final shift = pick('shift_wage');
    // Without the mode the numbers can't be interpreted (a per-shift seller
    // may still have an hourly rate on record).
    if (mode == null) return null;
    return WageSettings(mode: '$mode', hourlyWage: _n(hourly), shiftWage: _n(shift));
  }
}

/// A step of the commission scale: from [minSales] of the day's sales,
/// [percent] of ALL the day's sales.
class CommissionTier {
  const CommissionTier(this.minSales, this.percent);
  final double minSales;
  final double percent;

  Map<String, dynamic> toJson() => {'min_sales_amount': minSales, 'percent': percent};

  /// Accepts a list, or a map holding it under `tiers` / `data` / `items`.
  static List<CommissionTier>? listFromServer(dynamic raw) {
    final list = raw is List
        ? raw
        : raw is Map
            ? (raw['tiers'] ?? raw['data'] ?? raw['items'] ?? raw['commission_tiers'])
            : null;
    if (list is! List) return null;
    return [
      for (final t in list.whereType<Map>())
        if (t['percent'] != null) CommissionTier(_n(t['min_sales_amount'] ?? t['min_sales']), _n(t['percent'])),
    ]..sort((a, b) => a.minSales.compareTo(b.minSales));
  }
}

/// The highest tier whose threshold today's sales reached (0 without tiers).
double percentFor(double sales, List<CommissionTier> tiers) {
  var percent = 0.0;
  for (final t in tiers) {
    if (t.minSales <= sales) percent = t.percent;
  }
  return percent;
}

/// What the terminal computed itself when «Завершить работу» couldn't reach
/// the server. A preview for the cashier only - the real payout is what
/// `finish-work` returns once it syncs (docs 14.4).
class OfflinePayoutEstimate {
  const OfflinePayoutEstimate({
    required this.wageAmount,
    required this.commissionAmount,
    required this.totalAmount,
    required this.todaySales,
    required this.applicablePercent,
    required this.computedAt,
    this.approximate = false,
  });

  final double wageAmount;
  final double commissionAmount;
  final double totalAmount;
  final double todaySales;
  final double applicablePercent;
  final DateTime computedAt;

  /// Some input wasn't known locally (wage settings / commission scale) and
  /// a fallback was used.
  final bool approximate;

  /// Body of `finish-work`'s `offline_estimate`.
  Map<String, dynamic> toRequestJson() => {
        'wage_amount': wageAmount,
        'commission_amount': commissionAmount,
        'total_amount': totalAmount,
        'computed_at': computedAt.toUtc().toIso8601String(),
      };

  Map<String, dynamic> toJson() => {
        ...toRequestJson(),
        'today_sales': todaySales,
        'applicable_percent': applicablePercent,
        'approximate': approximate,
      };

  factory OfflinePayoutEstimate.fromJson(Map<String, dynamic> json) => OfflinePayoutEstimate(
        wageAmount: _n(json['wage_amount']),
        commissionAmount: _n(json['commission_amount']),
        totalAmount: _n(json['total_amount']),
        todaySales: _n(json['today_sales']),
        applicablePercent: _n(json['applicable_percent']),
        computedAt: DateTime.tryParse('${json['computed_at']}') ?? DateTime.now(),
        approximate: json['approximate'] == true,
      );

  /// Same shape the payout dialog / slip already show.
  ShiftPayout toPayout() => ShiftPayout(
        wageAmount: wageAmount,
        commissionAmount: commissionAmount,
        totalAmount: totalAmount,
        applicablePercent: applicablePercent,
        todaySales: todaySales,
      );
}

/// Port of `AdminPayoutService._compute_due` (docs 14.4):
/// wage of this shift (0 if it isn't the first shift today) + commission on
/// today's sales, minus what was already paid out today, total rounded UP
/// to 50 with the rounding added to the wage. Penalties are NOT known
/// offline and aren't deducted - the server does that at sync.
OfflinePayoutEstimate computeOfflinePayout({
  required DateTime now,
  DateTime? shiftStartedAt,
  required bool firstShiftToday,
  WageSettings? settings,
  double fallbackWage = 0,
  required double todaySales,
  List<CommissionTier> tiers = const [],
  double fallbackPercent = 0,
  double paidWage = 0,
  double paidCommission = 0,
}) {
  var approximate = false;

  double wage;
  if (!firstShiftToday) {
    wage = 0;
  } else if (settings == null) {
    wage = fallbackWage;
    approximate = true;
  } else if (settings.perShift) {
    wage = settings.shiftWage;
  } else if (shiftStartedAt == null) {
    wage = fallbackWage;
    approximate = true;
  } else {
    final seconds = math.max(0, now.difference(shiftStartedAt).inSeconds);
    wage = _r2(seconds / 3600 * settings.hourlyWage);
  }

  final double percent;
  if (tiers.isNotEmpty) {
    percent = percentFor(todaySales, tiers);
  } else {
    percent = fallbackPercent;
    approximate = true;
  }
  final commission = _r2(todaySales * percent / 100);

  var dueWage = math.max(0.0, _r2(wage - paidWage));
  final dueCommission = math.max(0.0, _r2(commission - paidCommission));
  final raw = _r2(dueWage + dueCommission);
  final total = raw <= 0 ? 0.0 : (raw / 50).ceil() * 50.0;
  dueWage = _r2(dueWage + (total - raw));

  return OfflinePayoutEstimate(
    wageAmount: dueWage,
    commissionAmount: dueCommission,
    totalAmount: total,
    todaySales: _r2(todaySales),
    applicablePercent: percent,
    computedAt: now,
    approximate: approximate,
  );
}

/// An offline payout that reached the server and came out different.
class PayoutCorrection {
  const PayoutCorrection({required this.adminId, required this.estimate, required this.actualTotal, required this.at});
  final int adminId;
  final OfflinePayoutEstimate estimate;
  final double actualTotal;
  final DateTime at;
}

/// What the terminal keeps locally to compute a payout without the server:
/// the last server figures, wage settings, commission scale, shift starts,
/// what was already paid today, and sales synced since the last figures.
class OfflinePayoutStore {
  OfflinePayoutStore(this._store);

  final LocalStore _store;

  String _k(String what, int adminId) => 'wage.$what.$adminId';

  // --- last server figures (`/admin/shifts/status`)

  Future<void> saveServerFigures(int adminId, ShiftStatus status, DateTime fetchedAt) => _store.write(_k('server', adminId), {
        'fetched_at': fetchedAt.toUtc().toIso8601String(),
        'today_sales': status.todaySales,
        'today_wage': status.todayWage,
        'applicable_percent': status.applicablePercent,
      });

  Future<({DateTime fetchedAt, double todaySales, double todayWage, double percent})?> serverFigures(int adminId) async {
    final json = await _store.readMap(_k('server', adminId));
    final at = DateTime.tryParse('${json?['fetched_at']}');
    if (json == null || at == null) return null;
    return (
      fetchedAt: at,
      todaySales: _n(json['today_sales']),
      todayWage: _n(json['today_wage']),
      percent: _n(json['applicable_percent']),
    );
  }

  // --- wage settings and commission scale

  Future<void> saveSettings(int adminId, WageSettings settings) => _store.write(_k('settings', adminId), settings.toJson());

  Future<WageSettings?> settings(int adminId) async => WageSettings.fromJson(await _store.readMap(_k('settings', adminId)));

  Future<void> saveTiers(int adminId, List<CommissionTier> tiers) =>
      _store.write(_k('tiers', adminId), [for (final t in tiers) t.toJson()]);

  Future<List<CommissionTier>> tiers(int adminId) async =>
      CommissionTier.listFromServer(await _store.readList(_k('tiers', adminId))) ?? const [];

  // --- shift starts (for "first shift today")

  Future<void> recordShiftStart(int adminId, DateTime startedAt) async {
    final iso = startedAt.toUtc().toIso8601String();
    final list = [...?(await _store.readList(_k('starts', adminId)))?.map((e) => '$e')];
    final exists = list.any((e) {
      final t = DateTime.tryParse(e);
      return t != null && (t.difference(startedAt).inSeconds).abs() < 120;
    });
    if (exists) return;
    list.add(iso);
    // Only the last few days matter (relative to this start, not the clock).
    final cutoff = startedAt.toUtc().subtract(const Duration(days: 3));
    list.removeWhere((e) => DateTime.tryParse(e)?.isBefore(cutoff) ?? true);
    await _store.write(_k('starts', adminId), list);
  }

  /// No other known start earlier on the same UTC day.
  Future<bool> isFirstShiftOfDay(int adminId, DateTime startedAt) async {
    final day = utcDay(startedAt);
    final list = await _store.readList(_k('starts', adminId)) ?? const [];
    return !list.any((e) {
      final t = DateTime.tryParse('$e');
      return t != null && utcDay(t) == day && t.isBefore(startedAt.subtract(const Duration(minutes: 2)));
    });
  }

  // --- paid out today

  Future<void> addPaid(int adminId, DateTime at, {required double wage, required double commission}) async {
    final day = utcDay(at);
    final json = await _store.readMap(_k('paid', adminId));
    final same = json?['date'] == day;
    await _store.write(_k('paid', adminId), {
      'date': day,
      'wage': _r2((same ? _n(json!['wage']) : 0) + wage),
      'commission': _r2((same ? _n(json!['commission']) : 0) + commission),
    });
  }

  Future<({double wage, double commission})> paidOn(int adminId, DateTime day) async {
    final json = await _store.readMap(_k('paid', adminId));
    if (json == null || json['date'] != utcDay(day)) return (wage: 0.0, commission: 0.0);
    return (wage: _n(json['wage']), commission: _n(json['commission']));
  }

  // --- sales synced since the last server figures

  Future<void> recordSyncedSales(int adminId, List<({double amount, DateTime createdAt})> sales, DateTime syncedAt) async {
    if (sales.isEmpty) return;
    final list = [...?(await _store.readList(_k('synced_sales', adminId)))];
    for (final s in sales) {
      list.add({
        'amount': s.amount,
        'created_at': s.createdAt.toUtc().toIso8601String(),
        'synced_at': syncedAt.toUtc().toIso8601String(),
      });
    }
    await _store.write(_k('synced_sales', adminId), list);
  }

  /// Drops what the server figures fetched at [fetchedAt] already include.
  Future<void> pruneSyncedSales(int adminId, DateTime fetchedAt) async {
    final list = await _store.readList(_k('synced_sales', adminId));
    if (list == null || list.isEmpty) return;
    final today = utcDay(DateTime.now());
    final kept = list.whereType<Map>().where((e) {
      final synced = DateTime.tryParse('${e['synced_at']}');
      final created = DateTime.tryParse('${e['created_at']}');
      return synced != null && created != null && synced.isAfter(fetchedAt) && utcDay(created) == today;
    }).toList();
    await _store.write(_k('synced_sales', adminId), kept);
  }

  /// Sales of [day] synced after [after] (i.e. not in the server figures).
  Future<double> syncedSalesAfter(int adminId, DateTime? after, DateTime day) async {
    final list = await _store.readList(_k('synced_sales', adminId)) ?? const [];
    var sum = 0.0;
    for (final e in list.whereType<Map>()) {
      final synced = DateTime.tryParse('${e['synced_at']}');
      final created = DateTime.tryParse('${e['created_at']}');
      if (synced == null || created == null || utcDay(created) != utcDay(day)) continue;
      if (after == null || synced.isAfter(after)) sum += _n(e['amount']);
    }
    return sum;
  }

  // --- offline payouts corrected by the server (shown to the cashier once)

  Future<void> addCorrection(int adminId, OfflinePayoutEstimate estimate, double actualTotal, DateTime at) async {
    final list = [...?(await _store.readList('wage.corrections'))];
    list.add({'admin_id': adminId, 'estimate': estimate.toJson(), 'actual_total': actualTotal, 'at': at.toUtc().toIso8601String()});
    await _store.write('wage.corrections', list);
  }

  /// Corrections for [adminId], removed from the store.
  Future<List<PayoutCorrection>> takeCorrections(int adminId) async {
    final list = (await _store.readList('wage.corrections') ?? const []).whereType<Map>().toList();
    final mine = list.where((e) => e['admin_id'] == adminId).toList();
    if (mine.isEmpty) return const [];
    await _store.write('wage.corrections', list.where((e) => e['admin_id'] != adminId).toList());
    return [
      for (final e in mine)
        PayoutCorrection(
          adminId: adminId,
          estimate: OfflinePayoutEstimate.fromJson((e['estimate'] as Map).cast<String, dynamic>()),
          actualTotal: _n(e['actual_total']),
          at: DateTime.tryParse('${e['at']}')?.toLocal() ?? DateTime.now(),
        ),
    ];
  }
}
