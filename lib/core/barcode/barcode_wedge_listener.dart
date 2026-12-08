import 'dart:async';

/// Listens to raw keyboard input (as delivered by a hardware barcode-scanner
/// keyboard wedge) and reassembles it into scanned codes.
///
/// Scanners emit their payload as a burst of keystrokes followed by an
/// Enter/Return, all within milliseconds. Human typing is slower per
/// keystroke but still terminates with Enter when intentional. This listener
/// treats any Enter as the end of an intentional code (regardless of how
/// fast it was typed), and uses [interKeystrokeTimeout] purely to discard a
/// buffer that's been abandoned — characters typed and then left alone with
/// no Enter, e.g. because they were meant for some other field.
class BarcodeWedgeListener {
  BarcodeWedgeListener({
    required this.onCode,
    this.interKeystrokeTimeout = const Duration(milliseconds: 50),
  });

  final void Function(String code) onCode;
  final Duration interKeystrokeTimeout;

  final StringBuffer _buffer = StringBuffer();
  Timer? _abandonTimer;

  /// Call for every non-terminator character key.
  void onKey(String character) {
    _buffer.write(character);
    _restartAbandonTimer();
  }

  /// Call when the Enter/Return key arrives. Always terminates: if the
  /// buffer is non-empty, emits it as a code via [onCode] and clears it.
  void onEnter() {
    _abandonTimer?.cancel();
    if (_buffer.isNotEmpty) {
      onCode(_buffer.toString());
      _buffer.clear();
    }
  }

  void _restartAbandonTimer() {
    _abandonTimer?.cancel();
    _abandonTimer = Timer(interKeystrokeTimeout, _discardBuffer);
  }

  void _discardBuffer() {
    _buffer.clear();
  }

  void dispose() {
    _abandonTimer?.cancel();
  }
}
