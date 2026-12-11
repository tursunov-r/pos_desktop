import 'dart:io';

// window_manager 0.7's default export moved to a `nativeapi`-based rewrite;
// `legacy.dart` keeps the 0.5.x `windowManager` singleton API this file uses
// (ensureInitialized/setPreventClose/setFullScreen/destroy).
import 'package:window_manager/legacy.dart';

/// Locks the desktop window into kiosk mode: opens fullscreen and refuses
/// the OS close button/Alt+F4/Cmd+Q (`setPreventClose` makes those a no-op
/// at the window_manager level, no listener needed), so the only way out is
/// [exitApp] - called from the in-app "end shift, then exit" flow, which
/// calls `windowManager.destroy()` directly rather than a close request. No-
/// op on platforms window_manager doesn't support (web, mobile) - this
/// project only ships desktop builds, but `flutter test` runs on the host
/// platform's "native" target too.
class KioskWindowService {
  /// Kiosk lock is on by default (production cash register). Build with
  /// `--dart-define=KIOSK=false` for a normal window: closable with Alt+F4,
  /// taskbar (and its keyboard-layout indicator) visible.
  static const bool kioskEnabled =
      bool.fromEnvironment('KIOSK', defaultValue: true);

  bool get _isSupportedPlatform => Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  Future<void> enterKioskMode() async {
    if (!_isSupportedPlatform || !kioskEnabled) return;
    await windowManager.ensureInitialized();
    await windowManager.setPreventClose(true);
    await windowManager.setFullScreen(true);
    await windowManager.focus();
  }

  /// The deliberate "Выйти" action - bypasses `setPreventClose` entirely
  /// instead of sending a close request that would just be swallowed.
  Future<void> exitApp() async {
    if (!_isSupportedPlatform) {
      exit(0);
    }
    await windowManager.ensureInitialized();
    await windowManager.destroy();
  }
}
