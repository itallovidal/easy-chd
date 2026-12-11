// Progress of a conversion run: what the run is doing, how many games are
// done, the elapsed and remaining time, and one bar per game being
// converted right now.

import 'package:material_ui/material_ui.dart';

import '../conversion_controller.dart';
import '../core/format.dart';
import '../core/models.dart';

/// What the run is doing, read from the controller (see HomePage). The
/// panel turns it into the title shown above the overall bar.
enum RunStatus {
  /// chdman is running, or the run is finishing (saving the history,
  /// scanning the folder again).
  converting,

  /// The user pressed Pause: the games being converted finish, no new game
  /// starts.
  pausing,

  /// No game is being converted; the run waits for Resume or Cancel.
  paused,

  /// The user pressed Cancel: chdman is being stopped.
  cancelling,

  /// The run ended.
  finished,
}

class ProgressPanel extends StatelessWidget {
  const ProgressPanel({
    super.key,
    required this.status,
    required this.progress,
  });

  final RunStatus status;

  /// The live numbers of the run (games done, times, active games).
  final LiveProgress progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final smallStyle = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final total = progress.total;
    final gamesWord = total == 1 ? 'game' : 'games';

    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            _LabelRow(
              left: _title(),
              leftStyle: theme.textTheme.titleSmall,
              leftMaxLines: 2,
              right: '${progress.completed} of $total $gamesWord',
            ),
            const SizedBox(height: 8),
            // Weighted by game size, and includes the part already done of
            // the games being converted.
            LinearProgressIndicator(value: progress.fraction),
            const SizedBox(height: 8),
            _LabelRow(
              left: 'Elapsed ${formatDuration(progress.elapsed)}',
              leftStyle: smallStyle,
              right: _showsTimeLeft ? _timeLeftLabel(progress.remaining) : null,
              rightStyle: smallStyle,
            ),
            for (final job in progress.jobs) ...[
              const SizedBox(height: 16),
              // The key keeps each bar with its game when the other game
              // finishes and the list shifts.
              _JobRow(key: ValueKey(job.game.path), job: job),
            ],
          ],
        ),
      ),
    );
  }

  /// True when every game has a result but the run has not ended yet: the
  /// history is being saved and the folder scanned again.
  bool get _isFinishing =>
      progress.jobs.isEmpty && progress.completed >= progress.total;

  String _title() {
    return switch (status) {
      RunStatus.converting => _isFinishing ? 'Finishing…' : 'Converting',
      RunStatus.pausing => 'Pausing — finishing the current game(s)…',
      RunStatus.paused => 'Paused',
      RunStatus.cancelling => 'Cancelling…',
      RunStatus.finished => 'Finished',
    };
  }

  /// The time left only makes sense while there are games left to convert.
  bool get _showsTimeLeft => switch (status) {
        RunStatus.converting => !_isFinishing,
        RunStatus.pausing || RunStatus.paused => true,
        RunStatus.cancelling || RunStatus.finished => false,
      };

  /// "About 25m left", "About 1h 05m left", "Less than a minute left", or
  /// "Estimating time left…" while the controller has no estimate yet.
  static String _timeLeftLabel(Duration? remaining) {
    if (remaining == null) return 'Estimating time left…';
    if (remaining < const Duration(minutes: 1)) {
      return 'Less than a minute left';
    }
    // Rounded to whole minutes: an estimate is never precise to the second.
    final minutes = (remaining.inSeconds / 60).round();
    final hours = minutes ~/ 60;
    if (hours == 0) return 'About ${minutes}m left';
    final restMinutes = (minutes % 60).toString().padLeft(2, '0');
    return 'About ${hours}h ${restMinutes}m left';
  }
}

/// One game being converted: its name, what chdman is doing, and a bar.
class _JobRow extends StatelessWidget {
  const _JobRow({super.key, required this.job});

  final ActiveJob job;

  @override
  Widget build(BuildContext context) {
    // A local copy, so Dart knows it cannot change after the null check.
    final progress = job.progress;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _LabelRow(left: job.game.relativeName, right: _stepLabel(progress)),
        const SizedBox(height: 8),
        // No value (null) makes the bar animate: chdman has started but has
        // not printed a percentage yet.
        LinearProgressIndicator(
          value: progress == null ? null : progress.percent / 100,
        ),
      ],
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

/// A text on the left and an optional shorter one on the right, on one
/// line.
///
/// The right text takes the room it needs, but never more than half of the
/// row; the left text gets the rest. On a narrow window both are shortened
/// with "…" instead of overflowing.
class _LabelRow extends StatelessWidget {
  const _LabelRow({
    required this.left,
    this.right,
    this.leftStyle,
    this.rightStyle,
    this.leftMaxLines = 1,
  });

  final String left;
  final String? right;
  final TextStyle? leftStyle;
  final TextStyle? rightStyle;
  final int leftMaxLines;

  @override
  Widget build(BuildContext context) {
    // A local copy, so Dart knows it cannot change after the null check.
    final right = this.right;
    // LayoutBuilder tells how wide the row is.
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          Expanded(
            child: Text(
              left,
              style: leftStyle,
              maxLines: leftMaxLines,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (right != null) ...[
            const SizedBox(width: 16),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: constraints.maxWidth / 2),
              child: Text(
                right,
                style: rightStyle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
