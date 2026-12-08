import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_desktop/core/auth/credential_store.dart';
import 'package:pos_desktop/core/network/api_client.dart';
import 'package:pos_desktop/core/printer/printer_backend.dart';
import 'package:pos_desktop/features/receipt/receipt_data.dart';
import 'package:pos_desktop/features/receipt/receipt_printer_service.dart';

/// Hand-written fake transport — same pattern as the other repository
/// tests in this repo (no mocking library).
class FakeHttpClientAdapter implements HttpClientAdapter {
  FakeHttpClientAdapter(this.responseBody, {this.shouldFail = false});

  final Map<String, dynamic> responseBody;
  bool shouldFail;
  RequestOptions? lastRequest;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastRequest = options;
    if (shouldFail) {
      throw DioException(requestOptions: options, type: DioExceptionType.connectionError);
    }
    return ResponseBody.fromString(jsonEncode(responseBody), 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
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

class FakePrinterBackend implements PrinterBackend {
  List<Printer> printersToReturn = const [];
  String? lastPrinterName;
  Uint8List? lastData;
  bool printRawResult = true;
  int printRawCallCount = 0;

  @override
  List<Printer> listPrinters() => printersToReturn;

  @override
  Future<bool> printRaw(String printerName, Uint8List data, {String docName = 'Receipt'}) async {
    printRawCallCount++;
    lastPrinterName = printerName;
    lastData = data;
    return printRawResult;
  }
}

ApiClient _apiClientReturning(Map<String, dynamic> body, {bool shouldFail = false}) {
  final dio = Dio(BaseOptions(baseUrl: 'http://test'));
  dio.httpClientAdapter = FakeHttpClientAdapter(body, shouldFail: shouldFail);
  return ApiClient(
    dio: dio,
    credentialStore: CredentialStore(secureStorage: FakeSecureStorage(), iterations: 1, memoryPowerOf2: 8),
  );
}

void main() {
  group('printer settings persistence', () {
    test('loadPrinterSettings returns null before anything is saved', () async {
      final service = ReceiptPrinterService(
        apiClient: _apiClientReturning({}),
        secureStorage: FakeSecureStorage(),
        printerBackend: FakePrinterBackend(),
      );
      expect(await service.loadPrinterSettings(), isNull);
    });

    test('savePrinterSettings then loadPrinterSettings round-trips printer name and paper width', () async {
      final service = ReceiptPrinterService(
        apiClient: _apiClientReturning({}),
        secureStorage: FakeSecureStorage(),
        printerBackend: FakePrinterBackend(),
      );
      await service.savePrinterSettings(printerName: 'XP-58', paperWidthMm: 58);
      final loaded = await service.loadPrinterSettings();
      expect(loaded!.printerName, 'XP-58');
      expect(loaded.paperWidthMm, 58);
    });
  });

  group('availablePaperWidths', () {
    test('falls back to [58, 80] when nothing is configured server-side or cached', () async {
      final service = ReceiptPrinterService(
        apiClient: _apiClientReturning({}, shouldFail: true),
        secureStorage: FakeSecureStorage(),
        printerBackend: FakePrinterBackend(),
      );
      expect(await service.availablePaperWidths(), [58, 80]);
    });

    test('uses the server-configured list after refreshShopConfig()', () async {
      final service = ReceiptPrinterService(
        apiClient: _apiClientReturning({
          'pos_receipt_settings': {'paper_widths_mm': [58, 72, 80]},
          'general': {'site_name': 'Домикоша'},
        }),
        secureStorage: FakeSecureStorage(),
        printerBackend: FakePrinterBackend(),
      );
      await service.refreshShopConfig();
      expect(await service.availablePaperWidths(), [58, 72, 80]);
    });

    test('uses the last cached list when offline after a prior successful refresh', () async {
      final secureStorage = FakeSecureStorage();
      final onlineService = ReceiptPrinterService(
        apiClient: _apiClientReturning({
          'pos_receipt_settings': {'paper_widths_mm': [80]},
          'general': {'site_name': 'Домикоша'},
        }),
        secureStorage: secureStorage,
        printerBackend: FakePrinterBackend(),
      );
      await onlineService.refreshShopConfig();

      final offlineService = ReceiptPrinterService(
        apiClient: _apiClientReturning({}, shouldFail: true),
        secureStorage: secureStorage, // same storage, simulating the next app run
        printerBackend: FakePrinterBackend(),
      );
      expect(await offlineService.availablePaperWidths(), [80]);
    });
  });

  group('printReceipt', () {
    final sampleItems = const [ReceiptLine(name: 'Молоко', quantity: 1, unitPrice: 15.0)];

    test('returns false and does not call the printer backend when no printer is configured', () async {
      final backend = FakePrinterBackend();
      final service = ReceiptPrinterService(
        apiClient: _apiClientReturning({}),
        secureStorage: FakeSecureStorage(),
        printerBackend: backend,
      );
      final result = await service.printReceipt(
        items: sampleItems,
        discount: 0,
        total: 15.0,
        paymentMethod: 'cash_on_delivery',
        receiptNumber: '1',
      );
      expect(result, isFalse);
      expect(backend.printRawCallCount, 0);
    });

    test('sends raw bytes to the configured printer once settings exist', () async {
      final backend = FakePrinterBackend();
      final secureStorage = FakeSecureStorage();
      final service = ReceiptPrinterService(
        apiClient: _apiClientReturning({'general': {'site_name': 'Домикоша'}}),
        secureStorage: secureStorage,
        printerBackend: backend,
      );
      await service.refreshShopConfig();
      await service.savePrinterSettings(printerName: 'XP-58', paperWidthMm: 58);

      final result = await service.printReceipt(
        items: sampleItems,
        discount: 0,
        total: 15.0,
        paymentMethod: 'cash_on_delivery',
        receiptNumber: '1',
      );

      expect(result, isTrue);
      expect(backend.printRawCallCount, 1);
      expect(backend.lastPrinterName, 'XP-58');
      expect(backend.lastData, isNotNull);
      expect(backend.lastData!.isNotEmpty, isTrue);
    });

    test('a printer backend failure is caught and returns false rather than throwing', () async {
      final backend = FakePrinterBackend()..printRawResult = false;
      final service = ReceiptPrinterService(
        apiClient: _apiClientReturning({}),
        secureStorage: FakeSecureStorage(),
        printerBackend: backend,
      );
      await service.savePrinterSettings(printerName: 'XP-58', paperWidthMm: 58);

      final result = await service.printReceipt(
        items: sampleItems,
        discount: 0,
        total: 15.0,
        paymentMethod: 'cash_on_delivery',
        receiptNumber: '1',
      );
      expect(result, isFalse);
    });
  });
}
