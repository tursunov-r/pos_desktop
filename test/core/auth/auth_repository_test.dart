import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_desktop/core/auth/auth_repository.dart';
import 'package:pos_desktop/core/auth/credential_store.dart';

/// Hand-written fake transport: returns a canned success response, or throws
/// a connectionError [DioException], depending on [failWithConnectionError].
class FakeHttpClientAdapter implements HttpClientAdapter {
  FakeHttpClientAdapter({required this.failWithConnectionError, this.responseBody});

  final bool failWithConnectionError;
  final Map<String, dynamic>? responseBody;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (failWithConnectionError) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
        error: 'Failed host lookup',
      );
    }
    return ResponseBody.fromString(
      jsonEncode(responseBody),
      200,
      headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
    );
  }

  @override
  void close({bool force = false}) {}
}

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

Dio _dioWith(HttpClientAdapter adapter) {
  final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'));
  dio.httpClientAdapter = adapter;
  return dio;
}

void main() {
  test('login() succeeds online and saves credentials for later offline use', () async {
    final credentialStore = CredentialStore(secureStorage: FakeSecureStorage(), iterations: 1, memoryPowerOf2: 8);
    final dio = _dioWith(FakeHttpClientAdapter(
      failWithConnectionError: false,
      responseBody: {
        'access_token': 'at',
        'refresh_token': 'rt',
        'token_type': 'bearer',
        'admin': {'id': 1, 'permissions': ['pos', 'refund']},
      },
    ));
    final repository = AuthRepository(dio: dio, credentialStore: credentialStore);

    final result = await repository.login('admin@example.com', 'correct-password');

    expect(result.success, true);
    expect(result.permissions, ['pos', 'refund']);
    expect(await credentialStore.verifyOffline('correct-password'), true);
  });

  test('login() falls back to offline verification on a connection error', () async {
    final credentialStore = CredentialStore(secureStorage: FakeSecureStorage(), iterations: 1, memoryPowerOf2: 8);
    await credentialStore.saveAfterOnlineLogin(
      adminId: 1,
      password: 'correct-password',
      permissions: ['pos'],
      refreshToken: 'rt',
    );
    final dio = _dioWith(FakeHttpClientAdapter(failWithConnectionError: true));
    final repository = AuthRepository(dio: dio, credentialStore: credentialStore);

    final matching = await repository.login('admin@example.com', 'correct-password');
    expect(matching.success, true);
    expect(matching.offline, true);

    final mismatching = await repository.login('admin@example.com', 'wrong-password');
    expect(mismatching.success, false);
  });
}
