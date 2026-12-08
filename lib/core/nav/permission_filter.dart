import 'package:pos_desktop/core/nav/nav_config.dart';

/// Mirrors `Sidebar.vue`'s `canSee` membership check: an entry is visible iff
/// its permission is present in [permissions]. No master-admin bypass — the
/// desktop app has no separate master-admin concept beyond the permission
/// list the login call returned.
List<NavEntry> visibleNavEntries(List<String> permissions) =>
    navEntries.where((entry) => permissions.contains(entry.permission)).toList();
