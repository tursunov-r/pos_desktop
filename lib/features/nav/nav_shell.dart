import 'package:material_ui/material_ui.dart';
import 'package:pos_desktop/core/nav/nav_config.dart';
import 'package:pos_desktop/core/nav/permission_filter.dart';

/// Renders the nav entries granted by [permissions] and routes to a
/// placeholder screen when tapped. `PosScreen`/`RevisionScreen` don't exist
/// yet (built in Tasks 15-18) — Task 20 swaps these placeholders for the
/// real screens. [permissions] is a plain constructor parameter for now;
/// it will be sourced from app-wide session state once the login/session
/// flow (built in a later task) exists.
class NavShell extends StatefulWidget {
  const NavShell({super.key, required this.permissions});

  final List<String> permissions;

  @override
  State<NavShell> createState() => _NavShellState();
}

class _NavShellState extends State<NavShell> {
  int _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    final entries = visibleNavEntries(widget.permissions);
    if (entries.isEmpty) {
      return const Scaffold(body: Center(child: Text('TODO')));
    }

    final selectedIndex = _selectedIndex.clamp(0, entries.length - 1);

    return Scaffold(
      body: Row(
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
    );
  }

  Widget _screenFor(NavEntry entry) {
    // Placeholder until Task 20 wires in the real screens from Tasks 15-18.
    return const Center(child: Text('TODO'));
  }
}
