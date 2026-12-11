// The two questions asked before something that cannot be undone: starting
// a run that deletes the originals, and stopping a run.

import 'package:material_ui/material_ui.dart';

import '../core/format.dart';

/// Asks before a run that deletes the original files. Returns true when the
/// user chose "Convert and delete".
Future<bool> confirmDeleteOriginals(
  BuildContext context, {
  required int gameCount,
  required int totalBytes,
}) async {
  final answer = await showDialog<bool>(
    context: context,
    builder: (context) =>
        DeleteOriginalsDialog(gameCount: gameCount, totalBytes: totalBytes),
  );
  // Null when the dialog was closed another way (Esc, a click outside).
  return answer ?? false;
}

/// Asks before cancelling a run. Returns true when the user chose "Stop".
Future<bool> confirmStopConverting(BuildContext context) async {
  final answer = await showDialog<bool>(
    context: context,
    builder: (context) => const StopConvertingDialog(),
  );
  return answer ?? false;
}

/// "Delete originals?" with how many games and how much data is involved.
/// Closes with true ("Convert and delete") or false ("Cancel").
class DeleteOriginalsDialog extends StatelessWidget {
  const DeleteOriginalsDialog({
    super.key,
    required this.gameCount,
    required this.totalBytes,
  });

  /// Games that will really be converted (and then deleted).
  final int gameCount;

  /// Sum of their sizes.
  final int totalBytes;

  @override
  Widget build(BuildContext context) {
    final games = gameCount == 1 ? '1 game' : '$gameCount games';
    return AlertDialog(
      // Scrolls instead of overflowing when the window is small.
      scrollable: true,
      icon: const Icon(Icons.delete_outline),
      title: const Text('Delete originals?'),
      content: Text(
        'The original files of $games (${formatBytes(totalBytes)}) will be '
        'deleted, each game right after its .chd passes chdman verify. '
        'For .cue games, the .bin files are deleted too. '
        'Games that fail keep their originals.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Convert and delete'),
        ),
      ],
    );
  }
}

/// "Stop converting?". Closes with true ("Stop") or false ("Don't stop").
class StopConvertingDialog extends StatelessWidget {
  const StopConvertingDialog({super.key});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('Stop converting?'),
      content: const Text(
        'Games being converted now are stopped and their partial files '
        'deleted. Finished games are kept.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text("Don't stop"),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Stop'),
        ),
      ],
    );
  }
}
