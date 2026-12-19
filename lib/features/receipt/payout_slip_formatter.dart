import 'dart:typed_data';

import '../shift/shift_repository.dart';
import 'receipt_formatter.dart';

/// What a printed payout slip («расписка») shows besides the payout itself.
class PayoutSlipData {
  const PayoutSlipData({
    required this.payout,
    required this.shopName,
    required this.timestamp,
    this.cashierName,
    this.warehouseName,
    this.offline = false,
  });

  final ShiftPayout payout;

  /// Computed on the terminal without the server - a preliminary figure.
  final bool offline;
  final String shopName;
  final DateTime timestamp;
  final String? cashierName;
  final String? warehouseName;
}

const payoutSlipTitle = 'РАСЧЁТ ЗАРПЛАТЫ';

String _two(int v) => v.toString().padLeft(2, '0');
String _money(double v) => v.toStringAsFixed(2);
String _date(DateTime t) => '${_two(t.day)}.${_two(t.month)}.${t.year}';
String _time(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

/// `3` → «3», `2.5` → «2.5».
String formatPercent(double p) => p.toStringAsFixed(p % 1 == 0 ? 0 : 1);

/// The payout slip as printed lines, wrapped to [charsPerLine]: totals
/// (wage, commission, penalties, amount paid out), then the orders the
/// commission was earned on and each penalty with its reason, then
/// signature lines for the seller and whoever hands out the cash.
List<String> buildPayoutSlipLines(PayoutSlipData data, {required int charsPerLine}) {
  final p = data.payout;
  final divider = '-' * charsPerLine;
  final lines = <String>[];

  void row(String label, String amount) {
    final gap = charsPerLine - label.length - amount.length;
    if (gap >= 1) {
      lines.add('$label${' ' * gap}$amount');
    } else {
      lines.addAll(wrapText(label, charsPerLine));
      lines.add(amount.padLeft(charsPerLine));
    }
  }

  lines.addAll(wrapText(data.shopName, charsPerLine));
  lines.add(payoutSlipTitle);
  if (data.offline) lines.add('ПРЕДВАРИТЕЛЬНО (БЕЗ СВЯЗИ)');
  lines.add(divider);
  lines.add('${_date(data.timestamp)} ${_time(data.timestamp)}');
  final cashier = data.cashierName?.trim();
  if (cashier != null && cashier.isNotEmpty) lines.addAll(wrapText('Продавец: $cashier', charsPerLine));
  final warehouse = data.warehouseName?.trim();
  if (warehouse != null && warehouse.isNotEmpty) lines.addAll(wrapText('Склад: $warehouse', charsPerLine));
  lines.add(divider);

  row('Ставка (ЗП за смену):', _money(p.wageAmount));
  row('Продажи за день:', _money(p.todaySales));
  row('Комиссия ${formatPercent(p.applicablePercent)}%:', _money(p.commissionAmount));
  if (p.clawbackApplied > 0) row('Штрафы:', '-${_money(p.clawbackApplied)}');
  lines.add(divider);
  row('ИТОГО К ВЫДАЧЕ:', _money(p.totalAmount));

  if (p.commissionOrders.isNotEmpty) {
    lines.add(divider);
    lines.add('Комиссия по заказам:');
    for (final o in p.commissionOrders) {
      final time = o.createdAt == null ? '' : ' ${_time(o.createdAt!)}';
      row('№${o.orderId}$time ${_money(o.netAmount)}', _money(o.commissionEarned));
      if (o.refundAmount > 0) lines.addAll(wrapText('  возврат ${_money(o.refundAmount)}', charsPerLine));
    }
  }

  if (p.penalties.isNotEmpty) {
    lines.add(divider);
    lines.add('Штрафы:');
    for (final pen in p.penalties) {
      lines.addAll(wrapText(pen.reason.isEmpty ? 'Штраф' : pen.reason, charsPerLine));
      final parts = [
        if (pen.orderId != null) 'заказ №${pen.orderId}',
        if (pen.createdAt != null) _date(pen.createdAt!),
      ];
      row('  ${parts.join(' ')}', '-${_money(pen.amount)}');
    }
  }
  if (p.clawbackPending > 0) {
    lines.add(divider);
    row('Остаток штрафов:', _money(p.clawbackPending));
    lines.addAll(wrapText('(спишется со следующих выплат)', charsPerLine));
  }

  if (data.offline) {
    lines.add(divider);
    lines.addAll(wrapText('Рассчитано на кассе без связи с сервером. Окончательная сумма - по расчёту сервера.', charsPerLine));
  }
  lines.add(divider);
  lines.add('');
  lines.add('Получил: _______________');
  lines.add('');
  lines.add('Выдал:   _______________');
  return lines;
}

/// The payout slip as raw ESC/POS raster bytes (same rendering as receipts).
Future<Uint8List> buildPayoutSlipBytes(PayoutSlipData data, {required int paperWidthMm}) async {
  final lines = buildPayoutSlipLines(data, charsPerLine: charsPerLineForPaperWidth(paperWidthMm));
  final headerEnd = lines.indexWhere((l) => l.startsWith('---'));
  bool emphasised(int i, String line) => i < headerEnd || line.startsWith('ИТОГО К ВЫДАЧЕ:');
  final bitmap = await renderLinesBitmap(
    lines,
    paperWidthMm: paperWidthMm,
    bold: emphasised,
    center: (i, line) => i < headerEnd,
  );
  return rasterToEscPos(bitmap);
}
