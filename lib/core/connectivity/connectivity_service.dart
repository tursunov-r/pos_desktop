import 'package:connectivity_plus/connectivity_plus.dart';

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

/// Reports whether the device is connected to any network. Any result other
/// than [ConnectivityResult.none] counts as online — this phase doesn't need
/// a real backend-reachability probe beyond that.
class ConnectivityService {
  ConnectivityService({ConnectivitySource? connectivitySource})
      : _source = connectivitySource ?? _ConnectivityPlusAdapter(Connectivity());

  final ConnectivitySource _source;

  Stream<bool> get onlineStream =>
      _source.onConnectivityChanged.map(_isOnline);

  Future<bool> isOnlineNow() async => _isOnline(await _source.checkConnectivity());

  bool _isOnline(List<ConnectivityResult> results) =>
      results.any((result) => result != ConnectivityResult.none);
}
