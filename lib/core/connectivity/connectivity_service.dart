import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

import '../diagnostics/app_log.dart';

/// The subset of [Connectivity]'s API that [ConnectivityService] needs.
///
/// [Connectivity] itself is a singleton with only a factory constructor and
/// a private named one, so it can't be subclassed or faked directly. Defined
/// separately so tests can inject an in-memory fake instead of the real
/// platform-channel-backed connectivity checks.
abstract class ConnectivitySource {
  Future<List<ConnectivityResult>> checkConnectivity();
  Stream<List<ConnectivityResult>> get onConnectivityChanged;
}

class _ConnectivityPlusAdapter implements ConnectivitySource {
  _ConnectivityPlusAdapter(this._connectivity);

  final Connectivity _connectivity;

  @override
  Future<List<ConnectivityResult>> checkConnectivity() =>
      _connectivity.checkConnectivity();

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      _connectivity.onConnectivityChanged;
}

/// "Online" = a network interface is up AND the backend actually answers.
///
/// A connected Wi-Fi with no route to the server (or the server being down)
/// must count as offline too, otherwise every screen just fails with
/// errors instead of switching to its offline path. The API client reports
/// every request's outcome via [reportServerReachable]; while the server is
/// marked unreachable, [serverProbe] is retried in the background and the
/// first success flips the service back online (emitting on [onlineStream],
/// which is what kicks off the outbox sync).
class ConnectivityService {
  ConnectivityService({
    ConnectivitySource? connectivitySource,
    this.serverProbe,
    this.probeInterval = const Duration(seconds: 15),
  }) : _source = connectivitySource ?? _ConnectivityPlusAdapter(Connectivity());

  final ConnectivitySource _source;

  /// Cheap request that succeeds iff the backend is reachable. Null (tests)
  /// = only the network interface is considered.
  final Future<bool> Function()? serverProbe;
  final Duration probeInterval;

  bool _serverReachable = true;
  bool _interfaceUp = true;
  DateTime? _lastProbeAt;
  Timer? _probeTimer;
  StreamSubscription<List<ConnectivityResult>>? _sourceSub;
  late final StreamController<bool> _controller = StreamController<bool>.broadcast(
    onListen: () {
      _sourceSub ??= _source.onConnectivityChanged.listen((results) {
        _interfaceUp = _isUp(results);
        if (_interfaceUp && !_serverReachable) unawaited(_probe());
        _controller.add(_interfaceUp && _serverReachable);
      });
    },
  );

  bool get serverReachable => _serverReachable;

  Stream<bool> get onlineStream => _controller.stream;

  Future<bool> isOnlineNow() async {
    _interfaceUp = _isUp(await _source.checkConnectivity());
    if (!_interfaceUp) return false;
    if (!_serverReachable &&
        serverProbe != null &&
        (_lastProbeAt == null || DateTime.now().difference(_lastProbeAt!) > const Duration(seconds: 5))) {
      await _probe();
    }
    return _serverReachable;
  }

  /// Called by the API client after every request: a response of any kind
  /// means the server is there; a connection error/timeout means it isn't.
  void reportServerReachable(bool reachable) {
    if (reachable == _serverReachable) return;
    _serverReachable = reachable;
    AppLog.log(reachable ? 'server reachable' : 'server unreachable');
    if (reachable) {
      _probeTimer?.cancel();
      _probeTimer = null;
    } else if (serverProbe != null) {
      _probeTimer ??= Timer.periodic(probeInterval, (_) => _probe());
    }
    if (_controller.hasListener) _controller.add(_interfaceUp && reachable);
  }

  Future<void> _probe() async {
    final probe = serverProbe;
    if (probe == null) return;
    _lastProbeAt = DateTime.now();
    bool ok;
    try {
      ok = await probe();
    } catch (_) {
      ok = false;
    }
    reportServerReachable(ok);
  }

  void dispose() {
    _probeTimer?.cancel();
    _sourceSub?.cancel();
    _controller.close();
  }

  bool _isUp(List<ConnectivityResult> results) =>
      results.any((result) => result != ConnectivityResult.none);
}
