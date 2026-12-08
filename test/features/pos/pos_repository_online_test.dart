import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_desktop/core/auth/credential_store.dart';
import 'package:pos_desktop/core/network/api_client.dart';
import 'package:pos_desktop/features/pos/pos_repository.dart';

/// Hand-written fake transport that records the last request it served and
/// returns a canned success response. Mirrors the pattern used in
/// test/features/catalog/catalog_sync_service_test.dart (no mocking library
/// in this repo).
class FakeHttpClientAdapter implements HttpClientAdapter {
  FakeHttpClientAdapter(this.responseBody);

  final Map<String, dynamic> responseBody;
  RequestOptions? lastRequest;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastRequest = options;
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

({ApiClient client, FakeHttpClientAdapter adapter}) _apiClientReturning(
  Map<String, dynamic> responseBody,
) {
  final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'));
  final adapter = FakeHttpClientAdapter(responseBody);
  dio.httpClientAdapter = adapter;
  final credentialStore = CredentialStore(
    secureStorage: FakeSecureStorage(),
    iterations: 1,
    memoryPowerOf2: 8,
  );
  return (client: ApiClient(dio: dio, credentialStore: credentialStore), adapter: adapter);
}

void main() {
  test('searchProduct() calls GET /admin/pos/search-product with the query and maps products', () async {
    final fake = _apiClientReturning({
      'products': [
        {
          'id': 1,
          'name': 'Widget',
          'code': 'SKU-1',
          'thumbnail': 'widget.jpg',
          'unit_price': 9.99,
          'current_stock': 42,
          'tax': 1.5,
          'tax_model': 'percent',
          'variation': null,
        },
      ],
      'total': 1,
      'current_page': 1,
      'per_page': 20,
    });
    final repository = PosRepository(apiClient: fake.client);

    final products = await repository.searchProduct('999999');

    expect(fake.adapter.lastRequest!.path, '/admin/pos/search-product');
    expect(fake.adapter.lastRequest!.queryParameters, {
      'search': '999999',
      'page': 1,
      'limit': 20,
    });
    expect(products, hasLength(1));
    expect(products.single.id, 1);
    expect(products.single.name, 'Widget');
    expect(products.single.code, 'SKU-1');
    expect(products.single.thumbnail, 'widget.jpg');
    expect(products.single.unitPrice, 9.99);
    expect(products.single.currentStock, 42);
    expect(products.single.tax, 1.5);
    expect(products.single.taxModel, 'percent');
    expect(products.single.variation, isNull);
  });
}
