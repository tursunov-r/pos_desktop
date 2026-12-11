/// "12 345 тг" / "12 345.50 тг" - grouped thousands, decimals only when
/// there are kopecks (tiyn) to show.
String formatMoney(num value, {bool withCurrency = true}) {
  final rounded = (value * 100).round() / 100;
  final negative = rounded < 0;
  final abs = rounded.abs();
  final whole = abs.truncate();
  final fraction = ((abs - whole) * 100).round();
  final digits = whole.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(' ');
    buffer.write(digits[i]);
  }
  var text = buffer.toString();
  if (fraction != 0) text += '.${fraction.toString().padLeft(2, '0')}';
  if (negative) text = '-$text';
  return withCurrency ? '$text тг' : text;
}
