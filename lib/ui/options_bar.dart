// The options of a run: delete the originals after converting, and how many
// games are converted at the same time.

import 'package:material_ui/material_ui.dart';

/// Below this width (inside the card) the two options are stacked instead
/// of side by side.
const double _minWidthForSideBySide = 640;

class OptionsBar extends StatelessWidget {
  const OptionsBar({
    super.key,
    required this.deleteOriginals,
    required this.onDeleteOriginalsChanged,
    required this.concurrency,
    required this.onConcurrencyChanged,
    required this.threadsPerConversion,
    this.enabled = true,
  });

  /// Whether "Delete originals after converting" is on.
  final bool deleteOriginals;

  /// Called with the new value when the user flips the switch.
  final ValueChanged<bool> onDeleteOriginalsChanged;

  /// How many games are converted at the same time: 1 or 2.
  final int concurrency;

  /// Called with 1 or 2 when the user picks another value.
  final ValueChanged<int> onConcurrencyChanged;

  /// How many threads chdman uses for each game (shown as a hint).
  final int threadsPerConversion;

  /// False while a run is in progress or paused: the options cannot change
  /// in the middle of a run.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final deleteOption = SwitchListTile(
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      value: deleteOriginals,
      // A null callback greys the switch out.
      onChanged: enabled ? onDeleteOriginalsChanged : null,
      title: const Text('Delete originals after converting'),
      subtitle: const Text(
        'Only after the .chd passes chdman verify. '
        'For .cue games, the .bin files are deleted too.',
      ),
    );
    final atOnceOption = _AtOnceOption(
      concurrency: concurrency,
      onChanged: enabled ? onConcurrencyChanged : null,
      threadsPerConversion: threadsPerConversion,
    );

    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        // LayoutBuilder tells how wide the inside of the card is.
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth < _minWidthForSideBySide) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  deleteOption,
                  const Divider(height: 16),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: atOnceOption,
                  ),
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: deleteOption),
                const SizedBox(width: 24),
                atOnceOption,
              ],
            );
          },
        ),
      ),
    );
  }
}

/// "At once", the 1 / 2 buttons, and a hint about chdman's threads below.
class _AtOnceOption extends StatelessWidget {
  const _AtOnceOption({
    required this.concurrency,
    required this.onChanged,
    required this.threadsPerConversion,
  });

  final int concurrency;

  /// Null while disabled.
  final ValueChanged<int>? onChanged;

  final int threadsPerConversion;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // A local copy, so Dart knows it cannot change after the null check.
    final onChanged = this.onChanged;
    final threads = threadsPerConversion == 1
        ? '1 thread'
        : '$threadsPerConversion threads';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Wrap moves the buttons under the label if the window is very
        // narrow, instead of overflowing.
        Wrap(
          spacing: 12,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('At once', style: theme.textTheme.bodyLarge),
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(
                  value: 1,
                  label: Text('1'),
                  tooltip: 'Convert one game at a time',
                ),
                ButtonSegment(
                  value: 2,
                  label: Text('2'),
                  tooltip: 'Convert two games at the same time',
                ),
              ],
              selected: {concurrency},
              // Without the check mark the two small segments stay compact.
              showSelectedIcon: false,
              // A null callback greys the buttons out.
              onSelectionChanged: onChanged == null
                  ? null
                  : (selection) => onChanged(selection.first),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'chdman uses $threads per game',
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
