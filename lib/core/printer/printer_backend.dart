import 'dart:typed_data';

import 'package:printing_ffi/printing_ffi.dart';

export 'package:printing_ffi/printing_ffi.dart' show Printer;

/// The subset of `PrintingFfi`'s API this app needs — a plain singleton
/// with no interface, so tests can't inject a fake against the real
/// class. Defined separately for the same reason as `ConnectivitySource`:
/// so a hand-written fake can stand in during tests instead of touching
/// the real native plugin.
abstract class PrinterBackend {
  List<Printer> listPrinters();
  Future<bool> printRaw(String printerName, Uint8List data, {String docName = 'Receipt'});
}

class _PrintingFfiBackend implements PrinterBackend {
  @override
  List<Printer> listPrinters() => PrintingFfi.instance.listPrinters();

  @override
  Future<bool> printRaw(String printerName, Uint8List data, {String docName = 'Receipt'}) =>
      PrintingFfi.instance.rawDataToPrinter(printerName, data, docName: docName);
}

final PrinterBackend defaultPrinterBackend = _PrintingFfiBackend();
