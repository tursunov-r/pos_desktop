import 'package:flutter_test/flutter_test.dart';
import 'package:pos_desktop/features/cash_register/cash_register_screen.dart';

void main() {
  test('withdrawal shows its category; the old "category: comment" prefix is not repeated', () {
    final txn = {'type': 'withdrawal', 'category': 'другое', 'reason': 'другое: ремонт двери'};
    expect(transactionTitle(txn), 'Списание (другое)');
    expect(transactionReason(txn), 'ремонт двери');
    expect(transactionReason({'type': 'withdrawal', 'category': 'инкассация', 'reason': 'инкассация'}), isNull);
    expect(transactionTitle({'type': 'sale', 'reason': 'Заказ №5'}), 'Продажа');
    expect(transactionReason({'type': 'sale', 'reason': 'Заказ №5'}), 'Заказ №5');
  });

  test('finance report: инкассация / другое separately when the server splits them', () {
    expect(withdrawalStats({'other_withdrawals': 700, 'withdrawal_inkassatsiya': 500, 'withdrawal_other': 200}),
        [('Инкассация (одобрено)', 500), ('Другие выдачи (одобрено)', 200)]);
    expect(withdrawalStats({'other_withdrawals': 700}), [('Инкассация (одобрено)', 700)]);
  });

  test('deposit and shift recounts read naturally in the history', () {
    expect(transactionTitle({'type': 'deposit'}), 'Внос наличных');
    expect(transactionReason({'type': 'recount', 'note': 'Факт на начало смены'}), 'Факт на начало смены');
  });
}
