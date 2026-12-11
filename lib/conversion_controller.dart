// The single source of truth for the screen. Widgets read its getters and
// call its methods; it calls notifyListeners() whenever something changes.
//
// The one exception is the live progress of a run (chdman's percentages, the
// elapsed and remaining time), which changes several times per second: it has
// its own [ConversionController.live] listenable, so only the progress
// widgets are rebuilt for it, not the whole screen.
//
// How a run works: the games wait in a queue, in list order, and up to
// [ConversionController.concurrency] of them are converted at the same time.
// Each time a game ends, the next one starts, unless the user asked to pause
// or to cancel. Two games that would write the same .chd (`X.iso` and
// `X.cue` in one folder both become `X.chd`) never run at the same time: the
// second one waits until the first has ended. When no game is running
// anymore, the run either pauses (it can be resumed later) or ends: the
// history is saved and the folder is scanned again.

import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'core/app_storage.dart';
import 'core/chdman.dart';
import 'core/converter.dart';
import 'core/game_scanner.dart';
import 'core/models.dart';
import 'core/platform_utils.dart';

enum AppPhase {
  /// No folder chosen yet.
  noFolder,

  /// Looking for .iso / .cue files.
  scanning,

  /// Games listed, waiting for "Convert".
  ready,

  /// A run is in progress: chdman is running (maybe pausing or cancelling,
  /// see [ConversionController.isPausing] / [ConversionController.isCancelling]),
  /// or the run is finishing (saving the history, scanning the folder again).
  converting,

  /// The run is paused: no game is being converted. [ConversionController.resume]
  /// continues with the next game; [ConversionController.cancel] ends the run.
  paused,

  /// The run ended; results are on screen.
  finished,
}

/// Creates the [Converter] for the chdman at the given path. Tests pass a
/// factory returning a fake converter.
typedef ConverterFactory = Converter Function(String chdmanPath);

/// Runs chdman once to read its version (see [probeChdman]).
typedef ChdmanProbe = Future<ChdmanInfo?> Function(String path);

/// Looks for chdman on this computer (see [findChdman]).
typedef ChdmanFinder = Future<String?> Function({String? savedPath});

/// Opens the settings/history storage (see [AppStorage.open]).
typedef StorageOpener = Future<AppStorage> Function();

/// Asks the user whether the originals of [gameCount] games ([totalBytes] in
/// all) may be deleted after converting them. True means yes.
typedef DeleteConfirmer = Future<bool> Function({
  required int gameCount,
  required int totalBytes,
});

/// What [ConversionController.requestStart] did.
enum StartOutcome {
  /// The run started.
  started,

  /// Nothing to start: no chdman, no game to convert, a run already in
  /// progress, another question already on screen, or the app is closing.
  unavailable,

  /// The user answered "no" to deleting the originals (or there is no
  /// screen to ask on).
  declined,

  /// Another folder (or game) was opened, or the folder was scanned again,
  /// while the question was on screen: the answer was about other games.
  changedMeanwhile,
}

/// A game being converted right now, with chdman's latest progress for it.
@immutable
class ActiveJob {
  const ActiveJob({required this.game, this.progress});

  final Game game;

  /// Null until chdman reports its first progress line.
  final ChdmanProgress? progress;
}

/// Everything about a run that changes several times per second. Exposed as
/// [ConversionController.live] so only the progress widgets rebuild for it.
@immutable
class LiveProgress {
  const LiveProgress({
    this.jobs = const [],
    this.completed = 0,
    this.total = 0,
    this.fraction = 0,
    this.elapsed = Duration.zero,
    this.remaining,
  });

  /// No run yet.
  static const LiveProgress idle = LiveProgress();

  /// Games being converted right now: none, one, or two.
  final List<ActiveJob> jobs;

  /// Games of this run that already have a result (any status).
  final int completed;

  /// Games in this run.
  final int total;

  /// Overall progress from 0 to 1, weighted by game size (a 4 GB game counts
  /// more than a 700 MB one), including the part done of [jobs]. A game that
  /// failed or was skipped during the run only counts for the work chdman
  /// really did on it.
  final double fraction;

  /// Time spent converting. Time spent paused is NOT counted.
  final Duration elapsed;

  /// Estimated time left, or null while there is not enough data yet.
  final Duration? remaining;
}

class ConversionController extends ChangeNotifier {
  /// Every parameter is optional: the app uses the real implementations.
  /// Tests inject fakes so no real chdman, PATH lookup or app folder is used.
  ConversionController({
    ConverterFactory? converterFactory,
    ChdmanProbe? probe,
    ChdmanFinder? finder,
    StorageOpener? openStorage,
  })  : _converterFactory =
            converterFactory ?? ((path) => Converter(Chdman(path))),
        _probe = probe ?? probeChdman,
        _finder = finder ?? findChdman,
        _openStorage = openStorage ?? AppStorage.open;

  final ConverterFactory _converterFactory;
  final ChdmanProbe _probe;
  final ChdmanFinder _finder;
  final StorageOpener _openStorage;

  /// At most this many games are converted at the same time.
  static const int _maxConcurrency = 2;

  /// No "time left" estimate before this much converting time: the first
  /// seconds say too little about how fast the whole run will go.
  static const Duration _estimateWarmUp = Duration(seconds: 15);

  // ---- Options ------------------------------------------------------------------

  /// "Delete originals after converting" option. Off by default. Originals
  /// are only ever deleted after the .chd was verified (see Converter).
  bool get deleteOriginals => _deleteOriginals;

  /// Ignored while a run is in progress or paused.
  void setDeleteOriginals(bool value) {
    if (_runInProgress || value == _deleteOriginals) return;
    _deleteOriginals = value;
    _notify();
  }

  /// How many games are converted at the same time: 1 (default) or 2.
  int get concurrency => _concurrency;

  /// Clamped to 1..2. Ignored while a run is in progress or paused.
  void setConcurrency(int value) {
    final clamped = min(max(value, 1), _maxConcurrency);
    if (_runInProgress || clamped == _concurrency) return;
    _concurrency = clamped;
    _notify();
  }

  /// chdman's `-np` for each conversion: `max(1, cores ~/ concurrency)`, so
  /// two conversions at once share the CPU instead of fighting for it.
  int get threadsPerConversion =>
      max(1, Platform.numberOfProcessors ~/ _concurrency);

  // ---- Run control --------------------------------------------------------------

  /// Live progress of the current run. Updated on every chdman progress line
  /// and once per second (elapsed / remaining time). Listen to it with a
  /// ValueListenableBuilder: it does NOT call notifyListeners().
  ///
  /// Keeps the values of the last run after it ended; back to
  /// [LiveProgress.idle] when another folder is opened.
  ValueListenable<LiveProgress> get live => _live;

  /// True after [pause] while games are still running: they finish, and no
  /// new game starts. The phase becomes [AppPhase.paused] when they are done.
  bool get isPausing => _isPausing;

  /// True after [cancel] while chdman is being stopped.
  bool get isCancelling => _isCancelling;

  /// Whether the Pause button should be enabled. Only while some games are
  /// still waiting to start: pausing during the last game(s) would hold
  /// nothing back.
  bool get canPause {
    final run = _run;
    return run != null &&
        !run.isEnding &&
        _phase == AppPhase.converting &&
        !_isPausing &&
        !_isCancelling &&
        run.queue.isNotEmpty;
  }

  /// Whether the Resume button should be enabled (paused, or pausing: then
  /// it simply withdraws the pause request).
  bool get canResume {
    final run = _run;
    return run != null &&
        !run.isEnding &&
        !_isCancelling &&
        (_phase == AppPhase.paused || _isPausing);
  }

  /// Whether the Cancel button should be enabled (converting or paused, and
  /// not already cancelling).
  bool get canCancel {
    final run = _run;
    return run != null && !run.isEnding && !_isCancelling;
  }

  /// Finish the games being converted, then stop before the next one.
  /// Does nothing when no game is waiting to start (see [canPause]).
  void pause() {
    if (!canPause) return;
    _isPausing = true;
    _notify();
  }

  /// Continue a paused run (or withdraw a pause request). Does nothing once
  /// [shutdown] was called: the app is closing.
  void resume() {
    final run = _run;
    if (_isShuttingDown || run == null || !canResume) return;

    if (_phase == AppPhase.paused) {
      _phase = AppPhase.converting;
      run.stopwatch.start();
      _startTimer(run);
    }
    _isPausing = false;
    _notify();
    // Starts games in every free slot: all of them after a real pause, or the
    // slot of a game that ended while the pause was requested.
    _pump();
  }

  /// Stop now: kill chdman for the games being converted (their temporary
  /// files are deleted by the converter), start no other game, save the
  /// history with what finished, and end the run ([AppPhase.finished]).
  ///
  /// Returns when the run has fully ended. Does nothing when no run is in
  /// progress.
  Future<void> cancel() async {
    final run = _run;
    if (run == null) return;

    _requestCancel(run);
    await run.ended.future;
  }

  /// Asks [run] to stop (see [cancel]) and returns right away, without
  /// waiting for it to end. Does nothing when [run] is already being
  /// cancelled or is ending.
  void _requestCancel(_Run run) {
    if (_isCancelling || run.isEnding) return;

    _stopRun(run);
    _notify();
    // While paused no game is running, so this ends the run right away.
    // Otherwise the run ends once the killed games have returned.
    _pump();
  }

  // ---- History ------------------------------------------------------------------

  /// Saved runs, newest first. Empty when there is no history or the
  /// storage could not be opened. Never throws.
  Future<List<HistorySession>> loadHistory() async {
    final storage = _storage;
    if (storage == null) return [];
    try {
      // The file keeps the oldest run first.
      final sessions = await storage.loadHistory();
      return sessions.reversed.toList();
    } catch (error) {
      debugPrint('Easy CHD: could not read the history: $error');
      return [];
    }
  }

  // ---- Private state ----------------------------------------------------------
  //
  // Every field has a usable default, so the getters work even before init()
  // has finished (the UI is shown while init() is still running).

  AppPhase _phase = AppPhase.noFolder;
  bool _initialized = false;
  String? _chdmanPath;
  ChdmanInfo? _chdmanInfo;
  String? _folder;
  String? _singleGamePath;
  List<Game> _games = const [];
  final List<ConversionResult> _results = [];
  int _runTotal = 0;
  String? _message;
  bool _deleteOriginals = false;
  int _concurrency = 1;
  bool _isPausing = false;
  bool _isCancelling = false;
  bool _isAwaitingConfirmation = false;

  /// Shows the "Delete originals?" question. Set by the home page while it
  /// is on screen; null when there is no screen to ask on.
  DeleteConfirmer? deleteConfirmer;

  /// See [live]. A ValueNotifier only notifies the widgets that listen to
  /// it, not every listener of this controller.
  final ValueNotifier<LiveProgress> _live = ValueNotifier(LiveProgress.idle);

  /// Refreshes [live] once per second while games are being converted, so
  /// the elapsed and remaining times keep moving between chdman's progress
  /// lines. Null when no game is being converted (paused included).
  Timer? _timer;

  /// Null when the settings folder could not be opened; the app then works
  /// without remembering anything.
  AppStorage? _storage;

  /// Null while chdman is unknown. Rebuilt whenever [_chdmanPath] changes.
  Converter? _converter;

  /// Increased on every [openFolder] call. A scan only applies its result if
  /// no newer scan was started meanwhile (the user may drop another folder
  /// while a big one is still being scanned).
  int _scanId = 0;

  /// The current run, from "Convert" until it has fully ended (also while it
  /// is paused). Null when no run is in progress.
  _Run? _run;

  /// True once [shutdown] was called: the app is closing. No run may start or
  /// resume after that.
  bool _isShuttingDown = false;

  /// True once [dispose] was called. Work that ends later (the end of a run,
  /// a scan) must then not touch the notifiers: a disposed ChangeNotifier
  /// throws when used.
  bool _disposed = false;

  // ---- State read by the UI -------------------------------------------------

  AppPhase get phase => _phase;

  /// True once [init] has finished looking for chdman. Until then a null
  /// [chdmanPath] means "not known yet", not "not found".
  bool get isInitialized => _initialized;

  /// Absolute path of chdman, or null when it was not found.
  String? get chdmanPath => _chdmanPath;

  /// What chdman says about itself (for example its version), or null when
  /// chdman was not found.
  ChdmanInfo? get chdmanInfo => _chdmanInfo;

  /// The folder being converted, or null. When a single game was opened
  /// (see [openGameFile]) this is the folder that contains it.
  String? get folder => _folder;

  /// The game file opened with [openGameFile], or null when a whole folder
  /// was opened (or nothing yet).
  String? get singleGamePath => _singleGamePath;

  /// What the user opened: [singleGamePath] for a single game, otherwise
  /// [folder]. Null before anything was opened.
  String? get sourcePath => _singleGamePath ?? _folder;

  /// Games found in [folder].
  List<Game> get games => _games;

  /// One entry per finished game, in the order they finished.
  List<ConversionResult> get results => UnmodifiableListView(_results);

  /// Totals of [results], for the table footer.
  ResultTotals get totals => ResultTotals.of(_results);

  /// Sum of the sizes of every game in [games].
  int get totalBytes =>
      _games.fold<int>(0, (sum, game) => sum + game.sizeBytes);

  /// Number of games in the current (or last) run, counted when it started.
  /// [games] can change afterwards, because the folder is scanned again at
  /// the end of the run.
  int get runTotal => _runTotal;

  /// A message for the user (e.g. "That file is not a game"), or null.
  /// Cleared by the next action.
  String? get message => _message;

  /// Whether games are being converted or the run is finishing. False while
  /// the run is paused (see [phase]).
  bool get isConverting => _phase == AppPhase.converting;

  /// How many games chdman will really run for: the others are skipped
  /// (already converted) or fail right away (they have a [Game.problem]).
  int get convertibleCount => _games.where((game) => game.canConvert).length;

  /// Whether the "Convert" button should be enabled.
  bool get canStartConversion =>
      (_phase == AppPhase.ready || _phase == AppPhase.finished) &&
      !_isAwaitingConfirmation &&
      _chdmanPath != null &&
      convertibleCount > 0;

  /// True while [requestStart] waits for the user to answer "Delete
  /// originals?" on screen.
  bool get isAwaitingConfirmation => _isAwaitingConfirmation;

  /// The settings and history storage, or null when it could not be opened
  /// (or before [init]). The agent server keeps its token there.
  AppStorage? get storage => _storage;

  /// True from "Convert" until the run has fully ended, paused or not. The
  /// folder, chdman and the options cannot change meanwhile.
  bool get _runInProgress => _run != null;

  // ---- Actions -----------------------------------------------------------------

  /// Loads settings and looks for chdman. Call once at startup.
  Future<void> init() async {
    try {
      _storage = await _openStorage();
    } catch (error) {
      // Not fatal: chdman can still be found on the PATH, it just won't be
      // remembered if the user picks it by hand.
      debugPrint('Easy CHD: could not open the settings folder: $error');
    }

    String? savedPath;
    final storage = _storage;
    if (storage != null) {
      try {
        savedPath = await storage.loadChdmanPath();
      } catch (error) {
        debugPrint('Easy CHD: could not read the saved chdman path: $error');
      }
    }

    try {
      final path = await _finder(savedPath: savedPath);
      if (path != null) {
        final info = await _probe(path);
        if (info != null) {
          _useChdman(path, info);
        } else {
          // A file with the right name that does not answer like chdman
          // (for example a broken download) counts as "not found".
          debugPrint('Easy CHD: $path does not look like chdman.');
        }
      }
    } catch (error) {
      debugPrint('Easy CHD: error while looking for chdman: $error');
    }

    _initialized = true;
    _notify();
  }

  /// The user pointed to chdman manually: check it, remember it and use it.
  Future<void> setChdmanPath(String path) async {
    if (_runInProgress) return;
    _message = null;

    if (!await FileSystemEntity.isFile(path)) {
      _message = 'That file does not exist: $path';
      _notify();
      return;
    }

    // Runs the program once to read its version (and to make sure it
    // really is chdman).
    final info = await _probe(path);
    // Checked again after the awaits: a run may have started in the meantime.
    if (_runInProgress) return;

    if (info == null) {
      _message = "That file doesn't look like chdman.";
      _notify();
      return;
    }

    _useChdman(path, info);
    _notify();

    final storage = _storage;
    if (storage == null) return;
    try {
      await storage.saveChdmanPath(path);
    } catch (error) {
      // chdman is still used for this session, it just won't be remembered.
      debugPrint('Easy CHD: could not save the chdman path: $error');
    }
  }

  /// The user dropped or picked [path]: opens it as a folder ([openFolder])
  /// or as a single game ([openGameFile]), depending on what it is. Anything
  /// else (another kind of file, a path that does not exist) only shows a
  /// message.
  Future<void> openPath(String path) async {
    if (_runInProgress) return;
    _message = null;

    if (path.trim().isEmpty) {
      _message = 'Please drop a folder or a game from your file manager.';
      _notify();
      return;
    }

    final normalized = p.normalize(path);
    final type = await FileSystemEntity.type(normalized);
    // Checked again after the await: a run may have started in the meantime.
    if (_runInProgress) return;

    if (type == FileSystemEntityType.directory) {
      await openFolder(normalized);
    } else if (type == FileSystemEntityType.file && isGameFile(normalized)) {
      await openGameFile(normalized);
    } else {
      _message = type == FileSystemEntityType.notFound
          ? 'That file or folder does not exist: $normalized'
          : 'Easy CHD converts .iso and .cue files, or folders that '
              'contain them.';
      _notify();
    }
  }

  /// The user chose the folder [path]: scans it and every subfolder.
  Future<void> openFolder(String path) async {
    if (_runInProgress) return;
    _message = null;

    // Without this check, p.normalize('') would give '.', the app's own
    // working folder.
    if (path.trim().isEmpty) {
      _message = 'Please drop a folder from your file manager.';
      _notify();
      return;
    }

    // p.normalize removes a trailing separator and any "." / ".." parts.
    final folder = p.normalize(path);
    final type = await FileSystemEntity.type(folder);
    // Checked again after the await: a run may have started in the meantime.
    if (_runInProgress) return;

    if (type != FileSystemEntityType.directory) {
      _message = type == FileSystemEntityType.notFound
          ? 'That folder does not exist: $folder'
          : 'Please choose a folder, not a file.';
      _notify();
      return;
    }

    await _openSource(folder: folder, scan: () => scanFolder(folder));
  }

  /// The user chose the single game file [path] (an `.iso` or a `.cue`):
  /// lists only that game, not the rest of its folder.
  Future<void> openGameFile(String path) async {
    if (_runInProgress) return;
    _message = null;

    final file = p.normalize(p.absolute(path.trim()));
    if (!isGameFile(file)) {
      _message = 'Please choose an .iso or .cue file.';
      _notify();
      return;
    }
    final isFile = await FileSystemEntity.isFile(file);
    // Checked again after the await: a run may have started in the meantime.
    if (_runInProgress) return;

    if (!isFile) {
      _message = 'That file does not exist: $file';
      _notify();
      return;
    }

    await _openSource(
      folder: p.dirname(file),
      singleGamePath: file,
      scan: () => scanGameFile(file),
    );
  }

  /// Shows [folder] (and [singleGamePath], for a single game) and lists the
  /// games that [scan] finds. Shared by [openFolder] and [openGameFile].
  Future<void> _openSource({
    required String folder,
    String? singleGamePath,
    required Future<List<Game>> Function() scan,
  }) async {
    final scanId = ++_scanId;
    _folder = folder;
    _singleGamePath = singleGamePath;
    _games = const [];
    _results.clear();
    _runTotal = 0;
    _setLive(LiveProgress.idle);
    _phase = AppPhase.scanning;
    _notify();

    try {
      final games = await scan();
      if (scanId != _scanId) return; // A newer folder replaced this one.
      _games = List.unmodifiable(games);
      _phase = AppPhase.ready;
      if (games.isEmpty) {
        _message = singleGamePath == null
            ? 'No .iso or .cue files were found in this folder.'
            : 'Could not read this game: $singleGamePath';
      }
    } catch (error) {
      if (scanId != _scanId) return;
      _folder = null;
      _singleGamePath = null;
      _phase = AppPhase.noFolder;
      _message = singleGamePath == null
          ? 'Could not read the folder: $error'
          : 'Could not read the game: $error';
    }
    _notify();
  }

  /// Starts a run, like the "Convert" button, and returns as soon as it has
  /// started (or why it did not).
  ///
  /// When "Delete originals after converting" is on, the user is asked first
  /// through [deleteConfirmer], with the number and total size of the games
  /// whose originals would be deleted. The run only starts after a "yes",
  /// and only if the same folder (or game) and the same list of games are
  /// still shown: the answer was about those. Used both by the home page and
  /// by agents, so an agent can never delete originals without the user's
  /// "yes" on screen.
  Future<StartOutcome> requestStart() async {
    if (_isShuttingDown || !canStartConversion) return StartOutcome.unavailable;

    if (_deleteOriginals) {
      final confirmer = deleteConfirmer;
      if (confirmer == null) return StartOutcome.declined;

      // Remembered here and compared once the question is answered.
      final source = sourcePath;
      final games = _games;
      // Only these games are converted, so only their originals can be
      // deleted (the others are skipped or fail right away).
      final convertible = games.where((game) => game.canConvert);
      final totalBytes =
          convertible.fold<int>(0, (sum, game) => sum + game.sizeBytes);

      _isAwaitingConfirmation = true;
      _notify();
      final bool confirmed;
      try {
        confirmed = await confirmer(
          gameCount: convertible.length,
          totalBytes: totalBytes,
        );
      } finally {
        _isAwaitingConfirmation = false;
        _notify();
      }
      if (!confirmed) return StartOutcome.declined;

      // `identical` asks "is it the very same list object?"; a new list is
      // made on every scan, so this catches any new scan.
      if (sourcePath != source || !identical(_games, games)) {
        _message =
            'The folder changed; please review it and press Convert again.';
        _notify();
        return StartOutcome.changedMeanwhile;
      }
      // Checked again: things may have changed while the question was open.
      if (_isShuttingDown || !canStartConversion) {
        return StartOutcome.unavailable;
      }
    }

    unawaited(startConversion());
    return StartOutcome.started;
  }

  /// Converts every game of [games], [concurrency] at a time, without asking
  /// anything (see [requestStart]).
  ///
  /// Returns when the run has ended ([AppPhase.finished]), including when it
  /// was paused and later resumed or cancelled. Does nothing once [shutdown]
  /// was called: the app is closing.
  Future<void> startConversion() async {
    final converter = _converter;
    final folder = _folder;
    if (_isShuttingDown ||
        !canStartConversion ||
        converter == null ||
        folder == null) {
      return;
    }

    final singleGamePath = _singleGamePath;
    final run = _Run(
      folder: folder,
      // Scans the same thing again at the end of the run: the folder, or
      // only the single game that was opened.
      rescan: singleGamePath == null
          ? () => scanFolder(folder)
          : () => scanGameFile(singleGamePath),
      converter: converter,
      games: _games,
      // The options cannot change during a run, so they are read once here.
      options: ConversionOptions(
        threads: threadsPerConversion,
        deleteOriginals: _deleteOriginals,
        // Without createdvd (chdman older than MAME 0.255), ISO games fail
        // right away with a clear reason. An unknown version is given the
        // benefit of the doubt.
        supportsCreateDvd: _chdmanInfo?.supportsCreateDvd ?? true,
      ),
    );
    _run = run;
    _runTotal = _games.length;
    _message = null;
    _results.clear();
    _isPausing = false;
    _isCancelling = false;
    _phase = AppPhase.converting;
    run.stopwatch.start();
    _startTimer(run);
    _updateLive(run);
    _notify();

    _pump();
    await run.ended.future;
  }

  /// Called when the user closes the window. Cancels the run, if any (see
  /// [cancel]), and waits until its games have stopped and the history was
  /// saved, so the converter can delete its half-written .chd before the app
  /// quits.
  ///
  /// Does not wait for the folder to be scanned again at the end of the run:
  /// nobody would see the list. That scan is skipped when the app was already
  /// closing before it began; if it is already running, it is simply not
  /// waited for.
  ///
  /// After this, [startConversion] and [resume] do nothing. Never throws.
  Future<void> shutdown() async {
    _isShuttingDown = true;
    final run = _run;
    if (run == null) return;
    try {
      _requestCancel(run);
      await run.historySaved.future;
    } catch (error) {
      debugPrint('Easy CHD: error while stopping the conversion: $error');
    }
  }

  /// Shows [message] to the user. Used by widgets for errors that happen
  /// outside the controller, such as a file dialog that failed to open.
  void showMessage(String message) {
    _message = message;
    _notify();
  }

  /// Hides the current [message] (the user closed it).
  void clearMessage() {
    if (_message == null) return;
    _message = null;
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _stopTimer();
    // Never leave chdman running for a screen that is gone. The run then
    // ends on its own: the history is still saved, nobody is notified.
    final run = _run;
    if (run != null && !run.isEnding) {
      _stopRun(run);
      _pump();
    }
    _live.dispose();
    super.dispose();
  }

  // ---- The scheduler -------------------------------------------------------------

  /// The heart of a run. Starts games from the queue while a slot is free
  /// (fewer than [concurrency] games running) and the user did not ask to
  /// pause or cancel. A game that would write the same .chd as a game being
  /// converted is passed over for now (see [_takeNextGame]). When no game is
  /// running anymore, the run pauses or ends (see [_whenIdle]).
  ///
  /// Called whenever a slot may have been freed or the plan changed: when
  /// the run starts, when a game ends, on resume and on cancel.
  void _pump() {
    final run = _run;
    if (run == null || run.isEnding) return;

    var startedAny = false;
    while (_phase == AppPhase.converting &&
        !_isPausing &&
        !_isCancelling &&
        run.active.length < _concurrency) {
      final game = _takeNextGame(run);
      // Nothing can start: the queue is empty, or every game in it waits for
      // a game being converted. The slot stays free until that game ends
      // (then _pump runs again).
      if (game == null) break;
      _startJob(run, game);
      startedAny = true;
    }
    // The queue got shorter, so [canPause] may have changed: tell the UI.
    if (startedAny) _notify();

    if (run.active.isEmpty) _whenIdle(run);
  }

  /// Removes and returns the first game in the queue of [run] that may start
  /// now, or returns null when there is none. The other games keep their
  /// order.
  ///
  /// A game may not start while another game that writes the same .chd is
  /// being converted: `X.iso` and `X.cue` in one folder both become `X.chd`,
  /// so they would also write the same temporary file. Once the first one
  /// has ended, the converter skips the second (the .chd exists now), or
  /// converts it if the first one failed.
  ///
  /// When no game is being converted, no game has to wait: so a run with
  /// games in the queue never gets stuck with nothing running.
  Game? _takeNextGame(_Run run) {
    final index = run.queue.indexWhere(
      (game) => !run.active.any(
        (job) => p.equals(job.game.chdPath, game.chdPath),
      ),
    );
    if (index == -1) return null;
    return run.queue.removeAt(index);
  }

  /// Called when no game of [run] is being converted.
  void _whenIdle(_Run run) {
    if (_isCancelling || run.queue.isEmpty) {
      unawaited(_finishRun(run));
    } else if (_isPausing) {
      _isPausing = false;
      _phase = AppPhase.paused;
      // Time spent paused does not count as converting time.
      run.stopwatch.stop();
      _stopTimer();
      _updateLive(run);
      _notify();
    }
    // Otherwise the run is already paused: nothing to do until resume().
  }

  /// Starts converting [game]. Does not wait for it to end.
  void _startJob(_Run run, Game game) {
    final job = _Job(game);
    run.active.add(job);
    _updateLive(run);
    unawaited(_runJob(run, job));
  }

  /// Converts the game of [job], records its result and lets the next game
  /// start.
  Future<void> _runJob(_Run run, _Job job) async {
    final result = await _convertOne(run, job);
    _results.add(result);
    run.active.remove(job);
    _countEndedJob(run, job, result);
    _notify();
    _updateLive(run);
    _pump();
  }

  /// Updates the byte counts of [run] (used by [_updateLive]) now that [job]
  /// has ended with [result].
  ///
  /// A converted game counts fully as done. A game that failed or was skipped
  /// only counts for the part chdman really did, and the rest of its size is
  /// taken off the run's total: that work will never be done. Counting its
  /// whole size as done instead would make a game that fails in one second
  /// look like gigabytes converted, and the time left far too short.
  static void _countEndedJob(_Run run, _Job job, ConversionResult result) {
    // Games chdman does not run for were never part of totalBytes.
    if (!job.game.canConvert) return;

    final size = job.game.sizeBytes;
    if (result.status == ResultStatus.ok) {
      run.finishedBytes += size;
    } else {
      // Rounded to whole bytes; done + not done is still exactly [size].
      final doneBytes = (size * _shareDone(job.progress)).round();
      run.finishedBytes += doneBytes;
      run.totalBytes -= size - doneBytes;
    }
  }

  Future<ConversionResult> _convertOne(_Run run, _Job job) async {
    final game = job.game;
    final stopwatch = Stopwatch()..start();
    try {
      return await run.converter.convert(
        game,
        run.options,
        onProgress: (progress) {
          // Only the progress widgets listen to this (no notifyListeners()).
          job.progress = progress;
          _updateLive(run);
        },
        cancel: run.cancelToken,
      );
    } catch (error) {
      // Converter.convert promises never to throw. This is only a safety
      // net so one unexpected bug cannot stop the whole run.
      return ConversionResult(
        gamePath: game.path,
        name: game.relativeName,
        status: ResultStatus.failed,
        originalBytes: game.sizeBytes,
        elapsed: stopwatch.elapsed,
        reason: 'Unexpected error: $error',
      );
    }
  }

  /// Starts no other game of [run], and kills chdman for the games being
  /// converted: the converter deletes their temporary files and returns a
  /// failed 'Cancelled' result for each of them.
  void _stopRun(_Run run) {
    _isCancelling = true;
    _isPausing = false;
    run.queue.clear();
    run.cancelToken.cancel();
  }

  /// Ends [run] once no game is being converted: saves the history and
  /// scans the folder again.
  Future<void> _finishRun(_Run run) async {
    // Set right away, so nothing can start, pause or cancel this run again.
    run.isEnding = true;
    run.stopwatch.stop();
    _stopTimer();
    _isPausing = false;
    // Also after a cancel while paused: the progress panel says
    // "Finishing…" and Convert stays disabled until the history is saved and
    // the folder scanned again.
    _phase = AppPhase.converting;
    _updateLive(run);
    _notify();

    try {
      // Saved first, so the run is in the history even if the app is closed
      // right now.
      await _saveHistory(
        HistorySession(
          startedAt: run.startedAt,
          folder: run.folder,
          // Converting time only: the time spent paused is not counted.
          elapsed: run.stopwatch.elapsed,
          results: List.of(_results),
        ),
      );
      // The games have stopped and the history is saved: closing the app
      // no longer has to wait for this run (see shutdown).
      run.historySaved.complete();

      // Scan again so the games converted just now show "Already converted"
      // and pressing "Convert" a second time only retries the failed ones.
      // A single game stays a single game: only that file is scanned.
      // Skipped when the app is closing: nobody would see the list.
      if (!_isShuttingDown && !_disposed) {
        try {
          _games = List.unmodifiable(await run.rescan());
        } catch (error) {
          debugPrint('Easy CHD: could not rescan the folder: $error');
        }
      }
    } finally {
      // In a finally block, so whoever waits for the run (startConversion,
      // cancel, shutdown) is never left waiting forever, even if something
      // above threw before historySaved was completed.
      if (!run.historySaved.isCompleted) run.historySaved.complete();
      _run = null;
      _isCancelling = false;
      _phase = AppPhase.finished;
      run.ended.complete();
      _notify();
    }
  }

  // ---- Live progress -------------------------------------------------------------

  /// Recomputes [live] for [run]. Called on every chdman progress line, when
  /// a game starts or ends, and once per second by [_timer].
  void _updateLive(_Run run) {
    // Bytes done so far: the finished games, plus the part already done of
    // the games being converted.
    var doneBytes = run.finishedBytes.toDouble();
    final jobs = <ActiveJob>[];
    for (final job in run.active) {
      jobs.add(ActiveJob(game: job.game, progress: job.progress));
      if (job.game.canConvert) {
        doneBytes += job.game.sizeBytes * _shareDone(job.progress);
      }
    }

    final double fraction;
    if (run.totalBytes <= 0) {
      // No bytes to convert: chdman runs for no game at all (all skipped,
      // or failing right away), or every game it ran for failed without
      // converting anything. Count games instead of bytes.
      fraction = _runTotal == 0 ? 0.0 : _results.length / _runTotal;
    } else {
      fraction = min(1.0, max(0.0, doneBytes / run.totalBytes));
    }

    final elapsed = run.stopwatch.elapsed;
    _setLive(
      LiveProgress(
        jobs: List.unmodifiable(jobs),
        completed: _results.length,
        total: _runTotal,
        fraction: fraction,
        elapsed: elapsed,
        // A run that is ending has nothing left to wait for.
        remaining: run.isEnding
            ? null
            : _estimateRemaining(elapsed, run.totalBytes, doneBytes),
      ),
    );
  }

  /// How much of one game is done, from 0 to 1, according to chdman's latest
  /// progress line. Compressing is most of the work (counted as 80 %),
  /// verifying is the rest (20 %).
  static double _shareDone(ChdmanProgress? progress) {
    if (progress == null) return 0.0;
    final part = min(100.0, max(0.0, progress.percent)) / 100;
    return switch (progress.phase) {
      ChdmanPhase.compressing => 0.8 * part,
      ChdmanPhase.verifying => 0.8 + 0.2 * part,
    };
  }

  /// Time left, assuming the rest goes as fast as what was done so far:
  /// `elapsed * bytesLeft / bytesDone`. Null during the first
  /// [_estimateWarmUp] and while nothing is done yet.
  static Duration? _estimateRemaining(
    Duration elapsed,
    int totalBytes,
    double doneBytes,
  ) {
    if (elapsed < _estimateWarmUp || doneBytes <= 0) return null;
    final bytesLeft = max(0.0, totalBytes - doneBytes);
    return Duration(
      microseconds: (elapsed.inMicroseconds * bytesLeft / doneBytes).round(),
    );
  }

  /// Sets [live], unless the controller was disposed.
  void _setLive(LiveProgress value) {
    if (!_disposed) _live.value = value;
  }

  void _startTimer(_Run run) {
    _timer?.cancel();
    if (_disposed) return;
    _timer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _updateLive(run),
    );
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  // ---- Helpers -------------------------------------------------------------------

  /// notifyListeners(), unless the controller was disposed.
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Switches to the chdman at [path], described by [info].
  void _useChdman(String path, ChdmanInfo info) {
    _chdmanPath = path;
    _chdmanInfo = info;
    _converter = _converterFactory(path);
  }

  /// Appends [session] to the history file. Never throws: losing one history
  /// entry is better than crashing at the end of a long run.
  Future<void> _saveHistory(HistorySession session) async {
    final storage = _storage;
    if (storage == null) return;
    try {
      await storage.appendSession(session);
    } catch (error) {
      debugPrint('Easy CHD: could not save the history: $error');
    }
  }
}

/// Everything that belongs to one run (one press of "Convert"). Thrown away
/// when the run has ended.
class _Run {
  _Run({
    required this.folder,
    required this.rescan,
    required this.converter,
    required this.options,
    required List<Game> games,
  })  : queue = List<Game>.of(games),
        totalBytes = games
            .where((game) => game.canConvert)
            .fold<int>(0, (sum, game) => sum + game.sizeBytes);

  final String folder;

  /// Lists the games again at the end of the run (see
  /// [ConversionController._finishRun]): the whole folder, or only the
  /// single game that was opened.
  final Future<List<Game>> Function() rescan;

  final Converter converter;
  final ConversionOptions options;

  /// Games not started yet, in list order. Usually the first one starts
  /// next, but a game may be passed over for a while (see
  /// [ConversionController._takeNextGame]), so this is a List: a game can be
  /// taken from the middle.
  final List<Game> queue;

  /// Games being converted right now, in the order they started.
  final List<_Job> active = [];

  /// One token for the whole run: cancelling it kills chdman for every game
  /// being converted.
  final CancelToken cancelToken = CancelToken();

  /// Converting time: stopped while the run is paused.
  final Stopwatch stopwatch = Stopwatch();

  final DateTime startedAt = DateTime.now();

  /// Bytes of work in this run. Starts as the sum of the sizes of the games
  /// chdman really runs for ([Game.canConvert]); skipped games do not count,
  /// they take no time. When a game fails or is skipped during the run, the
  /// part of it that was not done is taken off (see
  /// [ConversionController._countEndedJob]).
  int totalBytes;

  /// Bytes of [totalBytes] done by the games that have ended: the whole size
  /// of a converted game, only the part done of a game that failed.
  int finishedBytes = 0;

  /// True once the run is ending (saving the history, scanning the folder
  /// again). It can then no longer be paused, resumed or cancelled.
  bool isEnding = false;

  /// Completes once no game is being converted anymore and the history was
  /// saved, just before the folder is scanned again.
  /// [ConversionController.shutdown] waits for this one, so the app can
  /// close without waiting for the scan.
  final Completer<void> historySaved = Completer<void>();

  /// Completes when the run has fully ended (after the scan, too).
  final Completer<void> ended = Completer<void>();
}

/// A game being converted, with chdman's latest progress for it.
class _Job {
  _Job(this.game);

  final Game game;
  ChdmanProgress? progress;
}
