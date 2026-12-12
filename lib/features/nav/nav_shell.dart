import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:pos_desktop/core/auth/auth_repository.dart';
import 'package:pos_desktop/core/connectivity/connectivity_service.dart';
import 'package:pos_desktop/core/db/app_database.dart';
import 'package:pos_desktop/core/nav/nav_config.dart';
import 'package:pos_desktop/core/nav/permission_filter.dart';
import 'package:pos_desktop/core/network/api_client.dart';
import 'package:pos_desktop/features/cash_register/cash_register_repository.dart';
import 'package:pos_desktop/features/cash_register/cash_register_screen.dart';
import 'package:pos_desktop/features/pos/pos_repository.dart';
import 'package:pos_desktop/features/pos/pos_return_dialog.dart';
import 'package:pos_desktop/features/pos/pos_screen.dart';
import 'package:pos_desktop/features/printer_settings/printer_settings_dialog.dart';
import 'package:pos_desktop/features/receipt/receipt_printer_service.dart';
import 'package:pos_desktop/features/shift/shift_bar.dart';
import 'package:pos_desktop/features/shift/shift_repository.dart';
import 'package:pos_desktop/features/sync/needs_attention_banner.dart';
import 'package:pos_desktop/features/sync/sync_engine.dart';
import 'package:pos_desktop/features/sync/sync_status_button.dart';
import 'package:pos_desktop/core/db/local_store.dart';

/// Renders the nav entries granted by [permissions] and routes to the real
/// screens (`PosScreen` for `'pos'`; stock-revision selection UI for
/// `'inventory_revision'` doesn't exist in this plan — see the placeholder
/// below). [permissions] is a plain constructor parameter for now; it will
/// be sourced from app-wide session state once a richer session flow exists.
class NavShell extends StatefulWidget {
  const NavShell({
    super.key,
    required this.permissions,
    this.warehouseIds = const [],
    this.adminName,
    this.adminId,
    required this.apiClient,
    required this.db,
    required this.connectivityService,
    required this.syncEngine,
    required this.authRepository,
    required this.receiptPrinterService,
    required this.onLoggedOut,
    required this.onSwitchEmployee,
  });

  final List<String> permissions;

  /// Warehouses the admin is pinned to (empty = unrestricted).
  final List<int> warehouseIds;

  /// The logged-in admin's name - shown as "Продавец" on the POS screen.
  final String? adminName;

  /// The logged-in admin - offline shift events/sales are recorded under it.
  final int? adminId;
  final ApiClient apiClient;
  final AppDatabase db;
  final ConnectivityService connectivityService;
  final SyncEngine syncEngine;
  final AuthRepository authRepository;
  final ReceiptPrinterService receiptPrinterService;

  /// Signals the composition root (`main.dart`'s `_MyAppState`) to drop back
  /// to the account picker after ending the shift (full backend logout) —
  /// `NavShell` has no other way to reach the session state that owns that
  /// branching.
  final VoidCallback onLoggedOut;

  /// Drops back to the account picker WITHOUT logging out - the current
  /// admin's backend session/shift stays open, another admin just takes
  /// over the terminal and re-authenticates with their own PIN.
  final VoidCallback onSwitchEmployee;

  @override
  State<NavShell> createState() => _NavShellState();
}

/// The logout action's actual logic, pulled out of `_NavShellState` so it's
/// testable with a plain `test()` — a widget test that pumps `NavShell`
/// subscribes `NeedsAttentionBanner` to a real drift `.watch()` stream via
/// `SyncEngine`, which hangs this project's `flutter test` at teardown (a
/// sqlite3-FFI/`testWidgets` interaction, reproduced with zero plan-specific
/// code involved — not a bug in this feature).
@visibleForTesting
Future<void> performLogout(AuthRepository authRepository, VoidCallback onLoggedOut) async {
  await authRepository.logout();
  onLoggedOut();
}

class _NavShellState extends State<NavShell> {
  int _selectedIndex = 0;
  late final LocalStore _store = LocalStore(widget.db);
  late final ShiftController _shiftController = ShiftController(
    repository: ShiftRepository(apiClient: widget.apiClient),
    syncEngine: widget.syncEngine,
    store: _store,
    connectivity: widget.connectivityService,
    adminId: widget.adminId,
  );

  @override
  void dispose() {
    _shiftController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final entries = visibleNavEntries(widget.permissions);
    if (entries.isEmpty) {
      return Scaffold(
        appBar: _buildAppBar(),
        body: Column(
          children: [
            NeedsAttentionBanner(
              needsAttentionCount: widget.syncEngine.needsAttentionCount,
              onTap: _showAffectedSales,
            ),
            const Expanded(child: Center(child: Text('TODO'))),
          ],
        ),
      );
    }

    final selectedIndex = _selectedIndex.clamp(0, entries.length - 1);

    return Scaffold(
      appBar: _buildAppBar(),
      body: Column(
        children: [
          ShiftBar(controller: _shiftController, warehouseIds: widget.warehouseIds),
          NeedsAttentionBanner(
            needsAttentionCount: widget.syncEngine.needsAttentionCount,
            onTap: _showAffectedSales,
          ),
          Expanded(
            child: Row(
              children: [
                NavigationRail(
                  trailing: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: SyncStatusButton(syncEngine: widget.syncEngine),
                  ),
                  selectedIndex: selectedIndex,
                  onDestinationSelected: (index) => setState(() => _selectedIndex = index),
                  destinations: [
                    for (final entry in entries)
                      NavigationRailDestination(
                        icon: Icon(entry.icon),
                        label: Text(entry.label),
                      ),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(
                  child: _screenFor(entries[selectedIndex]),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  AppBar _buildAppBar() {
    return AppBar(
      title: const Text('POS'),
      actions: [
        IconButton(
          icon: const Icon(Icons.assignment_return),
          tooltip: 'Возврат',
          onPressed: _openReturnDialog,
        ),
        IconButton(
          icon: const Icon(Icons.point_of_sale),
          tooltip: 'Касса склада',
          onPressed: _openCashRegister,
        ),
        IconButton(
          icon: const Icon(Icons.print),
          tooltip: 'Настройки принтера',
          onPressed: _openPrinterSettings,
        ),
        IconButton(
          icon: const Icon(Icons.switch_account),
          tooltip: 'Сменить сотрудника',
          onPressed: widget.onSwitchEmployee,
        ),
        IconButton(
          icon: const Icon(Icons.logout),
          tooltip: 'Выйти из аккаунта',
          onPressed: _confirmEndShift,
        ),
      ],
    );
  }

  Future<void> _confirmEndShift() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Выйти из аккаунта?'),
        content: const Text('Сессия будет закрыта, понадобится повторный вход. '
            'Смена при этом не завершается — для этого есть кнопка «Завершить смену».'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Выйти')),
        ],
      ),
    );
    if (confirmed == true) await _logout();
  }

  Future<void> _logout() => performLogout(widget.authRepository, widget.onLoggedOut);

  void _openCashRegister() {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => CashRegisterScreen(repository: CashRegisterRepository(apiClient: widget.apiClient)),
    ));
  }

  void _openReturnDialog() {
    showDialog<void>(
      context: context,
      builder: (context) => PosReturnDialog(
        repository: PosRepository(apiClient: widget.apiClient, db: widget.db),
      ),
    );
  }

  void _openPrinterSettings() {
    showDialog<void>(
      context: context,
      builder: (context) => PrinterSettingsDialog(receiptPrinterService: widget.receiptPrinterService),
    );
  }

  Widget _screenFor(NavEntry entry) {
    switch (entry.name) {
      case 'pos':
        return PosScreen(
          repository: PosRepository(apiClient: widget.apiClient, db: widget.db),
          connectivityService: widget.connectivityService,
          receiptPrinterService: widget.receiptPrinterService,
          shiftController: _shiftController,
          sellerName: widget.adminName,
          adminId: widget.adminId,
          store: _store,
          onSaleCompleted: (offline) =>
              offline ? unawaited(widget.syncEngine.syncNow()) : widget.syncEngine.refreshCatalogSoon(),
        );
      case 'inventory_revision':
        // No revision-creation/selection UI exists in this plan (Tasks 17/18
        // scoped it out — RevisionScreen needs a revisionId with no source
        // here). This is a known, intentional gap, not an oversight.
        return const Center(child: Text('Выбор ревизии ещё не реализован'));
      default:
        return const Center(child: Text('TODO'));
    }
  }

  /// Minimal affected-lines view: lists the synced order ids flagged
  /// needsAttention. `OutboxSale` doesn't carry per-line detail beyond its
  /// raw payload, so this stays a basic id list rather than a full product
  /// breakdown.
  Future<void> _showAffectedSales() async {
    final rows = await (widget.db.select(widget.db.outboxSale)
          ..where((t) => t.needsAttention.equals(true)))
        .get();
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Заказы с отрицательным остатком'),
        content: SizedBox(
          width: 300,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final row in rows) ListTile(title: Text('Заказ №${row.orderId}')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Закрыть')),
        ],
      ),
    );
  }
}
