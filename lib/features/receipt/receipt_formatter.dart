import 'dart:typed_data';

import '../../core/printer/cp866.dart';
import 'receipt_data.dart';

const Map<String, String> _paymentMethodLabels = {
  'cash_on_delivery': 'наличными',
  'card_terminal': 'картой',
  'mixed': 'смешанная',
};

/// Builds the receipt's plain-text content, one printed line per entry —
/// deliberately a flat list rather than a formatted invoice (per the
/// design discussion: this reads more like a till receipt listing than a
/// fully laid-out document). [charsPerLine] only controls the divider
/// line's width; item/total lines aren't manually wrapped — the printer's
/// own firmware wraps overflow at the configured paper width.
List<String> buildReceiptLines(ReceiptData data, {required int charsPerLine}) {
  final divider = '-' * charsPerLine;
  final lines = <String>[data.shopName];
  if (data.shopAddress != null) lines.add(data.shopAddress!);
  if (data.shopPhone != null) lines.add(data.shopPhone!);
  lines.add(divider);

  final date = data.timestamp.toIso8601String().substring(0, 10);
  final time =
      '${data.timestamp.hour.toString().padLeft(2, '0')}:${data.timestamp.minute.toString().padLeft(2, '0')}';
  lines.add('$date $time   Чек №${data.receiptNumber}');
  lines.add(divider);

  for (final item in data.items) {
    lines.add(item.name);
    if (item.hasItemDiscount) {
      final percent = (item.discountPercent ?? 0).toStringAsFixed((item.discountPercent ?? 0) % 1 == 0 ? 0 : 1);
      lines.add(
        '  ${item.quantity} x ${item.unitPrice.toStringAsFixed(2)} '
        '(было ${item.originalPrice!.toStringAsFixed(2)}, -$percent%) = ${item.lineTotal.toStringAsFixed(2)}',
      );
    } else {
      lines.add('  ${item.quantity} x ${item.unitPrice.toStringAsFixed(2)} = ${item.lineTotal.toStringAsFixed(2)}');
    }
  }
  lines.add(divider);

  String row(String label, double value) {
    final amount = value.toStringAsFixed(2);
    final gap = charsPerLine - label.length - amount.length;
    return '$label${' ' * (gap < 1 ? 1 : gap)}$amount';
  }

  // Summary - same rows as the web receipt, each only when non-zero.
  lines.add(row('Подытог:', data.subtotal));
  if (data.itemDiscount > 0) lines.add(row('Скидка на товары:', data.itemDiscount));
  if (data.extDiscount > 0) lines.add(row('Скидка на чек:', data.extDiscount));
  if (data.couponDiscount > 0) lines.add(row('Купон:', data.couponDiscount));
  lines.add(row('Итого:', data.total));
  lines.add('Оплата: ${_paymentMethodLabels[data.paymentMethod] ?? data.paymentMethod}');
  lines.add(divider);

  if (data.paymentMethod == 'mixed') {
    lines.add(row('Наличными:', data.cashAmount ?? 0));
    lines.add(row('Картой:', data.cardAmount ?? 0));
  }
  if ((data.cashAmount ?? 0) > 0) {
    final received = data.paidAmount ?? (data.cashAmount! + (data.changeAmount ?? 0));
    lines.add(row('Получено наличными:', received));
  }
  if ((data.changeAmount ?? 0) > 0) {
    lines.add(row('Сдача:', data.changeAmount!));
  }

  return lines;
}

/// 58mm/80mm roll widths at a standard thermal-printer font map roughly to
/// 32/48 characters per line - a common default across generic ESC/POS
/// clone printers, not a guarantee for every model/font setting.
int charsPerLineForPaperWidth(int paperWidthMm) => paperWidthMm <= 58 ? 32 : 48;

/// Full receipt as raw bytes ready for [PrinterBackend.printRaw]: an
/// ESC/POS initialize command, the CP866-encoded text content (see
/// `cp866.dart` for why), then a full paper-cut command.
Uint8List buildReceiptBytes(ReceiptData data, {required int paperWidthMm}) {
  final charsPerLine = charsPerLineForPaperWidth(paperWidthMm);
  final lines = buildReceiptLines(data, charsPerLine: charsPerLine);
  final text = '${lines.join('\n')}\n\n';

  final bytes = BytesBuilder();
  bytes.add([0x1B, 0x40]); // ESC @ - initialize printer
  bytes.add(encodeCp866(text));
  bytes.add([0x1D, 0x56, 0x00]); // GS V 0 - full cut
  return bytes.toBytes();
}
