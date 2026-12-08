import 'dart:typed_data';

/// Encodes text to CP866 ("Alt 866") bytes — the Cyrillic codepage nearly
/// every generic/clone ESC/POS thermal receipt printer defaults to. There
/// is no universal standard codepage across printer firmwares; this is a
/// best-effort default for the common case, not a guarantee for every
/// model (see ReceiptPrinterService's codepage-select command).
///
/// shortcut: characters outside ASCII + the mapped Cyrillic ranges become
/// '?' rather than being transliterated or dropped silently — upgrade if a
/// receipt ever needs characters outside Russian/English.
const _upperAToYa = 'АБВГДЕЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯ'; // 0x80-0x9F
const _lowerAToP = 'абвгдежзийклмноп'; // 0xA0-0xAF
const _lowerRToYa = 'рстуфхцчшщъыьэюя'; // 0xE0-0xEF

final Map<String, int> _cyrillicToCp866 = {
  for (var i = 0; i < _upperAToYa.length; i++) _upperAToYa[i]: 0x80 + i,
  for (var i = 0; i < _lowerAToP.length; i++) _lowerAToP[i]: 0xA0 + i,
  for (var i = 0; i < _lowerRToYa.length; i++) _lowerRToYa[i]: 0xE0 + i,
  'Ё': 0xF0,
  'ё': 0xF1,
};

Uint8List encodeCp866(String text) {
  final bytes = Uint8List(text.length);
  for (var i = 0; i < text.length; i++) {
    final char = text[i];
    final codeUnit = char.codeUnitAt(0);
    if (codeUnit <= 0x7F) {
      bytes[i] = codeUnit;
    } else {
      bytes[i] = _cyrillicToCp866[char] ?? 0x3F; // '?'
    }
  }
  return bytes;
}
