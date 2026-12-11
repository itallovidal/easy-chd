// The buttons shown instead of "Convert" while a run is in progress or
// paused: Pause (or Resume) and Cancel.

import 'package:material_ui/material_ui.dart';

class RunControls extends StatelessWidget {
  const RunControls({
    super.key,
    required this.showResume,
    this.onPause,
    this.onResume,
    this.onCancel,
  });

  /// True when the run is paused or pausing: the first button is then
  /// "Resume" instead of "Pause".
  final bool showResume;

  /// Null disables the button. The same goes for [onResume] and [onCancel].
  final VoidCallback? onPause;
  final VoidCallback? onResume;

  /// Called when Cancel is pressed. The caller asks for confirmation.
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    // Wrap puts the second button on a new line when the window is very
    // narrow, instead of overflowing.
    return Wrap(
      spacing: 12,
      runSpacing: 8,
      children: [
        if (showResume)
          FilledButton.icon(
            onPressed: onResume,
            icon: const Icon(Icons.play_arrow),
            label: const Text('Resume'),
          )
        else
          FilledButton.tonalIcon(
            onPressed: onPause,
            icon: const Icon(Icons.pause),
            label: const Text('Pause'),
          ),
        OutlinedButton.icon(
          onPressed: onCancel,
          icon: const Icon(Icons.stop),
          label: const Text('Cancel'),
        ),
      ],
    );
  }
}
