import 'package:flutter_test/flutter_test.dart';
import 'package:pos_desktop/core/printer/cp866.dart';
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
      expect(lines.any((l) => l.contains('2026-12-09') && l.contains('14:30')), isTrue);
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

  group('buildReceiptBytes', () {
    test('ends with the ESC/POS full-cut command', () {
      final bytes = buildReceiptBytes(data, paperWidthMm: 58);
      expect(bytes.sublist(bytes.length - 3), [0x1D, 0x56, 0x00]);
    });

    test('encodes the shop name as CP866, matching encodeCp866 directly', () {
      final bytes = buildReceiptBytes(data, paperWidthMm: 58);
      final expectedNameBytes = encodeCp866(data.shopName);
      // The encoded name must appear somewhere in the byte stream exactly
      // as encodeCp866 would produce it - proves the formatter doesn't
      // send raw UTF-8 Cyrillic (which prints as garbage on CP866 printers).
      final text = bytes.toList();
      bool containsSubsequence(List<int> haystack, List<int> needle) {
        for (var i = 0; i <= haystack.length - needle.length; i++) {
          if (haystack.sublist(i, i + needle.length).toList().toString() == needle.toString()) return true;
        }
        return false;
      }

      expect(containsSubsequence(text, expectedNameBytes), isTrue);
    });

    test('uses 32 chars/line for 58mm and 48 for 80mm paper (narrower divider on 58mm)', () {
      final narrow = buildReceiptBytes(data, paperWidthMm: 58);
      final wide = buildReceiptBytes(data, paperWidthMm: 80);
      // A divider line of dashes is part of the output; count of '-'
      // (0x2D) bytes differs because the divider width tracks the paper.
      int dashCount(List<int> bytes) => bytes.where((b) => b == 0x2D).length;
      expect(dashCount(wide), greaterThan(dashCount(narrow)));
    });
  });
}
