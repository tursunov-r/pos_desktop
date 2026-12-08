import 'package:material_ui/material_ui.dart';
import 'package:pos_desktop/core/connectivity/connectivity_service.dart';
import 'package:pos_desktop/core/db/app_database.dart';
import 'package:pos_desktop/core/nav/nav_config.dart';
import 'package:pos_desktop/core/nav/permission_filter.dart';
import 'package:pos_desktop/core/network/api_client.dart';
import 'package:pos_desktop/features/pos/pos_repository.dart';
import 'package:pos_desktop/features/pos/pos_screen.dart';
import 'package:pos_desktop/features/sync/needs_attention_banner.dart';
import 'package:pos_desktop/features/sync/sync_engine.dart';

/// Renders the nav entries granted by [permissions] and routes to the real
/// screens (`PosScreen` for `'pos'`; stock-revision selection UI for
/// `'inventory_revision'` doesn't exist in this plan — see the placeholder
/// below). [permissions] is a plain constructor parameter for now; it will
/// be sourced from app-wide session state once a richer session flow exists.
class NavShell extends StatefulWidget {
  const NavShell({
    super.key,
    required this.permissions,
    required this.apiClient,
    required this.db,
    required this.connectivityService,
    required this.syncEngine,
  });

  final List<String> permissions;
  final ApiClient apiClient;
  final AppDatabase db;
  final ConnectivityService connectivityService;
  final SyncEngine syncEngine;

  @override
  State<NavShell> createState() => _NavShellState();
}

class _NavShellState extends State<NavShell> {
  int _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    final entries = visibleNavEntries(widget.permissions);
    if (entries.isEmpty) {
      return Scaffold(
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
      body: Column(
        children: [
          NeedsAttentionBanner(
            needsAttentionCount: widget.syncEngine.needsAttentionCount,
            onTap: _showAffectedSales,
          ),
          Expanded(
            child: Row(
              children: [
                NavigationRail(
                  selectedIndex: selectedIndex,
                  onDestinationSelected: (index) => setState(() => _selectedIndex = index),
                  destinations: [
                    for (final entry in entries)
                      NavigationRailDestination(
                        icon: const Icon(Icons.circle_outlined),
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

  Widget _screenFor(NavEntry entry) {
    switch (entry.name) {
      case 'pos':
        return PosScreen(
          repository: PosRepository(apiClient: widget.apiClient, db: widget.db),
          connectivityService: widget.connectivityService,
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
