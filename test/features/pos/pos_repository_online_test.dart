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

  test('addToCart() calls POST /admin/pos/add-to-cart with product id, variant and quantity', () async {
    final fake = _apiClientReturning({});
    final repository = PosRepository(apiClient: fake.client);

    await repository.addToCart(productId: 7, variant: 'red', quantity: 3);

    expect(fake.adapter.lastRequest!.path, '/admin/pos/add-to-cart');
    expect(fake.adapter.lastRequest!.method, 'POST');
    expect(fake.adapter.lastRequest!.data, {
      'product_id': 7,
      'variant': 'red',
      'quantity': 3,
    });
  });

  test('getCart() calls GET /admin/pos/cart and returns the response body', () async {
    final fake = _apiClientReturning({
      'items': [],
      'total': 0,
    });
    final repository = PosRepository(apiClient: fake.client);

    final cart = await repository.getCart();

    expect(fake.adapter.lastRequest!.path, '/admin/pos/cart');
    expect(fake.adapter.lastRequest!.method, 'GET');
    expect(cart, {'items': [], 'total': 0});
  });

  test('placeOrder() calls POST /admin/pos/order/order-place with payment details', () async {
    final fake = _apiClientReturning({'order_id': 123});
    final repository = PosRepository(apiClient: fake.client);

    final result = await repository.placeOrder(
      paymentMethod: 'card_terminal',
      paidAmount: 50.0,
      changeAmount: 5.0,
    );

    expect(fake.adapter.lastRequest!.path, '/admin/pos/order/order-place');
    expect(fake.adapter.lastRequest!.method, 'POST');
    expect(fake.adapter.lastRequest!.data, {
      'payment_method': 'card_terminal',
      'paid_amount': 50.0,
      'change_amount': 5.0,
    });
    expect(result, {'order_id': 123});
  });

  test('placeOrder() sends cash_amount for a mixed payment', () async {
    final fake = _apiClientReturning({'order_id': 124});
    final repository = PosRepository(apiClient: fake.client);

    await repository.placeOrder(
      paymentMethod: 'mixed',
      paidAmount: 40.0,
      changeAmount: 0,
      cashAmount: 40.0,
    );

    expect(fake.adapter.lastRequest!.data, {
      'payment_method': 'mixed',
      'paid_amount': 40.0,
      'change_amount': 0.0,
      'cash_amount': 40.0,
    });
  });
}
