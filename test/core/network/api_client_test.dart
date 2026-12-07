import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_desktop/core/auth/credential_store.dart';
import 'package:pos_desktop/core/network/api_client.dart';

/// Fake secure storage — same in-memory style used by the auth tests.
class FakeSecureStorage implements SecureStorageLike {
  final Map<String, String> _data = {};

  @override
  Future<void> write({required String key, required String? value}) async {
    if (value == null) {
      _data.remove(key);
    } else {
      _data[key] = value;
    }
  }

  @override
  Future<String?> read({required String key}) async => _data[key];

  @override
  Future<void> delete({required String key}) async => _data.remove(key);

  @override
  Future<void> deleteAll() async => _data.clear();
}

/// Hand-written fake transport returning one canned [ResponseBody] per call,
/// in order, keyed by request path. Mirrors the style of
/// `FakeHttpClientAdapter` in `auth_repository_test.dart`, extended to script
/// different responses for different endpoints (needed here because the
/// refresh interceptor calls a second endpoint mid-request).
class ScriptedHttpClientAdapter implements HttpClientAdapter {
  ScriptedHttpClientAdapter(this._responsesByPath);

  /// Path -> queue of (statusCode, body) pairs consumed in call order.
  final Map<String, List<(int, Map<String, dynamic>)>> _responsesByPath;
  final List<String> requestedPaths = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requestedPaths.add(options.path);
    final queue = _responsesByPath[options.path];
    if (queue == null || queue.isEmpty) {
      throw StateError('No scripted response left for ${options.path}');
    }
    final (statusCode, body) = queue.removeAt(0);
    return ResponseBody.fromString(
      jsonEncode(body),
      statusCode,
      headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
    );
  }

  @override
  void close({bool force = false}) {}
}

Dio _dioWith(HttpClientAdapter adapter) {
  final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'));
  dio.httpClientAdapter = adapter;
  return dio;
}

void main() {
  test(
      'on a 401, ApiClient refreshes the token once and retries the original request, '
      'returning the success response', () async {
    final credentialStore = CredentialStore(secureStorage: FakeSecureStorage(), iterations: 1, memoryPowerOf2: 8);
    await credentialStore.saveAfterOnlineLogin(
      adminId: 1,
      password: 'correct-password',
      permissions: ['pos'],
      refreshToken: 'stale-refresh-token',
    );
    final adapter = ScriptedHttpClientAdapter({
      '/orders': [
        (401, {'message': 'Unauthenticated.'}),
        (200, {'orders': []}),
      ],
      '/admin/auth/refresh': [
        (200, {'access_token': 'new-access-token', 'refresh_token': 'new-refresh-token'}),
      ],
    });
    final dio = _dioWith(adapter);
    final apiClient = ApiClient(dio: dio, credentialStore: credentialStore);
    apiClient.setAccessToken('stale-access-token');

    final response = await apiClient.get<Map<String, dynamic>>('/orders');

    expect(response.statusCode, 200);
    expect(response.data, {'orders': []});
    expect(adapter.requestedPaths.where((p) => p == '/admin/auth/refresh').length, 1);
    expect(adapter.requestedPaths.where((p) => p == '/orders').length, 2);
    expect(await credentialStore.cachedRefreshToken(), 'new-refresh-token');
  });

  test('when refresh itself fails, the original 401 surfaces to the caller', () async {
    final credentialStore = CredentialStore(secureStorage: FakeSecureStorage(), iterations: 1, memoryPowerOf2: 8);
    await credentialStore.saveAfterOnlineLogin(
      adminId: 1,
      password: 'correct-password',
      permissions: ['pos'],
      refreshToken: 'stale-refresh-token',
    );
    final adapter = ScriptedHttpClientAdapter({
      '/orders': [
        (401, {'message': 'Unauthenticated.'}),
      ],
      '/admin/auth/refresh': [
        (401, {'message': 'Invalid refresh token.'}),
      ],
    });
    final dio = _dioWith(adapter);
    final apiClient = ApiClient(dio: dio, credentialStore: credentialStore);
    apiClient.setAccessToken('stale-access-token');

    await expectLater(
      apiClient.get<Map<String, dynamic>>('/orders'),
      throwsA(isA<DioException>().having((e) => e.response?.statusCode, 'statusCode', 401)),
    );
    expect(adapter.requestedPaths.where((p) => p == '/admin/auth/refresh').length, 1);
  });
}
