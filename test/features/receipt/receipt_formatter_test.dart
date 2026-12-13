import 'package:flutter_test/flutter_test.dart';
import 'package:pos_desktop/features/receipt/receipt_data.dart';
import 'package:pos_desktop/features/receipt/receipt_formatter.dart';

void main() {
  final data = ReceiptData(
    shopName: 'Магазин Домикоша',
    shopAddress: 'ул. Пушкина, 1',
    shopPhone: '+998901234567',
    items: const [
      ReceiptLine(name: 'Молоко 1л', quantity: 2, unitPrice: 15.0),
      ReceiptLine(name: 'Хлеб', quantity: 1, unitPrice: 7.5),
    ],
    itemDiscount: 2.5,
    total: 35.0,
    paymentMethod: 'cash_on_delivery',
    receiptNumber: '1042',
    timestamp: DateTime(2026, 12, 9, 14, 30),
  );

  group('buildReceiptLines', () {
    test('includes shop name, address, phone', () {
      final lines = buildReceiptLines(data, charsPerLine: 32);
      expect(lines, contains('Магазин Домикоша'));
      expect(lines, contains('ул. Пушкина, 1'));
      expect(lines, contains('+998901234567'));
    });

    test('includes every item with quantity, unit price and line total', () {
      final lines = buildReceiptLines(data, charsPerLine: 32);
      expect(lines.any((l) => l.contains('Молоко 1л')), isTrue);
      expect(lines.any((l) => l.contains('2') && l.contains('15.00') && l.contains('30.00')), isTrue);
      expect(lines.any((l) => l.contains('Хлеб')), isTrue);
      expect(lines.any((l) => l.contains('7.50')), isTrue);
    });

    test('includes discount and total', () {
      final lines = buildReceiptLines(data, charsPerLine: 32);
      expect(lines.any((l) => l.startsWith('Скидка на товары:') && l.contains('2.50')), isTrue);
      expect(lines.any((l) => l.contains('Итого') && l.contains('35.00')), isTrue);
    });

    test('prints item / receipt / coupon discounts as separate rows, only when non-zero', () {
      final lines = buildReceiptLines(
        ReceiptData(
          shopName: 'S',
          items: data.items,
          cartSubtotal: 37.5,
          extDiscount: 3,
          couponDiscount: 2,
          total: 32.5,
          paymentMethod: 'card_terminal',
          cardAmount: 32.5,
          receiptNumber: '1',
          timestamp: data.timestamp,
        ),
        charsPerLine: 32,
      );
      expect(lines.any((l) => l.startsWith('Подытог:') && l.endsWith('37.50')), isTrue);
      expect(lines.any((l) => l.startsWith('Скидка на товары')), isFalse);
      expect(lines.any((l) => l.startsWith('Скидка на чек:') && l.endsWith('3.00')), isTrue);
      expect(lines.any((l) => l.startsWith('Купон:') && l.endsWith('2.00')), isTrue);
      expect(lines, contains('Оплата: картой'));
      // Pure card: nothing about cash at all.
      expect(lines.any((l) => l.contains('Получено') || l.contains('Сдача')), isFalse);
    });

    test('includes the receipt number and timestamp', () {
      final lines = buildReceiptLines(data, charsPerLine: 32);
      expect(lines.any((l) => l.contains('1042')), isTrue);
      expect(lines.any((l) => l.contains('09.12.2026') && l.contains('14:30') && l.contains('Чек №1042')), isTrue);
    });

    test('shows the translated payment method', () {
      final lines = buildReceiptLines(data, charsPerLine: 32);
      expect(lines, contains('Оплата: наличными'));
    });

    test('for a mixed payment, shows both the cash and card shares, not the combined total', () {
      final mixed = ReceiptData(
        shopName: data.shopName,
        items: data.items,
        total: data.total,
        paymentMethod: 'mixed',
        cashAmount: 20.0,
        cardAmount: 15.0,
        receiptNumber: data.receiptNumber,
        timestamp: data.timestamp,
      );
      final lines = buildReceiptLines(mixed, charsPerLine: 32);
      expect(lines, contains('Оплата: смешанная'));
      expect(lines.any((l) => l.startsWith('Наличными:') && l.endsWith('20.00')), isTrue);
      expect(lines.any((l) => l.startsWith('Картой:') && l.endsWith('15.00')), isTrue);
    });

    test('shows change only when change was given', () {
      final withChange = ReceiptData(
        shopName: data.shopName,
        items: data.items,
        total: data.total,
        paymentMethod: 'cash_on_delivery',
        cashAmount: 35.0,
        paidAmount: 40.0,
        changeAmount: 5.0,
        receiptNumber: data.receiptNumber,
        timestamp: data.timestamp,
      );
      final lines = buildReceiptLines(withChange, charsPerLine: 32);
      expect(lines.any((l) => l.startsWith('Получено наличными:') && l.endsWith('40.00')), isTrue);
      expect(lines.any((l) => l.startsWith('Сдача:') && l.endsWith('5.00')), isTrue);

      final noChange = buildReceiptLines(data, charsPerLine: 32);
      expect(noChange.any((l) => l.contains('Сдача')), isFalse);
    });
  });

  group('cashier', () {
    test('prints the cashier under the receipt number, only when known', () {
      final withCashier = ReceiptData(
        shopName: 'S',
        items: data.items,
        total: data.total,
        paymentMethod: 'card_terminal',
        receiptNumber: '7',
        timestamp: data.timestamp,
        cashierName: 'Людмила',
      );
      final lines = buildReceiptLines(withCashier, charsPerLine: 32);
      final i = lines.indexWhere((l) => l.contains('Чек №7'));
      expect(lines[i + 1], 'Кассир: Людмила');
      expect(buildReceiptLines(data, charsPerLine: 32).any((l) => l.startsWith('Кассир')), isFalse);
    });

    test('order number line only when the server number is known', () {
      final withOrder = ReceiptData(
        shopName: 'S',
        items: data.items,
        total: data.total,
        paymentMethod: 'card_terminal',
        receiptNumber: '12',
        timestamp: data.timestamp,
        orderNumber: '4567',
      );
      final lines = buildReceiptLines(withOrder, charsPerLine: 32);
      expect(lines, contains('Заказ №4567'));
      expect(lines.any((l) => l.contains('Чек №12')), isTrue);
      expect(lines.any((l) => l.toLowerCase().contains('офлайн')), isFalse);
      expect(buildReceiptLines(data, charsPerLine: 32).any((l) => l.startsWith('Заказ №')), isFalse);
    });
  });

  group('layout', () {
    test('every line fits the paper width; long names wrap by words', () {
      final long = ReceiptData(
        shopName: 'Domikosha.kz',
        items: const [
          ReceiptLine(
            name: 'Конструктор «Город» большой набор с фигурками',
            quantity: 2,
            unitPrice: 2250,
            originalPrice: 2500,
            discountPercent: 10,
          ),
        ],
        total: 4500,
        paymentMethod: 'cash_on_delivery',
        receiptNumber: 'OFF-7F3A21',
        timestamp: data.timestamp,
      );
      for (final cols in [32, 48]) {
        final lines = buildReceiptLines(long, charsPerLine: cols);
        expect(lines.every((l) => l.length <= cols), isTrue, reason: lines.join('\n'));
      }
      final lines = buildReceiptLines(long, charsPerLine: 32);
      expect(lines, containsAll(['Конструктор «Город» большой', 'набор с фигурками']));
      expect(lines, contains('  скидка 10% (было 2500.00)'));
      expect(lines.any((l) => l.startsWith('  2 x 2250.00') && l.endsWith('4500.00')), isTrue);
    });

    test('wrapText keeps the indent and cuts words longer than a line', () {
      expect(wrapText('  aaa bbb ccc', 9), ['  aaa bbb', '  ccc']);
      expect(wrapText('abcdefghij', 4), ['abcd', 'efgh', 'ij']);
    });
  });

  group('buildReceiptBytes (raster)', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    test('prints the receipt as a GS v 0 image of the printable width, then feeds and cuts', () async {
      for (final (mm, dots) in [(58, 384), (80, 576)]) {
        final bytes = await buildReceiptBytes(data, paperWidthMm: mm);
        expect(bytes.sublist(0, 2), [0x1B, 0x40]);
        final gs = _indexOf(bytes, [0x1D, 0x76, 0x30, 0x00]);
        expect(gs, greaterThan(0));
        expect(bytes[gs + 4] | (bytes[gs + 5] << 8), dots ~/ 8);
        expect(bytes.sublist(bytes.length - 3), [0x1D, 0x56, 0x00]);
      }
    });

    test('the image has black dots (text actually drawn)', () async {
      final bitmap = await renderReceiptBitmap(data, paperWidthMm: 58);
      expect(bitmap.width, 384);
      expect(bitmap.bits.any((b) => b != 0), isTrue);
    });
  });
}

int _indexOf(List<int> hay, List<int> needle) {
  for (var i = 0; i + needle.length <= hay.length; i++) {
    var ok = true;
    for (var j = 0; j < needle.length; j++) {
      if (hay[i + j] != needle[j]) {
        ok = false;
        break;
      }
    }
    if (ok) return i;
  }
  return -1;
}
