import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_desktop/core/connectivity/connectivity_service.dart';

/// Fake implementation of [ConnectivitySource] for tests — avoids touching
/// the real connectivity_plus platform channel.
class FakeConnectivitySource implements ConnectivitySource {
  FakeConnectivitySource(this._initial);

  List<ConnectivityResult> _initial;
  final _controller = StreamController<List<ConnectivityResult>>.broadcast();

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async => _initial;

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      _controller.stream;

  void emit(List<ConnectivityResult> result) {
    _initial = result;
    _controller.add(result);
  }

  void dispose() => _controller.close();
}

void main() {
  test('onlineStream maps connectivity results to true/false in sequence', () async {
    final fake = FakeConnectivitySource([ConnectivityResult.wifi]);
    final service = ConnectivityService(connectivitySource: fake);

    final events = <bool>[];
    final subscription = service.onlineStream.listen(events.add);

    fake.emit([ConnectivityResult.none]);
    fake.emit([ConnectivityResult.mobile]);
    fake.emit([ConnectivityResult.ethernet]);
    fake.emit([ConnectivityResult.none]);

    await Future<void>.delayed(Duration.zero);
    await subscription.cancel();
    fake.dispose();

    expect(events, [false, true, true, false]);
  });

  test('isOnlineNow returns true when any non-none result is present', () async {
    final fake = FakeConnectivitySource([ConnectivityResult.wifi]);
    final service = ConnectivityService(connectivitySource: fake);

    expect(await service.isOnlineNow(), true);
  });

  test('isOnlineNow returns false when the only result is none', () async {
    final fake = FakeConnectivitySource([ConnectivityResult.none]);
    final service = ConnectivityService(connectivitySource: fake);

    expect(await service.isOnlineNow(), false);
  });
}
