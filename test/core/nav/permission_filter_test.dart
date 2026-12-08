import 'package:flutter_test/flutter_test.dart';
import 'package:pos_desktop/core/nav/permission_filter.dart';

void main() {
  test('visibleNavEntries returns only the POS entry when permission is pos', () {
    final entries = visibleNavEntries(['pos']);

    expect(entries.map((entry) => entry.permission), ['pos']);
  });

  test('visibleNavEntries returns both entries when both permissions granted', () {
    final entries = visibleNavEntries(['pos', 'inventory_revision']);

    expect(
      entries.map((entry) => entry.permission),
      ['pos', 'inventory_revision'],
    );
  });

  test('visibleNavEntries returns no entries when permissions is empty', () {
    final entries = visibleNavEntries([]);

    expect(entries, isEmpty);
  });
}
