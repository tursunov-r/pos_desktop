import 'dart:io';

// window_manager 0.7's default export moved to a `nativeapi`-based rewrite;
// `legacy.dart` keeps the 0.5.x `windowManager` singleton API this file uses
// (ensureInitialized/setFullScreen/focus/destroy).
import 'package:window_manager/legacy.dart';

import '../config/app_config.dart';

/// Kiosk mode: the window opens fullscreen (no title bar / taskbar). Alt+F4
/// still closes the app on purpose - the operator must be able to get out
/// without the in-app flow. Nothing is lost: offline data lives in the local
/// database and is synced on the next start. No-
/// op on platforms window_manager doesn't support (web, mobile) - this
/// project only ships desktop builds, but `flutter test` runs on the host
/// platform's "native" target too.
class KioskWindowService {
  /// Kiosk (fullscreen) is on by default (production cash register). Build
  /// with `--dart-define=KIOSK=false` for a normal resizable window with the
  /// taskbar (and its keyboard-layout indicator) visible.
  static const bool kioskEnabled =
      bool.fromEnvironment('KIOSK', defaultValue: true);

  bool get _isSupportedPlatform => Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  Future<void> enterKioskMode() async {
    if (!_isSupportedPlatform) return;
    if (isTestBuild) {
      await windowManager.ensureInitialized();
      await windowManager.setTitle('Domikosha POS — ТЕСТ ($apiBaseUrl)');
    }
    if (!kioskEnabled) return;
    await windowManager.ensureInitialized();
    await windowManager.setFullScreen(true);
    await windowManager.focus();
  }

  /// The in-app "Выйти" action.
  Future<void> exitApp() async {
    if (!_isSupportedPlatform) {
      exit(0);
    }
    await windowManager.ensureInitialized();
    await windowManager.destroy();
  }
}
