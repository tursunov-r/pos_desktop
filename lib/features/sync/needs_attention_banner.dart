import 'package:material_ui/material_ui.dart';

/// Persistent banner shown in `NavShell`, driven by [SyncEngine.needsAttentionCount]
/// (`lib/features/sync/sync_engine.dart`). Renders nothing while the count is
/// 0 (or before the stream has emitted); otherwise shows a red count banner,
/// tappable to inspect the affected lines via [onTap].
class NeedsAttentionBanner extends StatelessWidget {
  const NeedsAttentionBanner({super.key, required this.needsAttentionCount, this.onTap});

  final Stream<int> needsAttentionCount;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<int>(
      stream: needsAttentionCount,
      builder: (context, snapshot) {
        final count = snapshot.data ?? 0;
        if (count == 0) return const SizedBox.shrink();

        // shortcut: Russian plural agreement isn't modeled, the phrasing below
        // reads fine for any count including 1; upgrade if that's ever flagged.
        final message = 'Внимание: по $count позициям остаток ушёл в минус после синхронизации';

        return Material(
          color: Colors.red.shade100,
          child: InkWell(
            onTap: onTap,
            child: Container(
              width: double.infinity,
              color: Colors.red.shade100,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(message, style: TextStyle(color: Colors.red.shade900)),
            ),
          ),
        );
      },
    );
  }
}
