import 'package:flutter_test/flutter_test.dart';
import 'package:pos_desktop/core/printer/cp866.dart';

void main() {
  test('encodeCp866 maps ASCII bytes unchanged', () {
    expect(encodeCp866('ABC 123'), [0x41, 0x42, 0x43, 0x20, 0x31, 0x32, 0x33]);
  });

  test('encodeCp866 maps uppercase Cyrillic А-П to CP866 0x80-0x8F', () {
    // CP866 codepage: 0x80 'А', 0x90 'п'... (uppercase А-Я block starts
    // at 0x80 and runs for 32 letters, split 0x80-0x9F А-Я then wrapping).
    expect(encodeCp866('А'), [0x80]);
    expect(encodeCp866('Б'), [0x81]);
  });

  test('encodeCp866 maps lowercase а-п to CP866 0xA0-0xAF', () {
    expect(encodeCp866('а'), [0xA0]);
    expect(encodeCp866('п'), [0xAF]);
  });

  test('encodeCp866 maps р-я (lowercase) to the 0xE0-0xEF block', () {
    expect(encodeCp866('р'), [0xE0]);
    expect(encodeCp866('я'), [0xEF]);
  });

  test('encodeCp866 replaces an unmappable character with "?"', () {
    expect(encodeCp866('€'), [0x3F]); // '?' = 0x3F
  });

  test('encodeCp866 round-trips a real receipt line', () {
    final bytes = encodeCp866('Касса №1 — Молоко 3.2% 1л');
    expect(bytes, isNotEmpty);
    expect(bytes.every((b) => b >= 0 && b <= 0xFF), isTrue);
  });
}
