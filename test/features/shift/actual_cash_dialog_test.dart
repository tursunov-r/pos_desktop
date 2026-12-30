import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_desktop/core/format/money.dart';
import 'package:pos_desktop/features/shift/actual_cash_dialog.dart';
import 'package:pos_desktop/features/shift/cash_check.dart';

void main() {
  testWidgets('counted cash: keypad input, confirm pops the amount; cancel pops null', (tester) async {
    double? result = -1;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => result = await askActualCash(context, title: 'Наличные', hint: 'Посчитайте'),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // Nothing entered yet - can't confirm.
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Подтвердить')).onPressed, isNull);
    for (final k in ['1', '2', '5', '0', '.', '5']) {
      await tester.tap(find.byKey(ValueKey('cash-keypad-$k')));
    }
    await tester.pump();
    await tester.tap(find.text('Подтвердить'));
    await tester.pumpAndSettle();
    expect(result, 1250.5);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    expect(result, isNull);
  });

  testWidgets('shows the expected cash, the shortage and the order of that amount, which opens', (tester) async {
    tester.view.physicalSize = const Size(1200, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    int? opened;
    final check = CashCheck.fromRegister({
      'register': {'balance': 20000},
      'transactions': [
        {'type': 'sale', 'payment_method': 'cash', 'amount': 4000, 'reference_id': 77, 'created_at': '2026-12-30 10:00:00'},
      ],
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ActualCashDialog(
          title: 'Наличные',
          hint: 'Посчитайте',
          check: Future.value(check),
          onOpenOrder: (id) => opened = id,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text(formatMoney(20000)), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('actual-cash-field')), '16000');
    await tester.pump();
    expect(find.text('Недостача: ${formatMoney(4000)}'), findsOneWidget);
    expect(find.textContaining('Убедитесь в терминале'), findsOneWidget);
    await tester.tap(find.text('Заказ №77 · ${formatMoney(4000)}'));
    expect(opened, 77);

    await tester.enterText(find.byKey(const ValueKey('actual-cash-field')), '20000');
    await tester.pump();
    expect(find.text('Совпадает с учётом'), findsOneWidget);
    expect(find.textContaining('Убедитесь в терминале'), findsNothing);
  });

  testWidgets('shift start: shows what the previous shift left', (tester) async {
    tester.view.physicalSize = const Size(1200, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final check = CashCheck.fromRegister({
      'register': {'balance': 25000},
      'transactions': [
        {'type': 'recount', 'reference_type': 'admin_shift_end', 'balance_after': 25000, 'created_at': '2026-12-30 18:00:00', 'created_by_admin_name': 'Наталья'},
      ],
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ActualCashDialog(title: 'Наличные', hint: 'Посчитайте', check: Future.value(check), showLastShift: true),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Должно быть по факту прошлой смены:'), findsOneWidget);
    expect(find.text(formatMoney(25000)), findsOneWidget);
    expect(find.textContaining('Наталья'), findsOneWidget);
    // Same as the books -> no second line.
    expect(find.text('По учёту в кассе должно быть:'), findsNothing);

    await tester.enterText(find.byKey(const ValueKey('actual-cash-field')), '24000');
    await tester.pump();
    expect(find.text('Недостача: ${formatMoney(1000)}'), findsOneWidget);
  });
}
