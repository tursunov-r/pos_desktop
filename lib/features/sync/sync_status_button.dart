import 'package:material_ui/material_ui.dart';

import 'sync_engine.dart';

String _two(int v) => v.toString().padLeft(2, '0');
String _time(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';
String _dateTime(DateTime t) => '${_two(t.day)}.${_two(t.month)} ${_time(t)}';

/// Sync status in the left navigation rail, under "Касса": how many actions
/// are still only on this computer and whether the server is reachable.
/// Tap opens [SyncStatusDialog].
class SyncStatusButton extends StatelessWidget {
  const SyncStatusButton({super.key, required this.syncEngine});

  final SyncEngine syncEngine;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<SyncState>(
      valueListenable: syncEngine.state,
      builder: (context, state, _) => StreamBuilder<int>(
        stream: syncEngine.pendingCount,
        builder: (context, snapshot) {
          final pending = snapshot.data ?? 0;
          final (IconData icon, Color color, String label) = switch (state.phase) {
            SyncPhase.syncing => (Icons.sync, Colors.blue.shade700, 'Отправка…'),
            SyncPhase.offline => (Icons.cloud_off, Colors.orange.shade800, 'Офлайн'),
            SyncPhase.error when pending > 0 => (Icons.sync_problem, Colors.red.shade700, 'Ошибка'),
            _ when pending > 0 => (Icons.cloud_upload_outlined, Colors.orange.shade800, 'Ожидает'),
            _ => (Icons.cloud_done_outlined, Colors.green.shade700, 'Синхр.'),
          };
          return Tooltip(
            message: pending > 0 ? 'Не отправлено на сервер: $pending' : 'Все данные на сервере',
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => showDialog<void>(
                context: context,
                builder: (_) => SyncStatusDialog(syncEngine: syncEngine),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Badge(
                      isLabelVisible: pending > 0,
                      label: Text('$pending'),
                      child: state.phase == SyncPhase.syncing
                          ? SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(strokeWidth: 2.5, color: color),
                            )
                          : Icon(icon, color: color),
                    ),
                    const SizedBox(height: 4),
                    Text(label, style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Details: connection/sync state, last successful sync, last error, and
/// every action still waiting to be sent - plus "Синхронизировать сейчас".
class SyncStatusDialog extends StatefulWidget {
  const SyncStatusDialog({super.key, required this.syncEngine});

  final SyncEngine syncEngine;

  @override
  State<SyncStatusDialog> createState() => _SyncStatusDialogState();
}

class _SyncStatusDialogState extends State<SyncStatusDialog> {
  List<PendingItem>? _items;

  @override
  void initState() {
    super.initState();
    widget.syncEngine.state.addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    widget.syncEngine.state.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload() async {
    final items = await widget.syncEngine.pendingItems();
    if (mounted) setState(() => _items = items);
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.syncEngine.state.value;
    final items = _items;
    final (String headline, Color color) = switch (state.phase) {
      SyncPhase.syncing => ('Идёт отправка данных на сервер…', Colors.blue.shade700),
      SyncPhase.offline => ('Нет связи с сервером — работаем офлайн', Colors.orange.shade800),
      SyncPhase.error => ('Сервер отклонил часть данных', Colors.red.shade700),
      SyncPhase.idle => (
          (items?.isEmpty ?? true) ? 'Все данные отправлены на сервер' : 'Есть неотправленные данные',
          (items?.isEmpty ?? true) ? Colors.green.shade700 : Colors.orange.shade800,
        ),
    };
    return AlertDialog(
      title: const Text('Синхронизация'),
      content: SizedBox(
        width: 560,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(headline, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: color)),
            const SizedBox(height: 6),
            Text(
              state.lastSuccessAt == null
                  ? 'Успешной синхронизации в этом запуске ещё не было'
                  : 'Последняя успешная синхронизация: ${_dateTime(state.lastSuccessAt!)}',
              style: TextStyle(color: Colors.grey.shade700),
            ),
            Text(
              state.dataUpdatedAt == null
                  ? 'Товары, цены и остатки с сервера в этом сеансе ещё не загружались'
                  : 'Товары, цены, остатки и отчёты обновлены: ${_dateTime(state.dataUpdatedAt!)}',
              style: TextStyle(color: Colors.grey.shade700),
            ),
            if (state.lastError != null && state.phase == SyncPhase.error)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Ошибка: ${state.lastError}', style: TextStyle(color: Colors.red.shade700)),
              ),
            const SizedBox(height: 8),
            Text(
              'Всё, что сделано без связи, хранится на этом компьютере (и после перезапуска) '
              'и удаляется отсюда только после того, как сервер это принял. '
              'В обратную сторону касса загружает с сервера товары, цены, остатки склада, '
              'быстрые товары, кассу и отчёт — с ними можно работать без связи.',
              style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
            ),
            const Divider(height: 24),
            if (items == null)
              const Center(child: CircularProgressIndicator())
            else if (items.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(child: Text('Очередь пуста')),
              )
            else ...[
              Text('В очереди: ${items.length}', style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 320),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final item = items[index];
                      return ListTile(
                        dense: true,
                        leading: Icon(switch (item.kind) {
                          'shift' => Icons.schedule,
                          'sale' => Icons.receipt_long,
                          _ => Icons.inventory_2_outlined,
                        }),
                        title: Text(item.title),
                        subtitle: item.error == null
                            ? null
                            : Text(item.error!, style: TextStyle(color: Colors.red.shade700)),
                        trailing: Text(_dateTime(item.at)),
                      );
                    },
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Закрыть')),
        FilledButton.icon(
          onPressed: state.phase == SyncPhase.syncing
              ? null
              : () async {
                  await widget.syncEngine.syncNow();
                  await _reload();
                },
          icon: const Icon(Icons.sync),
          label: const Text('Синхронизировать сейчас'),
        ),
      ],
    );
  }
}
