import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../core/auth/credential_store.dart';
import '../../core/network/api_client.dart';
import '../../core/printer/printer_backend.dart';
import '../shift/shift_repository.dart';
import 'payout_slip_formatter.dart';
import 'receipt_data.dart';
import 'receipt_formatter.dart';

const _defaultPaperWidths = [58, 80];

const _keyPrinterName = 'pos_printer_name';
const _keyPaperWidthMm = 'pos_printer_paper_width_mm';
const _keyShopConfigCache = 'pos_shop_config_cache';

class PrinterSettings {
  const PrinterSettings({required this.printerName, required this.paperWidthMm});
  final String printerName;
  final int paperWidthMm;
}

/// Owns everything receipt-printing needs: the device-local printer choice
/// (which OS printer, which paper width — set once via the settings
/// dialog), the shop identity shown on every receipt (fetched from the
/// server's public config and cached so it's still available offline),
/// and the actual print action. [PosScreen] only ever calls [printReceipt]
/// with the sale's own data — it doesn't need to know where the shop name
/// or printer choice come from.
class ReceiptPrinterService {
  ReceiptPrinterService({
    required ApiClient apiClient,
    PrinterBackend? printerBackend,
    SecureStorageLike? secureStorage,
  })  : _apiClient = apiClient,
        _printerBackend = printerBackend ?? defaultPrinterBackend,
        _secureStorage = secureStorage ?? FlutterSecureStorageAdapter(FlutterSecureStorage());

  final ApiClient _apiClient;
  final PrinterBackend _printerBackend;
  final SecureStorageLike _secureStorage;

  List<Printer> listPrinters() => _printerBackend.listPrinters();

  Future<void> savePrinterSettings({required String printerName, required int paperWidthMm}) async {
    await _secureStorage.write(key: _keyPrinterName, value: printerName);
    await _secureStorage.write(key: _keyPaperWidthMm, value: paperWidthMm.toString());
  }

  Future<PrinterSettings?> loadPrinterSettings() async {
    final name = await _secureStorage.read(key: _keyPrinterName);
    final widthStr = await _secureStorage.read(key: _keyPaperWidthMm);
    if (name == null || widthStr == null) return null;
    return PrinterSettings(printerName: name, paperWidthMm: int.parse(widthStr));
  }

  /// Fetches the public `/config` endpoint (shop name/address/phone under
  /// `general`, allowed paper widths under `pos_receipt_settings`) and
  /// caches the raw response locally so it's still readable offline.
  /// Call this once per online session (e.g. right after login), the same
  /// way `CatalogSyncService` is refreshed.
  Future<void> refreshShopConfig() async {
    final response = await _apiClient.get<Map<String, dynamic>>('/config');
    await _secureStorage.write(key: _keyShopConfigCache, value: jsonEncode(response.data));
  }

  Future<Map<String, dynamic>> _cachedShopConfig() async {
    final cached = await _secureStorage.read(key: _keyShopConfigCache);
    if (cached == null) return {};
    return jsonDecode(cached) as Map<String, dynamic>;
  }

  Future<List<int>> availablePaperWidths() async {
    final config = await _cachedShopConfig();
    final receiptSettings = config['pos_receipt_settings'] as Map<String, dynamic>?;
    final widths = receiptSettings?['paper_widths_mm'] as List?;
    if (widths == null || widths.isEmpty) return _defaultPaperWidths;
    return widths.map((w) => (w as num).toInt()).toList();
  }

  /// Builds a [ReceiptData] from the sale's own numbers plus the cached
  /// shop identity, then sends it to the configured printer. Returns
  /// `false` (never throws) when no printer is configured yet or the
  /// print itself fails — a receipt-printing problem must never block or
  /// roll back a sale that's already been placed/queued.
  Future<bool> printReceipt({
    required List<ReceiptLine> items,
    double? cartSubtotal,
    double itemDiscount = 0,
    double extDiscount = 0,
    double couponDiscount = 0,
    required double total,
    required String paymentMethod,
    double? cashAmount,
    double? cardAmount,
    double? paidAmount,
    double? changeAmount,
    required String receiptNumber,
    DateTime? timestamp,
    String? cashierName,
    String? orderNumber,
  }) async {
    final settings = await loadPrinterSettings();
    if (settings == null) return false;

    final config = await _cachedShopConfig();
    final general = config['general'] as Map<String, dynamic>?;

    final data = ReceiptData(
      shopName: (general?['site_name'] as String?) ?? (general?['company_name'] as String?) ?? 'Магазин',
      shopAddress: general?['shop_address'] as String?,
      shopPhone: general?['company_phone'] as String?,
      items: items,
      cartSubtotal: cartSubtotal,
      itemDiscount: itemDiscount,
      extDiscount: extDiscount,
      couponDiscount: couponDiscount,
      total: total,
      paymentMethod: paymentMethod,
      cashAmount: cashAmount,
      cardAmount: cardAmount,
      paidAmount: paidAmount,
      changeAmount: changeAmount,
      receiptNumber: receiptNumber,
      timestamp: timestamp ?? DateTime.now(),
      cashierName: cashierName,
      orderNumber: orderNumber,
    );

    try {
      final bytes = await buildReceiptBytes(data, paperWidthMm: settings.paperWidthMm);
      return await _printerBackend.printRaw(settings.printerName, bytes, docName: 'Чек №$receiptNumber');
    } catch (_) {
      return false;
    }
  }

  /// Prints the seller's payout slip («расписка»: wage, commission by order,
  /// penalties, signature lines). Like [printReceipt], returns `false`
  /// instead of throwing when no printer is set up or printing fails.
  Future<bool> printPayoutSlip({
    required ShiftPayout payout,
    String? cashierName,
    String? warehouseName,
    DateTime? timestamp,
    bool offline = false,
  }) async {
    final settings = await loadPrinterSettings();
    if (settings == null) return false;
    final config = await _cachedShopConfig();
    final general = config['general'] as Map<String, dynamic>?;
    final data = PayoutSlipData(
      payout: payout,
      shopName: (general?['site_name'] as String?) ?? (general?['company_name'] as String?) ?? 'Магазин',
      timestamp: timestamp ?? DateTime.now(),
      cashierName: cashierName,
      warehouseName: warehouseName,
      offline: offline,
    );
    try {
      final bytes = await buildPayoutSlipBytes(data, paperWidthMm: settings.paperWidthMm);
      return await _printerBackend.printRaw(settings.printerName, bytes, docName: 'Расчёт зарплаты');
    } catch (_) {
      return false;
    }
  }
}
