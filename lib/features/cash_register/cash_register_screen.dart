import 'package:material_ui/material_ui.dart';

import '../../core/format/money.dart';
import '../../core/network/api_client.dart';
import '../shift/shift_repository.dart' show apiErrorMessage;
import 'cash_register_repository.dart';

double? _parseAmount(String v) => double.tryParse(v.replaceAll(RegExp(r'\s'), '').replaceAll(',', '.'));

String _money(dynamic v) => v is num ? formatMoney(v) : '${v ?? '—'}';

const _withdrawalCategories = ['инкассация', 'другое'];
const _periods = {
  'today': 'Сегодня',
  'yesterday': 'Вчера',
  'week': 'Текущая неделя',
  'month': 'Текущий месяц',
  'year': 'Текущий год',
};
const _typeLabels = {'sale': 'Продажа', 'refund': 'Возврат', 'recount': 'Пересчёт', 'withdrawal': 'Списание', 'payout': 'Выплата', 'deposit': 'Внос наличных'};
/// «Списание (инкассация)» - withdrawals carry their category (a real
/// column since the backend change, docs section 2).
String transactionTitle(Map<String, dynamic> txn) {
  final type = '${_typeLabels[txn['type']] ?? txn['type']}';
  final category = txn['category']?.toString().trim();
  return txn['type'] == 'withdrawal' && category != null && category.isNotEmpty ? '$type ($category)' : type;
}

/// The reason without the category prefix older records were written with
/// («инкассация: …»), since the category is now shown in the title.
String? transactionReason(Map<String, dynamic> txn) {
  var reason = (txn['reason'] ?? txn['note'])?.toString().trim();
  final category = txn['category']?.toString().trim();
  if (reason == null || reason.isEmpty) return null;
  if (category != null && category.isNotEmpty && reason.toLowerCase().startsWith(category.toLowerCase())) {
    reason = reason.substring(category.length).replaceFirst(RegExp(r'^[\s:—–-]+'), '').trim();
  }
  return reason.isEmpty ? null : reason;
}

/// Approved withdrawals (pending requests aren't counted; per the backend
/// rule not an expense): split into инкассация / другое when the report has
/// the split (docs 14.2), otherwise the single total.
List<(String, dynamic)> withdrawalStats(Map<String, dynamic> report) {
  if (report.containsKey('withdrawal_inkassatsiya') || report.containsKey('withdrawal_other')) {
    return [
      ('Инкассация (одобрено)', report['withdrawal_inkassatsiya'] ?? 0),
      ('Другие выдачи (одобрено)', report['withdrawal_other'] ?? 0),
    ];
  }
  return [('Инкассация (одобрено)', report['other_withdrawals'])];
}

const _statusLabels = {'completed': 'Выполнено', 'pending': 'В ожидании', 'approved': 'Одобрено', 'rejected': 'Отклонено'};
// Every register transaction tracks physical cash EXCEPT a card sale
// (logged only for visibility, never affects balance) - green/blue so cash
// vs. card reads at a glance, same convention as the web admin.
const _paymentMethodLabels = {'cash': 'Наличные', 'card': 'Картой'};
const _paymentMethodColors = {'cash': Colors.green, 'card': Colors.blue};

/// The terminal's own cash register (whichever warehouse the admin's
/// current shift is pinned to) with its finance report, recount and
/// withdrawal-request actions - desktop counterpart of admin_mobile's
/// CashRegisterScreen "mine" view. Unlike the mobile/web admin, this
/// project has no warehouse-browsing screen yet to open an arbitrary
/// warehouse's register from - only "mine" is wired up here.
class CashRegisterScreen extends StatefulWidget {
  const CashRegisterScreen({super.key, required this.repository});

  final CashRegisterRepository repository;

  @override
  State<CashRegisterScreen> createState() => _CashRegisterScreenState();
}

class _CashRegisterScreenState extends State<CashRegisterScreen> {
  String? _ownerType;
  int? _ownerId;
  Map<String, dynamic>? _registerData;
  Map<String, dynamic>? _financeReport;
  String _period = 'today';
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Shown from the local copy (no connection)? Then: when it was fetched.
  DateTime? _offlineSince() => ApiClient.cachedAt(_registerData) ?? ApiClient.cachedAt(_financeReport);

  static String _stamp(DateTime at) {
    final t = at.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(t.day)}.${two(t.month)} ${two(t.hour)}:${two(t.minute)}';
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final key = await widget.repository.myRegisterKey();
      _ownerType = key['owner_type'] as String;
      _ownerId = key['owner_id'] as int?;
      if (_ownerId == null) {
        if (!mounted) return;
        setState(() => _error = 'Начните смену на складе, чтобы открыть кассу');
        return;
      }
      final registerData = await widget.repository.getRegister(_ownerType!, _ownerId!);
      final financeReport = await widget.repository.warehouseFinanceReport(_ownerId!, period: _period);
      if (!mounted) return;
      setState(() {
        _registerData = registerData;
        _financeReport = financeReport;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = apiErrorMessage(e, 'Не удалось загрузить кассу'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _recount() async {
    final controller = TextEditingController();
    final noteController = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Пересчёт кассы'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: controller,
              decoration: const InputDecoration(labelText: 'Фактический остаток'),
              keyboardType: TextInputType.number,
            ),
            TextField(controller: noteController, decoration: const InputDecoration(labelText: 'Комментарий')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Сохранить')),
        ],
      ),
    );
    if (confirmed != true) return;
    final newBalance = _parseAmount(controller.text);
    if (newBalance == null || newBalance < 0) {
      setState(() => _error = 'Введите фактический остаток');
      return;
    }
    try {
      final result = await widget.repository.recount(_ownerType!, _ownerId!, newBalance, noteController.text);
      await _load();
      if (!mounted) return;
      final isShortage = result['is_shortage'] == true;
      final difference = (result['difference'] as num?) ?? 0;
      final verdict = isShortage
          ? 'Недостача: ${_money(result['shortage_amount'])}'
          : difference > 0
              ? 'Излишек: ${_money(difference)}'
              : 'Остаток совпал, расхождений нет';
      // Same "было / стало" the web shows for recounts and withdrawals.
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Пересчёт сохранён'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Было: ${_money(result['previous_balance'])}', style: const TextStyle(fontSize: 16)),
              Text('Стало: ${_money(result['new_balance'])}', style: const TextStyle(fontSize: 16)),
              const SizedBox(height: 8),
              Text(
                verdict,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: isShortage ? Colors.red.shade700 : null,
                ),
              ),
            ],
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = apiErrorMessage(e, 'Не удалось выполнить пересчёт'));
    }
  }

  Future<void> _requestWithdrawal() async {
    final amountController = TextEditingController();
    final commentController = TextEditingController();
    String category = _withdrawalCategories.first;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Запросить выдачу'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: amountController,
                decoration: const InputDecoration(labelText: 'Сумма'),
                keyboardType: TextInputType.number,
              ),
              DropdownButtonFormField<String>(
                initialValue: category,
                decoration: const InputDecoration(labelText: 'Категория'),
                items: _withdrawalCategories.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
                onChanged: (v) => setDialogState(() => category = v ?? category),
              ),
              TextField(
                controller: commentController,
                decoration: InputDecoration(
                  labelText: category == 'другое' ? 'Комментарий (обязательно)' : 'Комментарий',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Отмена')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Запросить')),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    final amount = _parseAmount(amountController.text);
    if (amount == null || amount <= 0) {
      setState(() => _error = 'Введите сумму выдачи');
      return;
    }
    // Backend rule: category "другое" must say what the money is for.
    if (category == 'другое' && commentController.text.trim().isEmpty) {
      setState(() => _error = 'Для категории «другое» нужен комментарий');
      return;
    }
    try {
      await widget.repository.requestWithdrawal(_ownerType!, _ownerId!, amount, category, commentController.text);
      if (!mounted) return;
      setState(() => _error = null);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Запрос на выдачу отправлен — ждёт подтверждения старшим администратором')),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = apiErrorMessage(e, 'Не удалось отправить запрос'));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Касса склада')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
                  if (_offlineSince() case final at?)
                    Container(
                      margin: const EdgeInsets.only(bottom: 16),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.orange.shade50,
                        border: Border.all(color: Colors.orange.shade300),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.cloud_off, color: Colors.orange.shade800),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Нет связи с сервером — показаны сохранённые данные на ${_stamp(at)}. '
                              'Пересчёт и выдача станут доступны, когда связь вернётся.',
                              style: TextStyle(color: Colors.orange.shade900),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (_financeReport != null) ..._buildFinanceSection(),
                  if (_registerData != null) ...[
                    Text(
                      'Баланс: ${_money(_registerData!['register']['balance'])}',
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        OutlinedButton(onPressed: _recount, child: const Text('Пересчёт')),
                        const SizedBox(width: 8),
                        OutlinedButton(onPressed: _requestWithdrawal, child: const Text('Выдача')),
                      ],
                    ),
                    const Divider(height: 24),
                    const Text('Последние операции', style: TextStyle(fontWeight: FontWeight.bold)),
                    for (final txn in (_registerData!['transactions'] as List).cast<Map<String, dynamic>>())
                      ListTile(
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${transactionTitle(txn)}: ${_money(txn['amount'])} '
                                '(${_statusLabels[txn['status']] ?? txn['status']})',
                              ),
                            ),
                            if (txn['payment_method'] != null)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: (_paymentMethodColors[txn['payment_method']] ?? Colors.grey).withValues(alpha: 0.12),
                                  border: Border.all(color: _paymentMethodColors[txn['payment_method']] ?? Colors.grey),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  _paymentMethodLabels[txn['payment_method']] ?? txn['payment_method'].toString(),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: _paymentMethodColors[txn['payment_method']] ?? Colors.grey,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        subtitle: Text([
                          if (txn['created_by_admin_name'] != null) 'Внёс: ${txn['created_by_admin_name']}',
                          if (txn['decided_by_admin_name'] != null) 'Решил: ${txn['decided_by_admin_name']}',
                          if (transactionReason(txn) != null) transactionReason(txn)!,
                        ].join(' · ')),
                        trailing: Text(txn['balance_after'] == null ? '' : _money(txn['balance_after'])),
                      ),
                  ],
                ],
              ),
            ),
    );
  }

  List<Widget> _buildFinanceSection() {
    final report = _financeReport!;
    Widget stat(String label, dynamic value, {bool money = true}) => SizedBox(
          width: 170,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                Text(money ? _money(value) : '${value ?? '—'}',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        );
    return [
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text('Финансы склада «${report['warehouse_name']}»', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          DropdownButton<String>(
            value: _period,
            items: _periods.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(),
            onChanged: (v) {
              if (v == null) return;
              setState(() => _period = v);
              _load();
            },
          ),
        ],
      ),
      Wrap(
        children: [
          stat('Наличными', report['cash_total']),
          stat('Картой', report['card_total']),
          if ((report['online_total'] as num? ?? 0) > 0) stat('Онлайн-заказы', report['online_total']),
          stat('Выручка', report['revenue']),
          // Cost of goods and net profit are deliberately not shown on the
          // cashier terminal - management-only figures.
          stat('Зарплата выплачена', report['wages_paid']),
          ...withdrawalStats(report).map((e) => stat(e.$1, e.$2)),
          stat('Заказов', report['order_count'], money: false),
        ],
      ),
      const Divider(height: 24),
    ];
  }
}
