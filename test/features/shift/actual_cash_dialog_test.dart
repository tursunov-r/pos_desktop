import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_desktop/features/shift/actual_cash_dialog.dart';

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
}
