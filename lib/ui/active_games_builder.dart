// Rebuilds a part of the screen when the games being converted change (a
// game starts or ends), but not on every progress update: those come
// several times per second and only change percentages.

// ValueListenable and setEquals come from foundation; package:material_ui
// does not export them.
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../conversion_controller.dart';

class ActiveGamesBuilder extends StatefulWidget {
  const ActiveGamesBuilder({
    super.key,
    required this.live,
    required this.builder,
  });

  /// The controller's live progress (ConversionController.live).
  final ValueListenable<LiveProgress> live;

  /// Builds the widget, given the paths (Game.path) of the games being
  /// converted right now: an empty set when none is.
  final Widget Function(BuildContext context, Set<String> activePaths)
      builder;

  @override
  State<ActiveGamesBuilder> createState() => _ActiveGamesBuilderState();
}

class _ActiveGamesBuilderState extends State<ActiveGamesBuilder> {
  Set<String> _activePaths = const <String>{};

  @override
  void initState() {
    super.initState();
    _activePaths = _pathsOf(widget.live.value);
    widget.live.addListener(_handleLiveChange);
  }

  @override
  void didUpdateWidget(ActiveGamesBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Normally the same listenable every time; switch over if it is not.
    if (oldWidget.live != widget.live) {
      oldWidget.live.removeListener(_handleLiveChange);
      _activePaths = _pathsOf(widget.live.value);
      widget.live.addListener(_handleLiveChange);
    }
  }

  @override
  void dispose() {
    widget.live.removeListener(_handleLiveChange);
    super.dispose();
  }

  void _handleLiveChange() {
    final paths = _pathsOf(widget.live.value);
    // Most updates only change a percentage: then there is nothing to
    // rebuild.
    if (setEquals(paths, _activePaths)) return;
    setState(() => _activePaths = paths);
  }

  static Set<String> _pathsOf(LiveProgress progress) => {
        for (final job in progress.jobs) job.game.path,
      };

  @override
  Widget build(BuildContext context) => widget.builder(context, _activePaths);
}
