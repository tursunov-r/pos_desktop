import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_desktop/features/sync/needs_attention_banner.dart';

void main() {
  testWidgets('shows count and red styling when needsAttentionCount > 0', (tester) async {
    final controller = StreamController<int>();
    addTearDown(controller.close);

    await tester.pumpWidget(
      MaterialApp(home: NeedsAttentionBanner(needsAttentionCount: controller.stream)),
    );

    controller.add(2);
    await tester.pump();

    expect(find.textContaining('2'), findsOneWidget);
    final container = tester.widget<Container>(
      find.ancestor(of: find.textContaining('2'), matching: find.byType(Container)).first,
    );
    expect((container.color ?? (container.decoration as BoxDecoration).color), Colors.red.shade100);
  });

  testWidgets('renders nothing when count is 0', (tester) async {
    final controller = StreamController<int>();
    addTearDown(controller.close);

    await tester.pumpWidget(
      MaterialApp(home: NeedsAttentionBanner(needsAttentionCount: controller.stream)),
    );

    controller.add(0);
    await tester.pump();

    expect(find.byType(SizedBox), findsWidgets);
    expect(find.textContaining('позициям'), findsNothing);
  });

  testWidgets('renders nothing before the stream has emitted', (tester) async {
    final controller = StreamController<int>();
    addTearDown(controller.close);

    await tester.pumpWidget(
      MaterialApp(home: NeedsAttentionBanner(needsAttentionCount: controller.stream)),
    );
    await tester.pump();

    expect(find.textContaining('позициям'), findsNothing);
  });
}
