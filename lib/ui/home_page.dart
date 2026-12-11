// The app's main screen. It reads everything from ConversionController and
// rebuilds whenever the controller calls notifyListeners(). The progress of
// a run (which changes several times per second) has its own listenable,
// ConversionController.live: only the progress panel rebuilds for it.

import 'dart:async';
import 'dart:math';
// AppExitResponse (the answer to "may the app close?") comes from dart:ui;
// package:material_ui does not export it.
import 'dart:ui' show AppExitResponse;

import 'package:material_ui/material_ui.dart';

import '../conversion_controller.dart';
import '../core/platform_utils.dart';
import 'active_games_builder.dart';
import 'chdman_banner.dart';
import 'confirm_dialogs.dart';
import 'folder_drop_zone.dart';
import 'game_list.dart';
import 'history.dart';
import 'options_bar.dart';
import 'progress_panel.dart';
import 'results_table.dart';
import 'run_controls.dart';

/// From this width on, the game list and the results sit side by side.
const double _minWidthForSideBySide = 1100;

/// The lists never get shorter than this (each): when the window is too
/// small for that, the whole page scrolls instead.
const double _minListHeight = 280;

/// Same as [_minListHeight], for the big "drop a folder here" card.
const double _minDropZoneHeight = 200;

/// Space around the page.
const double _pagePadding = 16;

/// Space between the blocks of the page.
const double _gap = 12;

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.controller,
    this.openFolder = openInFileManager,
  });

  final ConversionController controller;

  /// Shows a folder in the system's file manager ("Open folder" buttons).
  /// Tests pass a fake, so no real file manager is started.
  final Future<void> Function(String folder) openFolder;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  /// Gets asked by the system whether the app may close (for example when
  /// the user closes the window).
  late final AppLifecycleListener _lifecycleListener;

  /// True while a confirmation dialog is open (see [_confirm]). The drop
  /// zone ignores drops meanwhile: desktop_drop delivers them even when a
  /// dialog covers the page, and a folder dropped "under" the dialog must
  /// not replace the one the question is about.
  bool _isDialogOpen = false;

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(
      onExitRequested: _handleExitRequest,
    );
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    super.dispose();
  }

  /// Stops chdman and waits until the converter has deleted its unfinished
  /// .chd, then lets the app close.
  Future<AppExitResponse> _handleExitRequest() async {
    await widget.controller.shutdown();
    return AppExitResponse.exit;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Easy CHD'),
        actions: [
          IconButton(
            icon: const Icon(Icons.history),
            tooltip: 'History',
            onPressed: _openHistory,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) => LayoutBuilder(
          builder: (context, constraints) => _buildBody(
            sideBySide: constraints.maxWidth >= _minWidthForSideBySide,
          ),
        ),
      ),
    );
  }

  Widget _buildBody({required bool sideBySide}) {
    final c = widget.controller;
    // A run is in progress or paused: the folder, chdman and the options
    // cannot change until it ends.
    final runActive =
        c.phase == AppPhase.converting || c.phase == AppPhase.paused;
    final showResults = runActive || c.phase == AppPhase.finished;
    // No other folder during a run, nor while a question about this one is
    // on screen.
    final canChangeFolder = !runActive && !_isDialogOpen;
    final message = c.message;
    final folder = c.folder;

    // The blocks at the top of the page, each at its natural height.
    final topBlocks = <Widget>[
      // Until init() finishes, a null chdmanPath only means "not known yet".
      if (c.isInitialized)
        ChdmanBanner(
          chdmanPath: c.chdmanPath,
          info: c.chdmanInfo,
          installHint: chdmanInstallHint,
          enabled: !runActive,
          onChdmanChosen: (path) => unawaited(c.setChdmanPath(path)),
          onError: c.showMessage,
        ),
      if (message != null)
        _MessageLine(message: message, onClose: c.clearMessage),
      if (folder != null) ...[
        _buildDropZone(c, folder, enabled: canChangeFolder),
        if (c.games.isNotEmpty) _buildOptions(c, enabled: !runActive),
        if (runActive) _buildRunControls(c) else _buildConvertButton(c),
        if (showResults) _buildProgressPanel(c),
      ],
    ];

    // The block that takes the rest of the height: the big drop zone before
    // a folder is chosen, the lists after.
    if (folder == null) {
      return _PageLayout(
        topBlocks: topBlocks,
        fill: _buildDropZone(c, null, enabled: canChangeFolder),
        minFillHeight: _minDropZoneHeight,
      );
    }
    final stacked = showResults && !sideBySide;
    return _PageLayout(
      topBlocks: topBlocks,
      fill: _buildLists(c, showResults: showResults, sideBySide: sideBySide),
      minFillHeight: stacked ? _minListHeight * 2 + _gap : _minListHeight,
    );
  }

  Widget _buildDropZone(
    ConversionController c,
    String? folder, {
    required bool enabled,
  }) {
    return FolderDropZone(
      folder: folder,
      singleGamePath: folder == null ? null : c.singleGamePath,
      enabled: enabled,
      onPathChosen: (path) => unawaited(c.openPath(path)),
      onError: c.showMessage,
    );
  }

  Widget _buildOptions(ConversionController c, {required bool enabled}) {
    return OptionsBar(
      deleteOriginals: c.deleteOriginals,
      onDeleteOriginalsChanged: c.setDeleteOriginals,
      concurrency: c.concurrency,
      onConcurrencyChanged: c.setConcurrency,
      threadsPerConversion: c.threadsPerConversion,
      enabled: enabled,
    );
  }

  /// "Convert", plus "Open folder" once a run has ended.
  Widget _buildConvertButton(ConversionController c) {
    final count = c.convertibleCount;
    final folder = c.folder;
    return Align(
      alignment: Alignment.centerLeft,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilledButton.icon(
            onPressed: c.canStartConversion
                ? () => unawaited(_startConversion())
                : null,
            icon: const Icon(Icons.play_arrow),
            label: Text('Convert $count ${count == 1 ? 'game' : 'games'}'),
          ),
          if (c.phase == AppPhase.finished && folder != null)
            OutlinedButton.icon(
              onPressed: () => unawaited(_openFolder(folder)),
              icon: const Icon(Icons.folder_open_outlined),
              label: const Text('Open folder'),
            ),
        ],
      ),
    );
  }

  /// Pause (or Resume) and Cancel, shown instead of "Convert" during a run.
  Widget _buildRunControls(ConversionController c) {
    return RunControls(
      // While pausing, the games being converted still finish; "Resume"
      // then simply withdraws the pause request.
      showResume: c.phase == AppPhase.paused || c.isPausing,
      onPause: c.canPause ? c.pause : null,
      onResume: c.canResume ? c.resume : null,
      onCancel: c.canCancel ? () => unawaited(_cancelRun()) : null,
    );
  }

  /// The progress panel. It rebuilds on every update of
  /// ConversionController.live, and it is the only part of the page that
  /// does.
  Widget _buildProgressPanel(ConversionController c) {
    // Read here, not in the builder below: it only changes when the
    // controller calls notifyListeners(), which rebuilds this whole page.
    final status = _runStatus(c);
    return ValueListenableBuilder<LiveProgress>(
      valueListenable: c.live,
      builder: (context, live, _) =>
          ProgressPanel(status: status, progress: live),
    );
  }

  /// What the run is doing, for the title of the progress panel.
  static RunStatus _runStatus(ConversionController c) {
    if (c.phase == AppPhase.finished) return RunStatus.finished;
    if (c.isCancelling) return RunStatus.cancelling;
    if (c.phase == AppPhase.paused) return RunStatus.paused;
    if (c.isPausing) return RunStatus.pausing;
    return RunStatus.converting;
  }

  /// The game list, plus the results table once a run has started (below
  /// the list, or beside it on wide windows).
  Widget _buildLists(
    ConversionController c, {
    required bool showResults,
    required bool sideBySide,
  }) {
    // The games being converted are highlighted. ActiveGamesBuilder only
    // rebuilds the list when a game starts or ends, not on every progress
    // update.
    final gameList = ActiveGamesBuilder(
      live: c.live,
      builder: (context, activePaths) => GameList(
        games: c.games,
        totalBytes: c.totalBytes,
        isScanning: c.phase == AppPhase.scanning,
        activeGamePaths: activePaths,
      ),
    );
    if (!showResults) return gameList;

    final results = ResultsTable(
      results: c.results,
      totals: c.totals,
      // The run's real (converting) time for the "Total" row: adding up the
      // games' times would count the same minutes twice when two games run
      // at once. Read here, so the table rebuilds with the page (when a game
      // finishes, for example) and not on every progress update. During a
      // run it can be a little behind the progress panel's "Elapsed"; the
      // page rebuilds when the run ends, so then it is the final time.
      totalTime: c.live.value.elapsed,
      onOpenFolder: (folder) => unawaited(_openFolder(folder)),
    );
    if (sideBySide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: _gap,
        children: [
          Expanded(flex: 2, child: gameList),
          Expanded(flex: 3, child: results),
        ],
      );
    }
    // Stacked: the results get more room, they matter most during a run.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: _gap,
      children: [
        Expanded(child: gameList),
        Expanded(flex: 2, child: results),
      ],
    );
  }

  // ---- Actions -----------------------------------------------------------

  /// Starts the run. When "Delete originals after converting" is on, asks
  /// first, with the number and total size of the games involved.
  Future<void> _startConversion() async {
    final c = widget.controller;
    if (c.deleteOriginals) {
      // The user's "yes" only covers the folder (or game) and the games
      // shown now, so they are remembered here and compared once the dialog
      // is closed.
      final source = c.sourcePath;
      final games = c.games;
      // Only these games are converted, so only their originals can be
      // deleted (the others are skipped or fail right away).
      final convertible = games.where((game) => game.canConvert);
      final totalBytes =
          convertible.fold<int>(0, (sum, game) => sum + game.sizeBytes);
      final confirmed = await _confirm(
        () => confirmDeleteOriginals(
          context,
          gameCount: convertible.length,
          totalBytes: totalBytes,
        ),
      );
      // `mounted` is false when the page was closed meanwhile.
      if (!confirmed || !mounted) return;

      // Another folder was opened (or this one scanned again) while the
      // dialog was open: the user did not agree to delete THOSE originals.
      // `identical` asks "is it the very same list object?"; the controller
      // makes a new list on every scan, so this catches any new scan.
      if (c.sourcePath != source || !identical(c.games, games)) {
        c.showMessage(
          'The folder changed; please review it and press Convert again.',
        );
        return;
      }
    }
    // Checked again: things may have changed while the dialog was open.
    if (!c.canStartConversion) return;
    await c.startConversion();
  }

  /// Asks for confirmation, then cancels the run.
  Future<void> _cancelRun() async {
    final c = widget.controller;
    final confirmed = await _confirm(() => confirmStopConverting(context));
    // The run may have ended while the dialog was open.
    if (!confirmed || !c.canCancel) return;
    await c.cancel();
  }

  /// Shows a confirmation dialog by calling [ask], and returns its answer.
  /// The drop zone ignores drops until the dialog is closed (see
  /// [_isDialogOpen]).
  Future<bool> _confirm(Future<bool> Function() ask) async {
    setState(() => _isDialogOpen = true);
    try {
      return await ask();
    } finally {
      // `finally` runs however the dialog ended, even after an error.
      if (mounted) setState(() => _isDialogOpen = false);
    }
  }

  /// Shows [folder] in the file manager; a failure becomes a message.
  Future<void> _openFolder(String folder) async {
    try {
      await widget.openFolder(folder);
    } catch (error) {
      widget.controller.showMessage('Could not open the folder: $error');
    }
  }

  /// Opens the history page on top of this one.
  void _openHistory() {
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (context) =>
              HistoryPage(loadHistory: widget.controller.loadHistory),
        ),
      ),
    );
  }
}

/// Lays out the page: [topBlocks] one under the other, each at its natural
/// height, and below them [fill], which gets all the height that is left.
///
/// When too little height is left (small window, long messages), [fill]
/// keeps [minFillHeight] and the whole page scrolls instead, so nothing can
/// overflow.
class _PageLayout extends StatelessWidget {
  const _PageLayout({
    required this.topBlocks,
    required this.fill,
    required this.minFillHeight,
  });

  final List<Widget> topBlocks;
  final Widget fill;
  final double minFillHeight;

  @override
  Widget build(BuildContext context) {
    // A CustomScrollView is a scrolling page made of "slivers" (pieces of
    // a scrolling area). Here there are two: the top blocks, then [fill].
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            _pagePadding,
            _pagePadding,
            _pagePadding,
            0,
          ),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final block in topBlocks) ...[
                  block,
                  const SizedBox(height: _gap),
                ],
              ],
            ),
          ),
        ),
        // SliverLayoutBuilder says how tall the window is
        // (viewportMainAxisExtent) and how much of it the blocks above
        // already use (precedingScrollExtent).
        SliverLayoutBuilder(
          builder: (context, constraints) {
            final remaining = constraints.viewportMainAxisExtent -
                constraints.precedingScrollExtent -
                _pagePadding;
            // Rounded down, so a rounding error can never make the page
            // scrollable by a fraction of a pixel.
            final height = max(remaining, minFillHeight).floorToDouble();
            return SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                _pagePadding,
                0,
                _pagePadding,
                _pagePadding,
              ),
              sliver: SliverToBoxAdapter(
                child: SizedBox(height: height, child: fill),
              ),
            );
          },
        ),
      ],
    );
  }
}

/// A dismissible line with the controller's message (errors, hints).
/// Long messages are cut after three lines; hovering shows the full text.
class _MessageLine extends StatelessWidget {
  const _MessageLine({required this.message, required this.onClose});

  final String message;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.only(left: 16, right: 4, top: 4, bottom: 4),
        child: Row(
          children: [
            Icon(Icons.info_outline, color: scheme.onSecondaryContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Tooltip(
                message: message,
                child: Text(
                  message,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: scheme.onSecondaryContainer),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Dismiss',
              icon: const Icon(Icons.close),
              color: scheme.onSecondaryContainer,
              onPressed: onClose,
            ),
          ],
        ),
      ),
    );
  }
}
