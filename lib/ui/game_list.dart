// The list of games found in the chosen folder.

import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../core/models.dart';

class GameList extends StatelessWidget {
  const GameList({
    super.key,
    required this.games,
    required this.totalBytes,
    this.isScanning = false,
    this.activeGamePaths = const <String>{},
  });

  final List<Game> games;

  /// Sum of the sizes of [games], shown in the footer.
  final int totalBytes;

  /// Shows a spinner instead of the list.
  final bool isScanning;

  /// [Game.path]s of the games being converted right now (none, one or
  /// two), highlighted in the list.
  final Set<String> activeGamePaths;

  @override
  Widget build(BuildContext context) {
    return Card.outlined(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    final theme = Theme.of(context);

    if (isScanning) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Looking for games…'),
          ],
        ),
      );
    }

    if (games.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'No .iso or .cue files in this folder.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          // ListView.builder only builds the rows that are visible, so even
          // a folder with thousands of games stays fast.
          child: ListView.builder(
            itemCount: games.length,
            itemBuilder: (context, index) {
              final game = games[index];
              return _GameRow(
                game: game,
                isActive: activeGamePaths.contains(game.path),
              );
            },
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(
            '${_countGames(games.length)} · total ${formatBytes(totalBytes)}',
            style: theme.textTheme.bodyMedium,
          ),
        ),
      ],
    );
  }

  static String _countGames(int count) =>
      count == 1 ? '1 game' : '$count games';
}

class _GameRow extends StatelessWidget {
  const _GameRow({required this.game, required this.isActive});

  final Game game;

  /// True while this game is being converted.
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      dense: true,
      selected: isActive,
      leading: _KindBadge(kind: game.kind),
      title: Text(
        game.relativeName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            formatBytes(game.sizeBytes),
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(width: 12),
          _GameState(game: game),
        ],
      ),
    );
  }
}

/// A small "ISO" / "CUE" label.
class _KindBadge extends StatelessWidget {
  const _KindBadge({required this.kind});

  final GameKind kind;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      width: 44,
      padding: const EdgeInsets.symmetric(vertical: 2),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        kind == GameKind.iso ? 'ISO' : 'CUE',
        textAlign: TextAlign.center,
        style: theme.textTheme.labelSmall
            ?.copyWith(color: scheme.onSecondaryContainer),
      ),
    );
  }
}

/// What will happen to the game, shown at the end of its row.
///
/// The order matches the converter: an already converted game is skipped
/// before anything else is checked.
class _GameState extends StatelessWidget {
  const _GameState({required this.game});

  final Game game;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    if (game.alreadyConverted) {
      return Text(
        'Already converted',
        style: theme.textTheme.bodySmall
            ?.copyWith(color: scheme.onSurfaceVariant),
      );
    }

    final problem = game.problem;
    if (problem != null) {
      return Tooltip(
        message: problem,
        child: Icon(Icons.error_outline, color: scheme.error, size: 20),
      );
    }

    final fix = game.pendingCueFix;
    if (fix != null) {
      return Tooltip(
        message:
            "The .cue points to '${fix.from}', will be fixed to '${fix.to}'",
        child: Icon(
          Icons.warning_amber_rounded,
          color: Colors.amber.shade300,
          size: 20,
        ),
      );
    }

    // Keeps the size column aligned with rows that do show an icon.
    return const SizedBox(width: 20);
  }
}
