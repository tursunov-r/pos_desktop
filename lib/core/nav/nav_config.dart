/// A single navigation destination gated behind a backend permission string.
class NavEntry {
  const NavEntry({required this.name, required this.label, required this.permission});

  final String name;
  final String label;

  /// The module-permission string this entry requires, matching the keys the
  /// web admin's `Sidebar.vue` checks via `canSee` (e.g. `"pos"`,
  /// `"inventory_revision"`).
  final String permission;
}

/// All navigation entries the desktop app knows about. Later phases append
/// more entries here without touching [visibleNavEntries].
const List<NavEntry> navEntries = [
  NavEntry(name: 'pos', label: 'Касса', permission: 'pos'),
  NavEntry(name: 'inventory_revision', label: 'Ревизия', permission: 'inventory_revision'),
];
