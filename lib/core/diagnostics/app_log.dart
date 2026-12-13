import 'dart:async';
import 'dart:io';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Small diagnostics log: %LOCALAPPDATA%\Domikosha POS\logs\app.log (next to
/// the native runner's native.log). Uncaught errors, lifecycle changes,
/// online/offline switches and a heartbeat every 30 s with the number of
/// frames drawn since the previous one - so after a "the app froze" report
/// it shows whether Dart kept running and whether the window kept painting.
class AppLog {
  AppLog._();

  static File? _file;
  static int _frames = 0;
  static Timer? _heartbeat;
  static AppLifecycleListener? _lifecycle;

  static void init() {
    if (!Platform.isWindows) return;
    try {
      final base = Platform.environment['LOCALAPPDATA'];
      if (base == null) return;
      final dir = Directory('$base\\Domikosha POS\\logs')..createSync(recursive: true);
      final file = File('${dir.path}\\app.log');
      if (file.existsSync() && file.lengthSync() > 1024 * 1024) {
        file.renameSync('${dir.path}\\app.old.log');
      }
      _file = File('${dir.path}\\app.log');
    } catch (_) {
      return;
    }
    log('app started');

    final previousFlutterError = FlutterError.onError;
    FlutterError.onError = (details) {
      log('FlutterError: ${details.exceptionAsString()}\n${details.stack}');
      previousFlutterError?.call(details);
    };
    WidgetsBinding.instance.platformDispatcher.onError = (error, stack) {
      log('Uncaught: $error\n$stack');
      return true;
    };
    SchedulerBinding.instance.addTimingsCallback((timings) => _frames += timings.length);
    _lifecycle = AppLifecycleListener(onStateChange: (state) => log('lifecycle: ${state.name}'));
    var last = DateTime.now();
    _heartbeat = Timer.periodic(const Duration(seconds: 30), (_) {
      final now = DateTime.now();
      final gap = now.difference(last).inSeconds;
      last = now;
      // gap >> 30 s = the process was asleep (or Dart was blocked).
      log('heartbeat frames=$_frames${gap > 45 ? ' (gap ${gap}s)' : ''}');
      _frames = 0;
    });
  }

  static void log(String message) {
    final file = _file;
    if (file == null) return;
    try {
      file.writeAsStringSync('${DateTime.now().toIso8601String()}  $message\n', mode: FileMode.append, flush: true);
    } catch (_) {}
  }

  static void dispose() {
    _heartbeat?.cancel();
    _lifecycle?.dispose();
  }
}
