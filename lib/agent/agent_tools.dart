// What an AI agent can do with Easy CHD, as plain Dart methods that take
// simple arguments and return JSON-ready maps.
//
// Every method works on the same ConversionController as the window, so
// whatever an agent does shows up on screen right away, and the agent sees
// what the user does. agent_server.dart publishes these methods as MCP tools;
// they know nothing about HTTP or MCP, so they are easy to test.

import 'dart:async';
import 'dart:math';

import '../conversion_controller.dart';
import '../core/format.dart';
import '../core/models.dart';

/// A request an agent made that cannot be done, with a message that tells
/// the agent why (and usually what to do instead).
class AgentToolError implements Exception {
  const AgentToolError(this.message);

  final String message;

  @override
  String toString() => message;
}

class AgentTools {
  AgentTools(this.controller);

  final ConversionController controller;

  /// The longest [waitForRun] may wait in one call. Agents call it again to
  /// keep waiting; a shorter call also keeps HTTP clients from timing out.
  static const Duration maxWait = Duration(seconds: 120);

  /// The most runs [getHistory] returns.
  static const int maxHistory = 50;

  // ---- Reading ------------------------------------------------------------

  /// Everything about the app right now: what is open, chdman, the options,
  /// the games and the run in progress (if any).
  Map<String, Object?> getStatus() {
    final c = controller;
    final info = c.chdmanInfo;
    final live = c.live.value;
    final runActive =
        c.phase == AppPhase.converting || c.phase == AppPhase.paused;
    final remaining = live.remaining;
    return {
      'phase': c.phase.name,
      'folder': c.folder,
      'singleGame': c.singleGamePath,
      'message': c.message,
      'chdman': {
        'found': c.chdmanPath != null,
        'path': c.chdmanPath,
        'version': info?.version,
        // Unknown versions get the benefit of the doubt, like in the app.
        'supportsIso': info?.supportsCreateDvd ?? true,
      },
      'options': _options(),
      'games': {
        'total': c.games.length,
        'toConvert': c.convertibleCount,
        'alreadyConverted':
            c.games.where((game) => game.alreadyConverted).length,
        'cannotConvert': c.games.where((game) => game.problem != null).length,
        'totalSize': formatBytes(c.totalBytes),
      },
      'run': runActive || c.phase == AppPhase.finished
          ? {
              'completed': live.completed,
              'total': live.total,
              'percent': _round(live.fraction * 100),
              'elapsedSeconds': live.elapsed.inSeconds,
              'remainingSeconds': remaining?.inSeconds,
              'pausing': c.isPausing,
              'cancelling': c.isCancelling,
              'converting': [
                for (final job in live.jobs)
                  {
                    'game': job.game.relativeName,
                    'step': job.progress?.phase.name,
                    'percent': _round(job.progress?.percent ?? 0),
                  },
              ],
            }
          : null,
      'awaitingConfirmation': c.isAwaitingConfirmation,
      'canStart': c.canStartConversion,
      'canPause': c.canPause,
      'canResume': c.canResume,
      'canCancel': c.canCancel,
    };
  }

  /// The games that are open, with what will happen to each one.
  Map<String, Object?> listGames() {
    final c = controller;
    return {
      'folder': c.folder,
      'singleGame': c.singleGamePath,
      'games': [for (final game in c.games) _game(game)],
    };
  }

  /// The results of the current (or last) run, with totals.
  Map<String, Object?> getResults() {
    final c = controller;
    return {
      'phase': c.phase.name,
      'results': [for (final result in c.results) _result(result)],
      'totals': _totals(c.totals, c.live.value.elapsed),
    };
  }

  /// The [limit] most recent runs (newest first), with their results.
  Future<Map<String, Object?>> getHistory({int limit = 10}) async {
    final sessions = await controller.loadHistory();
    final count = min(max(limit, 1), maxHistory);
    return {
      'runs': [
        for (final session in sessions.take(count))
          {
            'startedAt': session.startedAt.toIso8601String(),
            'folder': session.folder,
            'totals': _totals(
              ResultTotals.of(session.results),
              session.elapsed,
            ),
            'results': [
              for (final result in session.results) _result(result),
            ],
          },
      ],
    };
  }

  // ---- Opening ------------------------------------------------------------

  /// Opens the folder [path] and lists every game in it and its subfolders.
  Future<Map<String, Object?>> openFolder(String path) async {
    _checkNoRun();
    await controller.openFolder(path);
    return _afterOpening('opened the folder $path');
  }

  /// Opens the single game [path] (an .iso or a .cue).
  Future<Map<String, Object?>> openGame(String path) async {
    _checkNoRun();
    await controller.openGameFile(path);
    return _afterOpening('opened the game $path');
  }

  // ---- Options and run control --------------------------------------------

  /// Changes the options. Arguments left null keep their value.
  Map<String, Object?> setOptions({int? concurrency, bool? deleteOriginals}) {
    _checkNoRun();
    if (concurrency != null) {
      if (concurrency < 1 || concurrency > 2) {
        throw const AgentToolError('concurrency must be 1 or 2.');
      }
      controller.setConcurrency(concurrency);
    }
    if (deleteOriginals != null) {
      controller.setDeleteOriginals(deleteOriginals);
    }
    _announce('changed the options');
    return {'options': _options()};
  }

  /// Starts converting the games that are open. Returns right away: follow
  /// the run with [getStatus] or [waitForRun].
  ///
  /// With "delete originals" on, the user must first say yes on screen;
  /// until then the answer is `awaiting_confirmation` (see [getStatus]).
  Future<Map<String, Object?>> startConversion() async {
    final c = controller;
    if (c.chdmanPath == null) {
      throw const AgentToolError(
        'chdman was not found. Ask the user to install it or to choose it in '
        'the app.',
      );
    }
    if (c.isAwaitingConfirmation) {
      throw const AgentToolError(
        'The user has not answered the "Delete originals?" question yet.',
      );
    }
    if (!c.canStartConversion) {
      throw AgentToolError(
        c.phase == AppPhase.converting || c.phase == AppPhase.paused
            ? 'A conversion is already in progress.'
            : 'There is no game to convert. Open a folder or a game first '
                '(games already converted or with problems are not '
                'converted).',
      );
    }

    final outcome = c.requestStart();
    // With "delete originals" on, requestStart waits for the user's answer.
    // The agent is not kept waiting: it can follow it with get_status.
    if (c.isAwaitingConfirmation) {
      unawaited(outcome.then((result) => _announceOutcome(result)));
      return {
        'result': 'awaiting_confirmation',
        'note': 'The user is being asked on screen to confirm deleting the '
            'originals. Use get_status or wait_for_run to follow it.',
      };
    }
    final result = await outcome;
    _announceOutcome(result);
    return {'result': _outcomeName(result), 'status': getStatus()};
  }

  /// Waits until no game is being converted (the run ended or paused) and
  /// no question is waiting for the user, or until [timeout] (at most
  /// [maxWait]). Returns the status, plus whether it timed out.
  Future<Map<String, Object?>> waitForRun({
    Duration timeout = const Duration(seconds: 60),
  }) async {
    final limit = timeout > maxWait
        ? maxWait
        : (timeout.isNegative ? Duration.zero : timeout);
    final c = controller;
    bool isBusy() =>
        c.phase == AppPhase.converting ||
        c.phase == AppPhase.scanning ||
        c.isAwaitingConfirmation;

    var timedOut = false;
    if (isBusy()) {
      final done = Completer<void>();
      void check() {
        if (!isBusy() && !done.isCompleted) done.complete();
      }

      c.addListener(check);
      try {
        await done.future.timeout(limit);
      } on TimeoutException {
        timedOut = true;
      } finally {
        c.removeListener(check);
      }
    }
    return {'timedOut': timedOut, 'status': getStatus()};
  }

  /// Like the Pause button: the games being converted finish, then the run
  /// waits for [resume].
  Map<String, Object?> pause() {
    if (!controller.canPause) {
      throw const AgentToolError(
        'Nothing to pause: there is no run, it is already pausing or paused, '
        'or no game is left waiting to start.',
      );
    }
    controller.pause();
    _announce('paused the conversion');
    return getStatus();
  }

  /// Like the Resume button.
  Map<String, Object?> resume() {
    if (!controller.canResume) {
      throw const AgentToolError('The conversion is not paused.');
    }
    controller.resume();
    _announce('resumed the conversion');
    return getStatus();
  }

  /// Like the Cancel button (without its question): stops chdman, deletes
  /// its unfinished files and ends the run. Games already done are kept.
  Future<Map<String, Object?>> cancel() async {
    if (!controller.canCancel) {
      throw const AgentToolError('There is no conversion to cancel.');
    }
    await controller.cancel();
    _announce('cancelled the conversion');
    return getStatus();
  }

  // ---- Helpers ------------------------------------------------------------

  /// Agents cannot change what is open (or the options) during a run, just
  /// like the user.
  void _checkNoRun() {
    final phase = controller.phase;
    if (phase == AppPhase.converting || phase == AppPhase.paused) {
      throw const AgentToolError(
        'A conversion is in progress. Wait for it to end, or cancel it first.',
      );
    }
    if (controller.isAwaitingConfirmation) {
      throw const AgentToolError(
        'The user has not answered the "Delete originals?" question yet.',
      );
    }
  }

  /// The answer to [openFolder] / [openGame]: an error when nothing could be
  /// opened, otherwise the games found.
  ///
  /// Opening clears the app's message first and only sets one when
  /// something went wrong (not a folder, no games found, ...), so a message
  /// means failure. On failure the controller may still show what was open
  /// before, which is why the message is checked and not the game list.
  Map<String, Object?> _afterOpening(String action) {
    final c = controller;
    final message = c.message;
    if (message != null) throw AgentToolError(message);
    if (c.phase == AppPhase.noFolder) {
      throw const AgentToolError('Nothing could be opened.');
    }
    _announce(action);
    return {...listGames(), 'canStart': c.canStartConversion};
  }

  /// Tells the user, in the app's message line, what an agent just did.
  /// Never hides a message the app is already showing (an error, say).
  void _announce(String action) {
    if (controller.message == null) {
      controller.showMessage('An agent $action.');
    }
  }

  void _announceOutcome(StartOutcome outcome) {
    switch (outcome) {
      case StartOutcome.started:
        _announce('started the conversion');
      case StartOutcome.declined:
      case StartOutcome.unavailable:
      case StartOutcome.changedMeanwhile:
        break;
    }
  }

  static String _outcomeName(StartOutcome outcome) => switch (outcome) {
        StartOutcome.started => 'started',
        StartOutcome.unavailable => 'unavailable',
        StartOutcome.declined => 'declined',
        StartOutcome.changedMeanwhile => 'changed_meanwhile',
      };

  Map<String, Object?> _options() => {
        'concurrency': controller.concurrency,
        'deleteOriginals': controller.deleteOriginals,
        'threadsPerConversion': controller.threadsPerConversion,
      };

  static Map<String, Object?> _game(Game game) => {
        'name': game.relativeName,
        'path': game.path,
        'kind': game.kind.name,
        'size': formatBytes(game.sizeBytes),
        'sizeBytes': game.sizeBytes,
        'status': game.problem != null
            ? 'cannot_convert'
            : game.alreadyConverted
                ? 'already_converted'
                : 'will_convert',
        'problem': game.problem,
        'cueFix': game.pendingCueFix?.toString(),
        'chdPath': game.chdPath,
      };

  static Map<String, Object?> _result(ConversionResult result) => {
        'name': result.name,
        'path': result.gamePath,
        'status': result.status.name,
        'originalSize': formatBytes(result.originalBytes),
        'chdSize': result.chdBytes == null
            ? null
            : formatBytes(result.chdBytes!),
        // Exact numbers too, so an agent can add up several runs.
        'originalBytes': result.originalBytes,
        'chdBytes': result.chdBytes,
        'savedPercent': result.status == ResultStatus.ok
            ? _round(result.savedPercent)
            : null,
        'seconds': result.elapsed.inSeconds,
        'reason': result.reason,
        'notes': result.notes,
      };

  static Map<String, Object?> _totals(ResultTotals totals, Duration time) => {
        'ok': totals.okCount,
        'failed': totals.failedCount,
        'skipped': totals.skippedCount,
        'originalSize': formatBytes(totals.originalBytes),
        'chdSize': formatBytes(totals.chdBytes),
        'savedPercent': _round(totals.savedPercent),
        'originalBytes': totals.originalBytes,
        'chdBytes': totals.chdBytes,
        'savedBytes': totals.savedBytes,
        'seconds': time.inSeconds,
      };

  /// [value] with one decimal, to keep the JSON short.
  static double _round(double value) => (value * 10).roundToDouble() / 10;
}
