// The single source of truth for the screen. Widgets read its getters and
// call its methods; it calls notifyListeners() whenever something changes.
//
// The one exception is chdman's progress, which changes several times per
// second: it has its own [ConversionController.progress] listenable, so only
// the progress panel is rebuilt for it, not the whole screen.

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

  /// A run is in progress: chdman is running, or the run is finishing
  /// (saving the history, scanning the folder again).
  converting,

  /// The run ended; results are on screen.
  finished,
}

class ConversionController extends ChangeNotifier {
  // ---- Private state ----------------------------------------------------------
  //
  // Every field has a usable default, so the getters below work even before
  // init() has finished (the UI is shown while init() is still running).

  AppPhase _phase = AppPhase.noFolder;
  bool _initialized = false;
  String? _chdmanPath;
  ChdmanInfo? _chdmanInfo;
  String? _folder;
  List<Game> _games = const [];
  final List<ConversionResult> _results = [];
  Game? _currentGame;
  int _runTotal = 0;
  String? _message;

  /// chdman's latest progress. A ValueNotifier only notifies the widgets
  /// that listen to it (see [progress]), not every listener of this
  /// controller.
  final ValueNotifier<ChdmanProgress?> _progress = ValueNotifier(null);

  /// Null when the settings folder could not be opened; the app then works
  /// without remembering anything.
  AppStorage? _storage;

  /// Null while chdman is unknown. Rebuilt whenever [_chdmanPath] changes.
  Converter? _converter;

  /// Increased on every [openFolder] call. A scan only applies its result if
  /// no newer scan was started meanwhile (the user may drop another folder
  /// while a big one is still being scanned).
  int _scanId = 0;

  /// Stops the running conversion (kills chdman). Null when no game is
  /// being converted.
  CancelToken? _cancelToken;

  /// The running conversion, so [shutdown] can wait for it to end. Null
  /// when no run is in progress.
  Future<void>? _runningConversion;

  /// True once [shutdown] was called: the app is closing.
  bool _isShuttingDown = false;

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

  /// The folder being converted, or null.
  String? get folder => _folder;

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

  /// Game currently being converted, or null (also while the run is
  /// finishing).
  Game? get currentGame => _currentGame;

  /// chdman's latest progress for [currentGame] (null until chdman reports
  /// something). Listen to it with a ValueListenableBuilder: this controller
  /// does NOT call notifyListeners() for progress updates.
  ValueListenable<ChdmanProgress?> get progress => _progress;

  /// The current value of [progress].
  ChdmanProgress? get currentProgress => _progress.value;

  /// A message for the user (e.g. "Please drop a folder, not a file"),
  /// or null. Cleared by the next action.
  String? get message => _message;

  /// Whether a run is in progress (chdman running, or the run finishing).
  bool get isConverting => _phase == AppPhase.converting;

  /// How many games chdman will really run for: the others are skipped
  /// (already converted) or fail right away (they have a [Game.problem]).
  int get convertibleCount => _games.where((game) => game.canConvert).length;

  /// Whether the "Convert" button should be enabled.
  bool get canStartConversion =>
      (_phase == AppPhase.ready || _phase == AppPhase.finished) &&
      _chdmanPath != null &&
      convertibleCount > 0;

  // ---- Actions -----------------------------------------------------------------

  /// Loads settings and looks for chdman. Call once at startup.
  Future<void> init() async {
    try {
      _storage = await AppStorage.open();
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
      final path = await findChdman(savedPath: savedPath);
      if (path != null) {
        final info = await probeChdman(path);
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
    notifyListeners();
  }

  /// The user pointed to chdman manually: check it, remember it and use it.
  Future<void> setChdmanPath(String path) async {
    if (isConverting) return;
    _message = null;

    if (!await FileSystemEntity.isFile(path)) {
      _message = 'That file does not exist: $path';
      notifyListeners();
      return;
    }

    // Runs the program once to read its version (and to make sure it
    // really is chdman).
    final info = await probeChdman(path);
    // Checked again after the awaits: a run may have started in the meantime.
    if (isConverting) return;

    if (info == null) {
      _message = "That file doesn't look like chdman.";
      notifyListeners();
      return;
    }

    _useChdman(path, info);
    notifyListeners();

    final storage = _storage;
    if (storage == null) return;
    try {
      await storage.saveChdmanPath(path);
    } catch (error) {
      // chdman is still used for this session, it just won't be remembered.
      debugPrint('Easy CHD: could not save the chdman path: $error');
    }
  }

  /// The user dropped or picked [path]. Must be a directory; scans it.
  Future<void> openFolder(String path) async {
    if (isConverting) return;
    _message = null;

    // Without this check, p.normalize('') would give '.', the app's own
    // working folder.
    if (path.trim().isEmpty) {
      _message = 'Please drop a folder from your file manager.';
      notifyListeners();
      return;
    }

    // p.normalize removes a trailing separator and any "." / ".." parts.
    final folder = p.normalize(path);
    final isDirectory = await FileSystemEntity.isDirectory(folder);
    // Checked again after the await: a run may have started in the meantime.
    if (isConverting) return;

    if (!isDirectory) {
      _message = 'Please drop a folder, not a file.';
      notifyListeners();
      return;
    }

    final scanId = ++_scanId;
    _folder = folder;
    _games = const [];
    _results.clear();
    _runTotal = 0;
    _currentGame = null;
    _progress.value = null;
    _phase = AppPhase.scanning;
    notifyListeners();

    try {
      final games = await scanFolder(folder);
      if (scanId != _scanId) return; // A newer folder replaced this one.
      _games = List.unmodifiable(games);
      _phase = AppPhase.ready;
      if (games.isEmpty) {
        _message = 'No .iso or .cue files were found in this folder.';
      }
    } catch (error) {
      if (scanId != _scanId) return;
      _folder = null;
      _phase = AppPhase.noFolder;
      _message = 'Could not read the folder: $error';
    }
    notifyListeners();
  }

  /// Converts every game of [games], one at a time.
  Future<void> startConversion() async {
    final converter = _converter;
    final folder = _folder;
    if (!canStartConversion || converter == null || folder == null) return;

    // The run is kept in a field so shutdown() can wait for it to end.
    final run = _runConversion(converter, folder);
    _runningConversion = run;
    try {
      await run;
    } finally {
      _runningConversion = null;
    }
  }

  /// Called when the user closes the window. Stops chdman (if a game is
  /// being converted) and waits until the run has really ended, so the
  /// converter can delete its half-written .chd before the app quits.
  /// Never throws.
  Future<void> shutdown() async {
    _isShuttingDown = true;
    _cancelToken?.cancel();

    final run = _runningConversion;
    if (run == null) return;
    try {
      await run;
    } catch (error) {
      debugPrint('Easy CHD: error while stopping the conversion: $error');
    }
  }

  /// Shows [message] to the user. Used by widgets for errors that happen
  /// outside the controller, such as a file dialog that failed to open.
  void showMessage(String message) {
    _message = message;
    notifyListeners();
  }

  /// Hides the current [message] (the user closed it).
  void clearMessage() {
    if (_message == null) return;
    _message = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  // ---- Helpers -------------------------------------------------------------------

  /// Switches to the chdman at [path], described by [info].
  void _useChdman(String path, ChdmanInfo info) {
    _chdmanPath = path;
    _chdmanInfo = info;
    _converter = Converter(Chdman(path));
  }

  /// The body of [startConversion].
  Future<void> _runConversion(Converter converter, String folder) async {
    final games = _games;
    final cancelToken = CancelToken();
    final options = ConversionOptions(
      threads: max(1, Platform.numberOfProcessors),
      deleteOriginals: false,
      // Without createdvd (chdman older than MAME 0.255), ISO games fail
      // right away with a clear reason. An unknown version is given the
      // benefit of the doubt.
      supportsCreateDvd: _chdmanInfo?.supportsCreateDvd ?? true,
    );
    final startedAt = DateTime.now();
    final stopwatch = Stopwatch()..start();

    _cancelToken = cancelToken;
    _runTotal = games.length;
    _message = null;
    _results.clear();
    _phase = AppPhase.converting;
    notifyListeners();

    for (final game in games) {
      // The app is closing (see shutdown): do not start the next game.
      if (cancelToken.isCancelled) break;

      _currentGame = game;
      _progress.value = null;
      notifyListeners();

      _results.add(await _convertOne(converter, game, options, cancelToken));
      notifyListeners();
    }

    stopwatch.stop();
    _cancelToken = null;

    // No game is being converted anymore, so the progress panel says
    // "Finishing…". The phase stays "converting" (Convert stays disabled)
    // until the history is saved and the folder scanned again.
    _currentGame = null;
    _progress.value = null;
    notifyListeners();

    // Saved first, so the run is in the history even if the app is closed
    // right now.
    await _saveHistory(
      HistorySession(
        startedAt: startedAt,
        folder: folder,
        elapsed: stopwatch.elapsed,
        results: List.of(_results),
      ),
    );

    // Scan again so the games converted just now show "Already converted"
    // and pressing "Convert" a second time only retries the failed ones.
    // Skipped when the app is closing: nobody would see the list.
    if (!_isShuttingDown) {
      try {
        _games = List.unmodifiable(await scanFolder(folder));
      } catch (error) {
        debugPrint('Easy CHD: could not rescan the folder: $error');
      }
    }

    _phase = AppPhase.finished;
    notifyListeners();
  }

  Future<ConversionResult> _convertOne(
    Converter converter,
    Game game,
    ConversionOptions options,
    CancelToken cancelToken,
  ) async {
    final stopwatch = Stopwatch()..start();
    try {
      return await converter.convert(
        game,
        options,
        onProgress: (progress) {
          // Only the progress panel listens to this (no notifyListeners()).
          _progress.value = progress;
        },
        cancel: cancelToken,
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
