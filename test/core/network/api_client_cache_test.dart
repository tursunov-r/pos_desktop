import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_desktop/core/auth/credential_store.dart';
import 'package:pos_desktop/core/db/app_database.dart';
import 'package:pos_desktop/core/db/local_store.dart';
import 'package:pos_desktop/core/network/api_client.dart';

class _Storage implements SecureStorageLike {
  final _d = <String, String>{};
  @override
  Future<void> write({required String key, required String? value}) async =>
      value == null ? _d.remove(key) : _d[key] = value;
  @override
  Future<String?> read({required String key}) async => _d[key];
  @override
  Future<void> delete({required String key}) async => _d.remove(key);
  @override
  Future<void> deleteAll() async => _d.clear();
}

class _Server implements HttpClientAdapter {
  bool down = false;
  int calls = 0;
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? s, Future<void>? c) async {
    calls++;
    if (down) throw DioException(requestOptions: o, type: DioExceptionType.connectionError);
    return ResponseBody.fromString(jsonEncode({'balance': 500, 'path': o.path}), 200,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]});
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late AppDatabase db;
  late _Server server;
  late ApiClient api;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    server = _Server();
    final dio = Dio(BaseOptions(baseUrl: 'https://x.test'))..httpClientAdapter = server;
    api = ApiClient(
      dio: dio,
      credentialStore: CredentialStore(secureStorage: _Storage(), iterations: 1, memoryPowerOf2: 8),
      responseCache: LocalStore(db),
    );
  });
  tearDown(() => db.close());

  test('reads are kept locally and shown (marked) when the server is unreachable', () async {
    final online = await api.get<Map<String, dynamic>>('/admin/cash-register/warehouse/3');
    expect(online.data!['balance'], 500);
    expect(ApiClient.cachedAt(online.data), isNull);

    server.down = true;
    final offline = await api.get<Map<String, dynamic>>('/admin/cash-register/warehouse/3');
    expect(offline.data!['balance'], 500);
    expect(ApiClient.cachedAt(offline.data), isNotNull);
  });

  test('query parameters are part of the key; never-fetched reads still fail', () async {
    await api.get<dynamic>('/admin/dashboard/warehouse-finance/3', queryParameters: {'period': 'today'});
    server.down = true;
    await api.get<dynamic>('/admin/dashboard/warehouse-finance/3', queryParameters: {'period': 'today'});
    expect(
      () => api.get<dynamic>('/admin/dashboard/warehouse-finance/3', queryParameters: {'period': 'month'}),
      throwsA(isA<DioException>()),
    );
  });

  test('the cart is never served from the local copy (it has its own offline flow)', () async {
    await api.get<dynamic>('/admin/pos/cart');
    server.down = true;
    expect(() => api.get<dynamic>('/admin/pos/cart'), throwsA(isA<DioException>()));
  });
}
