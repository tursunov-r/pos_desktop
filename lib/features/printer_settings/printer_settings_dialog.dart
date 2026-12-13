import 'package:material_ui/material_ui.dart';

import '../../core/printer/printer_backend.dart';
import '../receipt/receipt_data.dart';
import '../receipt/receipt_printer_service.dart';

/// Lets the cashier pick which OS-registered printer to use for receipts
/// and which paper width it's loaded with. A per-device, one-time setup
/// step — not shown again automatically once saved.
class PrinterSettingsDialog extends StatefulWidget {
  const PrinterSettingsDialog({super.key, required this.receiptPrinterService});

  final ReceiptPrinterService receiptPrinterService;

  @override
  State<PrinterSettingsDialog> createState() => _PrinterSettingsDialogState();
}

class _PrinterSettingsDialogState extends State<PrinterSettingsDialog> {
  List<Printer> _printers = [];
  List<int> _paperWidths = const [58, 80];
  String? _selectedPrinter;
  int? _selectedPaperWidthMm;
  bool _loading = true;
  bool _saving = false;
  bool _testing = false;
  String? _errorMessage;
  String? _testMessage;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final printers = widget.receiptPrinterService.listPrinters();
    final paperWidths = await widget.receiptPrinterService.availablePaperWidths();
    final existing = await widget.receiptPrinterService.loadPrinterSettings();
    if (!mounted) return;
    setState(() {
      _printers = printers;
      _paperWidths = paperWidths;
      _selectedPrinter = existing?.printerName ?? (printers.isNotEmpty ? printers.first.name : null);
      _selectedPaperWidthMm = existing?.paperWidthMm ?? (paperWidths.isNotEmpty ? paperWidths.first : null);
      _loading = false;
    });
  }

  Future<void> _save() async {
    final printer = _selectedPrinter;
    final width = _selectedPaperWidthMm;
    if (printer == null || width == null) return;
    setState(() => _saving = true);
    try {
      await widget.receiptPrinterService.savePrinterSettings(printerName: printer, paperWidthMm: width);
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Не удалось сохранить настройки принтера');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Saves the current choice and prints a sample receipt with Cyrillic,
  /// «», №, a discount and change - to check the printer without an order.
  Future<void> _testPrint() async {
    final printer = _selectedPrinter;
    final width = _selectedPaperWidthMm;
    if (printer == null || width == null) return;
    setState(() {
      _testing = true;
      _testMessage = null;
      _errorMessage = null;
    });
    try {
      await widget.receiptPrinterService.savePrinterSettings(printerName: printer, paperWidthMm: width);
      final ok = await widget.receiptPrinterService.printReceipt(
        items: const [
          ReceiptLine(name: 'Пробный товар «Кубики АБВ»', quantity: 2, unitPrice: 900, originalPrice: 1000, discountPercent: 10),
          ReceiptLine(name: 'Пакет', quantity: 1, unitPrice: 50),
        ],
        itemDiscount: 200,
        total: 1850,
        paymentMethod: 'cash_on_delivery',
        cashAmount: 1850,
        paidAmount: 2000,
        changeAmount: 150,
        receiptNumber: 'ПРОБА',
        cashierName: 'Иванова Анна',
      );
      if (!mounted) return;
      setState(() => _testMessage = ok
          ? 'Пробный чек отправлен на «$printer». Проверьте, что русский текст читается.'
          : null);
      if (!ok) _errorMessage = 'Принтер не принял чек — проверьте, что он включён, подключён и в нём есть бумага.';
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Настройки принтера чеков'),
      content: SizedBox(
        width: 360,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_printers.isEmpty)
                    const Text(
                      'Принтеры не найдены. Подключите USB-чековый принтер и убедитесь, что он установлен в системе.',
                      style: TextStyle(color: Colors.red),
                    )
                  else
                    DropdownButtonFormField<String>(
                      initialValue: _selectedPrinter,
                      decoration: const InputDecoration(labelText: 'Принтер'),
                      items: [
                        for (final printer in _printers)
                          DropdownMenuItem(value: printer.name, child: Text(printer.name)),
                      ],
                      onChanged: (value) => setState(() => _selectedPrinter = value),
                    ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    initialValue: _selectedPaperWidthMm,
                    decoration: const InputDecoration(labelText: 'Ширина бумаги (мм)'),
                    items: [
                      for (final width in _paperWidths) DropdownMenuItem(value: width, child: Text('$width мм')),
                    ],
                    onChanged: (value) => setState(() => _selectedPaperWidthMm = value),
                  ),
                  if (_errorMessage != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(_errorMessage!, style: const TextStyle(color: Colors.red)),
                    ),
                  if (_testMessage != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(_testMessage!, style: TextStyle(color: Colors.green.shade800)),
                    ),
                ],
              ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Отмена')),
        OutlinedButton.icon(
          onPressed: (_loading || _saving || _testing || _selectedPrinter == null) ? null : _testPrint,
          icon: const Icon(Icons.receipt_long),
          label: Text(_testing ? 'Печать...' : 'Пробная печать'),
        ),
        ElevatedButton(
          onPressed: (_loading || _saving || _selectedPrinter == null) ? null : _save,
          child: Text(_saving ? 'Сохранение...' : 'Сохранить'),
        ),
      ],
    );
  }
}
