// Progress of a conversion run: how many games are done, and what chdman is
// doing with the current one.

import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../core/models.dart';

class ProgressPanel extends StatelessWidget {
  const ProgressPanel({
    super.key,
    required this.completed,
    required this.total,
    this.finished = false,
    this.currentGameName,
    this.progress,
  });

  /// Games already done (converted, failed or skipped).
  final int completed;

  /// Games in the run, counted when it started.
  final int total;

  /// True once the run ended.
  final bool finished;

  /// Name of the game being converted. Null once every game is done: until
  /// [finished] becomes true the panel then says "Finishing…" (the history
  /// is being saved and the folder scanned again).
  final String? currentGameName;

  /// Latest chdman progress for [currentGameName], or null when chdman has
  /// not reported anything yet.
  final ChdmanProgress? progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Local copies, so Dart knows they cannot change after the null checks.
    final gameName = currentGameName;
    final progress = this.progress;

    final String title;
    if (finished) {
      title = 'Finished';
    } else if (gameName == null) {
      title = 'Finishing…';
    } else {
      title = 'Overall progress';
    }

    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            _LabelRow(
              left: title,
              leftStyle: theme.textTheme.titleSmall,
              right: '$completed of $total games',
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: total == 0 ? 0.0 : completed / total,
            ),
            if (gameName != null) ...[
              const SizedBox(height: 16),
              _LabelRow(left: gameName, right: _stepLabel(progress)),
              const SizedBox(height: 8),
              // No value (null) makes the bar animate: chdman has started
              // but has not printed a percentage yet.
              LinearProgressIndicator(
                value: progress == null ? null : progress.percent / 100,
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// "Compressing 45.3%", "Verifying 12.0%", or "Starting…".
  static String _stepLabel(ChdmanProgress? progress) {
    if (progress == null) return 'Starting…';
    final step = switch (progress.phase) {
      ChdmanPhase.compressing => 'Compressing',
      ChdmanPhase.verifying => 'Verifying',
    };
    return '$step ${formatPercent(progress.percent)}';
  }
}

/// A text on the left and a shorter one on the right, on one line.
///
/// The right text takes the room it needs, but never more than half of the
/// row; the left text gets the rest. On a narrow window both are shortened
/// with "…" instead of overflowing.
class _LabelRow extends StatelessWidget {
  const _LabelRow({required this.left, required this.right, this.leftStyle});

  final String left;
  final String right;
  final TextStyle? leftStyle;

  @override
  Widget build(BuildContext context) {
    // LayoutBuilder tells how wide the row is.
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          Expanded(
            child: Text(
              left,
              style: leftStyle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 16),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth / 2),
            child: Text(
              right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
