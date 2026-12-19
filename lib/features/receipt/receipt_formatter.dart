import 'dart:typed_data';
import 'dart:ui' as ui;

import 'receipt_data.dart';

const Map<String, String> _paymentMethodLabels = {
  'cash_on_delivery': 'наличными',
  'card_terminal': 'картой',
  'mixed': 'смешанная',
};

/// Builds the receipt's text, one printed line per entry, already wrapped to
/// [charsPerLine] (by words) - amounts are right-aligned. The lines are
/// then drawn as an image by [buildReceiptBytes], so any character
/// (Cyrillic, «», №) prints the same on every printer.
List<String> buildReceiptLines(ReceiptData data, {required int charsPerLine}) {
  final divider = '-' * charsPerLine;
  final lines = <String>[];

  String row(String label, String amount) {
    final gap = charsPerLine - label.length - amount.length;
    if (gap >= 1) return '$label${' ' * gap}$amount';
    // Too long for one line: label wrapped above, amount right-aligned below.
    lines.addAll(wrapText(label, charsPerLine).toList());
    return amount.padLeft(charsPerLine);
  }

  String money(double v) => v.toStringAsFixed(2);

  lines.addAll(wrapText(data.shopName, charsPerLine));
  if (data.shopAddress != null) lines.addAll(wrapText(data.shopAddress!, charsPerLine));
  if (data.shopPhone != null) lines.addAll(wrapText(data.shopPhone!, charsPerLine));
  lines.add(divider);

  final t = data.timestamp;
  String two(int v) => v.toString().padLeft(2, '0');
  final stamp = '${two(t.day)}.${two(t.month)}.${t.year} ${two(t.hour)}:${two(t.minute)}';
  lines.add(row(stamp, 'Чек №${data.receiptNumber}'));
  if (data.orderNumber != null) lines.add('Заказ №${data.orderNumber}');
  final cashier = data.cashierName?.trim();
  if (cashier != null && cashier.isNotEmpty) lines.addAll(wrapText('Кассир: $cashier', charsPerLine));
  lines.add(divider);

  for (final item in data.items) {
    lines.addAll(wrapText(item.name, charsPerLine));
    lines.add(row('  ${item.quantity} x ${money(item.unitPrice)}', money(item.lineTotal)));
    if (item.hasItemDiscount) {
      final p = item.discountPercent ?? 0;
      final percent = p.toStringAsFixed(p % 1 == 0 ? 0 : 1);
      lines.addAll(wrapText('  скидка $percent% (было ${money(item.originalPrice!)})', charsPerLine));
    }
  }
  lines.add(divider);

  // Summary - same rows as the web receipt, each only when non-zero.
  lines.add(row('Подытог:', money(data.subtotal)));
  if (data.itemDiscount > 0) lines.add(row('Скидка на товары:', money(data.itemDiscount)));
  if (data.extDiscount > 0) lines.add(row('Скидка на чек:', money(data.extDiscount)));
  if (data.couponDiscount > 0) lines.add(row('Купон:', money(data.couponDiscount)));
  lines.add(row('Итого:', money(data.total)));
  lines.add('Оплата: ${_paymentMethodLabels[data.paymentMethod] ?? data.paymentMethod}');

  final cashLines = <String>[];
  if (data.paymentMethod == 'mixed') {
    cashLines.add(row('Наличными:', money(data.cashAmount ?? 0)));
    cashLines.add(row('Картой:', money(data.cardAmount ?? 0)));
  }
  if ((data.cashAmount ?? 0) > 0) {
    final received = data.paidAmount ?? (data.cashAmount! + (data.changeAmount ?? 0));
    cashLines.add(row('Получено наличными:', money(received)));
  }
  if ((data.changeAmount ?? 0) > 0) cashLines.add(row('Сдача:', money(data.changeAmount!)));
  if (cashLines.isNotEmpty) {
    lines.add(divider);
    lines.addAll(cashLines);
  }
  lines.add(divider);
  lines.add('Спасибо за покупку!');
  return lines;
}

/// Splits [text] into lines of at most [width] characters, breaking at
/// spaces; a single word longer than the line is cut.
List<String> wrapText(String text, int width) {
  final out = <String>[];
  final indent = RegExp(r'^\s*').firstMatch(text)!.group(0)!;
  var line = '';
  for (final word in text.trim().split(RegExp(r'\s+'))) {
    var w = word;
    final candidate = line.isEmpty ? '$indent$w' : '$line $w';
    if (candidate.length <= width) {
      line = candidate;
      continue;
    }
    if (line.isNotEmpty) out.add(line);
    line = indent;
    while ((line + w).length > width) {
      final take = width - line.length;
      out.add(line + w.substring(0, take));
      w = w.substring(take);
      line = indent;
    }
    line += w;
  }
  if (line.trim().isNotEmpty) out.add(line);
  return out.isEmpty ? [''] : out;
}

/// 58mm/80mm roll: 32/48 characters per line of the receipt font.
int charsPerLineForPaperWidth(int paperWidthMm) => paperWidthMm <= 58 ? 32 : 48;

/// Printable width in dots of a 203-dpi thermal head: 48 mm (384) on a
/// 58 mm roll, 72 mm (576) on an 80 mm roll.
int printableDotsForPaperWidth(int paperWidthMm) => paperWidthMm <= 58 ? 384 : 576;

/// Monospace fonts with Cyrillic that every Windows has.
const _receiptFont = 'Consolas';
const _receiptFontFallback = ['Courier New', 'Lucida Console'];

/// Draws the receipt as a 1-bit image exactly [printableDotsForPaperWidth]
/// wide. Header lines (before the first divider) are centred and bold,
/// «Итого» is bold.
Future<({int width, int height, Uint8List bits})> renderReceiptBitmap(ReceiptData data,
    {required int paperWidthMm}) {
  final lines = buildReceiptLines(data, charsPerLine: charsPerLineForPaperWidth(paperWidthMm));
  final headerEnd = lines.indexWhere((l) => l.startsWith('---'));
  return renderLinesBitmap(
    lines,
    paperWidthMm: paperWidthMm,
    bold: (i, line) => i < headerEnd || line.startsWith('Итого:') || line == 'Спасибо за покупку!',
    center: (i, line) => i < headerEnd || line == 'Спасибо за покупку!',
  );
}

/// Draws already-wrapped monospace [lines] as a 1-bit image exactly
/// [printableDotsForPaperWidth] wide - shared by receipts and payout slips.
Future<({int width, int height, Uint8List bits})> renderLinesBitmap(
  List<String> lines, {
  required int paperWidthMm,
  bool Function(int index, String line)? bold,
  bool Function(int index, String line)? center,
}) async {
  final cols = charsPerLineForPaperWidth(paperWidthMm);
  final width = printableDotsForPaperWidth(paperWidthMm);

  ui.Paragraph paragraph(String text, double fontSize, {bool bold = false, bool center = false, double? maxWidth}) {
    final builder = ui.ParagraphBuilder(ui.ParagraphStyle(
      fontFamily: _receiptFont,
      fontSize: fontSize,
      fontWeight: bold ? ui.FontWeight.w700 : ui.FontWeight.w400,
      textAlign: center ? ui.TextAlign.center : ui.TextAlign.left,
      maxLines: 1,
    ))
      ..pushStyle(ui.TextStyle(
        color: const ui.Color(0xFF000000),
        fontFamily: _receiptFont,
        fontFamilyFallback: _receiptFontFallback,
        fontSize: fontSize,
        fontWeight: bold ? ui.FontWeight.w700 : ui.FontWeight.w400,
      ))
      ..addText(text);
    return builder.build()..layout(ui.ParagraphConstraints(width: maxWidth ?? 100000));
  }

  // Scale the font so exactly [cols] characters fill the printable width.
  const probe = 20.0;
  final measured = paragraph('0' * cols, probe).maxIntrinsicWidth;
  final fontSize = probe * width / measured * 0.995;
  final lineHeight = (fontSize * 1.22).ceilToDouble();

  final height = ((lines.length + 1) * lineHeight).ceil();
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)
    ..drawRect(ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()), ui.Paint()..color = const ui.Color(0xFFFFFFFF));
  for (var i = 0; i < lines.length; i++) {
    final p = paragraph(lines[i], fontSize,
        bold: bold?.call(i, lines[i]) ?? false, center: center?.call(i, lines[i]) ?? false, maxWidth: width.toDouble());
    canvas.drawParagraph(p, ui.Offset(0, i * lineHeight + (lineHeight - p.height) / 2));
  }
  final image = await recorder.endRecording().toImage(width, height);
  final rgba = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  image.dispose();

  // Threshold to 1 bit per dot, MSB first, 1 = black.
  final rowBytes = width ~/ 8;
  final bits = Uint8List(rowBytes * height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final o = (y * width + x) * 4;
      final lum = (rgba.getUint8(o) * 299 + rgba.getUint8(o + 1) * 587 + rgba.getUint8(o + 2) * 114) ~/ 1000;
      if (lum < 150) bits[y * rowBytes + (x >> 3)] |= 0x80 >> (x & 7);
    }
  }
  return (width: width, height: height, bits: bits);
}

/// Full receipt as raw ESC/POS bytes for [PrinterBackend.printRaw]: the
/// receipt drawn as a raster image (`GS v 0`), so text prints correctly
/// whatever code page the printer is set to (cheap 58 mm printers default
/// to a Chinese / PC437 table - text-mode Cyrillic came out as garbage).
Future<Uint8List> buildReceiptBytes(ReceiptData data, {required int paperWidthMm}) async =>
    rasterToEscPos(await renderReceiptBitmap(data, paperWidthMm: paperWidthMm));

/// A rendered bitmap as raw ESC/POS: `GS v 0` bands, feed, cut.
Uint8List rasterToEscPos(({int width, int height, Uint8List bits}) bitmap) {
  final rowBytes = bitmap.width ~/ 8;
  final out = BytesBuilder()
    ..add([0x1B, 0x40]) // ESC @ - initialize
    ..add([0x1B, 0x61, 0x00]); // ESC a 0 - left aligned
  // Bands of <= 128 rows: small printers have small buffers.
  const band = 128;
  for (var y = 0; y < bitmap.height; y += band) {
    final rows = (bitmap.height - y) < band ? bitmap.height - y : band;
    out
      ..add([0x1D, 0x76, 0x30, 0x00, rowBytes & 0xFF, rowBytes >> 8, rows & 0xFF, rows >> 8]) // GS v 0
      ..add(Uint8List.sublistView(bitmap.bits, y * rowBytes, (y + rows) * rowBytes));
  }
  out
    ..add([0x1B, 0x64, 0x04]) // ESC d 4 - feed past the tear bar / cutter
    ..add([0x1D, 0x56, 0x00]); // GS V 0 - full cut (ignored by printers without a cutter)
  return out.toBytes();
}
