import 'dart:async';

/// Listens to raw keyboard input (as delivered by a hardware barcode-scanner
/// keyboard wedge) and reassembles it into scanned codes.
///
/// Enter/Return always terminates and emits whatever's in the buffer,
/// regardless of how fast or slow it was typed — a human keying in a code
/// by hand (the explicit fallback for a keyboard wedge) routinely has
/// 100-300ms between keystrokes, and that must not lose their input.
/// [abandonmentTimeout] is NOT a scan-speed gate — it's a safety net for the
/// one case Enter doesn't cover: characters typed and then left alone with
/// no Enter ever arriving (e.g. meant for some other field). Its default is
/// deliberately well above any plausible human inter-keystroke gap, so it
/// only fires on genuine abandonment, never mid-typing.
class BarcodeWedgeListener {
  BarcodeWedgeListener({
    required this.onCode,
    this.abandonmentTimeout = const Duration(milliseconds: 1500),
  });

  final void Function(String code) onCode;
  final Duration abandonmentTimeout;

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
    _abandonTimer = Timer(abandonmentTimeout, _discardBuffer);
  }

  void _discardBuffer() {
    _buffer.clear();
  }

  void dispose() {
    _abandonTimer?.cancel();
  }
}
