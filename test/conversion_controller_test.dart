// Tests for ConversionController's runs: one or two games at a time, games
// that make the same .chd, pause, resume, cancel, shutdown, live progress
// and history.
//
// No real chdman, PATH lookup or app folder is used: the controller gets a
// fake converter whose games only end when the test says so, and a storage
// in a temporary folder. The games themselves are small real .iso files, so
// the real folder scanner is used.

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:easy_chd/conversion_controller.dart';
import 'package:easy_chd/core/app_storage.dart';
import 'package:easy_chd/core/chdman.dart';
import 'package:easy_chd/core/converter.dart';
import 'package:easy_chd/core/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// One call to [FakeConverter.convert]: a game "being converted" until the
/// test decides how it ends.
class FakeJob {
  FakeJob(this.game, this.options, this.cancel, this._onProgress);

  final Game game;
  final ConversionOptions options;
  final CancelToken? cancel;
  final void Function(ChdmanProgress progress)? _onProgress;
  final Completer<ConversionResult> _result = Completer<ConversionResult>();

  /// What convert() returned to the controller.
  Future<ConversionResult> get result => _result.future;

  bool get isDone => _result.isCompleted;

  /// Pretends chdman printed a progress line.
  void report(ChdmanPhase phase, double percent) =>
      _onProgress?.call(ChdmanProgress(phase, percent));

  /// The game was converted successfully.
  void succeed() => finish(ResultStatus.ok, chdBytes: game.sizeBytes ~/ 2);

  /// Ends the conversion with [status]. Does nothing if it already ended.
  void finish(ResultStatus status, {String? reason, int? chdBytes}) {
    if (_result.isCompleted) return;
    _result.complete(
      ConversionResult(
        gamePath: game.path,
        name: game.relativeName,
        status: status,
        originalBytes: game.sizeBytes,
        chdBytes: chdBytes,
        elapsed: const Duration(seconds: 1),
        reason: reason,
      ),
    );
  }
}

/// A stand-in for the real [Converter] (`implements` gives it the same
/// public members without any of its code). Each game waits until the test
/// ends it through its [FakeJob].
class FakeConverter implements Converter {
  @override
  final Chdman chdman = Chdman('fake');

  /// Every convert() call, in the order the games were started.
  final List<FakeJob> jobs = [];

  /// The most games that were being converted at the same time.
  int maxRunning = 0;

  /// Names of the games started so far, e.g. `['A', 'B']`.
  List<String> get startedNames =>
      [for (final job in jobs) job.game.displayName];

  /// File names of the games started so far, e.g. `['X.cue', 'Y.iso']`.
  /// Unlike [startedNames], tells `X.iso` and `X.cue` apart.
  List<String> get startedFiles =>
      [for (final job in jobs) p.basename(job.game.path)];

  /// The job of the game called [name] ('A' for A.iso).
  FakeJob jobFor(String name) =>
      jobs.singleWhere((job) => job.game.displayName == name);

  /// The job of the game whose file is called [fileName] ('X.cue').
  FakeJob jobForFile(String fileName) =>
      jobs.singleWhere((job) => p.basename(job.game.path) == fileName);

  @override
  Future<ConversionResult> convert(
    Game game,
    ConversionOptions options, {
    void Function(ChdmanProgress progress)? onProgress,
    CancelToken? cancel,
  }) {
    final job = FakeJob(game, options, cancel, onProgress);
    jobs.add(job);

    if (!game.canConvert) {
      // Like the real converter: nothing to run, the result comes right away.
      job.finish(
        ResultStatus.skipped,
        reason: 'A .chd with this name already exists',
      );
      return job.result;
    }

    final running = jobs.where((other) => !other.isDone).length;
    maxRunning = max(maxRunning, running);
    // Like the real converter: Cancel kills chdman and the game fails.
    cancel?.onCancel(
      () => job.finish(ResultStatus.failed, reason: 'Cancelled'),
    );
    return job.result;
  }
}

/// Records every periodic timer created by the code given to [run], so a
/// test can check whether the controller's 1-second timer is running.
///
/// It works with a Zone: Dart creates every timer through the current zone,
/// and this zone writes down the periodic ones before creating them.
class TimerRecorder {
  final List<Timer> _timers = [];

  late final Zone _zone = Zone.current.fork(
    specification: ZoneSpecification(
      createPeriodicTimer: (self, parent, zone, period, callback) {
        final timer = parent.createPeriodicTimer(zone, period, callback);
        _timers.add(timer);
        return timer;
      },
    ),
  );

  T run<T>(T Function() body) => _zone.run(body);

  /// How many of the recorded timers are still running.
  int get activeCount => _timers.where((timer) => timer.isActive).length;
}

/// A real [AppStorage] that also tells the test when a run was saved in the
/// history.
class SignallingStorage extends AppStorage {
  SignallingStorage(super.directory);

  /// Completes once [appendSession] has written the history file.
  final Completer<void> sessionSaved = Completer<void>();

  @override
  Future<void> appendSession(HistorySession session) async {
    await super.appendSession(session);
    if (!sessionSaved.isCompleted) sessionSaved.complete();
  }
}

/// Writes a file of [size] bytes called [name] in [folder].
Future<File> writeFile(Directory folder, String name, int size) =>
    File(p.join(folder.path, name)).writeAsBytes(List<int>.filled(size, 0));

/// Lets the controller react to what the test just did (a game ending, for
/// example). The fake converter does no real work, so a few turns of the
/// event loop are enough.
Future<void> settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// The names of the games in [jobs], e.g. `['A', 'B']`.
List<String> namesOf(List<ActiveJob> jobs) =>
    [for (final job in jobs) job.game.displayName];

/// The file names of the games in [jobs], e.g. `['X.cue', 'Y.iso']`.
List<String> fileNamesOf(List<ActiveJob> jobs) =>
    [for (final job in jobs) p.basename(job.game.path)];

/// A history entry without games.
HistorySession emptySession(String folder, DateTime startedAt) =>
    HistorySession(
      startedAt: startedAt,
      folder: folder,
      elapsed: Duration.zero,
      results: const [],
    );

void main() {
  late Directory tempDir;
  late Directory gamesDir;
  late Directory storageDir;
  late String chdmanPath;
  late FakeConverter fake;
  late ConversionController controller;

  /// A controller that uses [converter] and a storage in [storageDir].
  ConversionController newController(
    FakeConverter converter, {
    StorageOpener? openStorage,
  }) =>
      ConversionController(
        converterFactory: (_) => converter,
        probe: (_) async => const ChdmanInfo(version: '0.289'),
        finder: ({savedPath}) async => null,
        openStorage: openStorage ?? (() async => AppStorage(storageDir)),
      );

  /// Gets [c] ready to convert: init, choose chdman, open the games folder.
  Future<void> prepare(ConversionController c) async {
    await c.init();
    await c.setChdmanPath(chdmanPath);
    await c.openFolder(gamesDir.path);
  }

  /// Opens, in [controller], another folder with X.cue (+ X.bin), X.iso and
  /// Y.iso, listed in that order. X.cue and X.iso both become X.chd, so they
  /// would also write the same temporary file.
  Future<void> openSameNameFolder() async {
    final folder =
        await Directory(p.join(tempDir.path, 'same-name')).create();
    await writeFile(folder, 'X.bin', 2000);
    await File(p.join(folder.path, 'X.cue')).writeAsString(
      'FILE "X.bin" BINARY\n  TRACK 01 MODE1/2352\n    INDEX 01 00:00:00\n',
    );
    await writeFile(folder, 'X.iso', 1000);
    await writeFile(folder, 'Y.iso', 3000);

    await controller.openFolder(folder.path);
    expect(
      controller.games.map((game) => game.relativeName),
      ['X.cue', 'X.iso', 'Y.iso'],
    );
    expect(controller.games.every((game) => game.canConvert), isTrue);
  }

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('easy_chd_controller_');
    gamesDir = await Directory(p.join(tempDir.path, 'games')).create();
    storageDir = await Directory(p.join(tempDir.path, 'storage')).create();
    chdmanPath = (await writeFile(tempDir, 'chdman', 1)).path;
    // Different sizes, so live.fraction can be checked. Listed as A, B, C.
    await writeFile(gamesDir, 'A.iso', 1000);
    await writeFile(gamesDir, 'B.iso', 3000);
    await writeFile(gamesDir, 'C.iso', 2000);

    fake = FakeConverter();
    controller = newController(fake);
    await prepare(controller);
  });

  tearDown(() async {
    controller.dispose();
    await tempDir.delete(recursive: true);
  });

  test('the test setup gives a controller ready to convert', () {
    expect(controller.chdmanPath, chdmanPath);
    expect(controller.phase, AppPhase.ready);
    expect(controller.games.map((game) => game.displayName), ['A', 'B', 'C']);
    expect(controller.canStartConversion, isTrue);
  });

  group('options', () {
    test('defaults: keep originals, one game at a time, every core', () {
      expect(controller.deleteOriginals, isFalse);
      expect(controller.concurrency, 1);
      expect(
        controller.threadsPerConversion,
        max(1, Platform.numberOfProcessors),
      );
      expect(controller.live.value.jobs, isEmpty);
    });

    test('concurrency is clamped to 1..2 and splits the cores', () {
      controller.setConcurrency(5);
      expect(controller.concurrency, 2);
      expect(
        controller.threadsPerConversion,
        max(1, Platform.numberOfProcessors ~/ 2),
      );

      controller.setConcurrency(0);
      expect(controller.concurrency, 1);
    });

    test('are passed to the converter', () async {
      controller.setDeleteOriginals(true);
      expect(controller.deleteOriginals, isTrue);

      final run = controller.startConversion();
      final options = fake.jobFor('A').options;
      expect(options.deleteOriginals, isTrue);
      expect(options.threads, controller.threadsPerConversion);
      expect(options.supportsCreateDvd, isTrue); // chdman 0.289

      await controller.cancel();
      await run;
    });

    test('cannot change during a run, paused or not', () async {
      final folderBefore = controller.folder;
      final run = controller.startConversion();

      controller.setConcurrency(2);
      controller.setDeleteOriginals(true);
      expect(controller.concurrency, 1);
      expect(controller.deleteOriginals, isFalse);
      expect(fake.startedNames, ['A']);

      controller.pause();
      fake.jobFor('A').succeed();
      await settle();
      expect(controller.phase, AppPhase.paused);

      controller.setConcurrency(2);
      controller.setDeleteOriginals(true);
      expect(controller.concurrency, 1);
      expect(controller.deleteOriginals, isFalse);
      // No other folder can be opened while paused either.
      await controller.openFolder(tempDir.path);
      expect(controller.folder, folderBefore);
      expect(controller.phase, AppPhase.paused);

      await controller.cancel();
      await run;
      controller.setConcurrency(2);
      expect(controller.concurrency, 2);
    });
  });

  group('runs', () {
    test('concurrency 1 converts the games one at a time, in order', () async {
      final run = controller.startConversion();
      expect(controller.phase, AppPhase.converting);
      expect(controller.runTotal, 3);
      expect(fake.startedNames, ['A']);
      expect(namesOf(controller.live.value.jobs), ['A']);

      fake.jobFor('A').succeed();
      await settle();
      expect(fake.startedNames, ['A', 'B']);
      expect(controller.results, hasLength(1));
      expect(controller.live.value.completed, 1);

      fake.jobFor('B').succeed();
      await settle();
      fake.jobFor('C').succeed();
      await run;

      expect(controller.phase, AppPhase.finished);
      expect(
        controller.results.map((result) => result.name),
        ['A.iso', 'B.iso', 'C.iso'],
      );
      expect(fake.maxRunning, 1);
      expect(controller.live.value.jobs, isEmpty);

      final history = await controller.loadHistory();
      expect(history, hasLength(1));
      expect(history.single.folder, controller.folder);
      expect(history.single.results, hasLength(3));
    });

    test('concurrency 2 never runs more than two games at once', () async {
      controller.setConcurrency(2);
      final run = controller.startConversion();
      expect(fake.startedNames, ['A', 'B']);
      expect(namesOf(controller.live.value.jobs), ['A', 'B']);

      // B ends first: C takes its slot.
      fake.jobFor('B').succeed();
      await settle();
      expect(fake.startedNames, ['A', 'B', 'C']);
      expect(namesOf(controller.live.value.jobs), ['A', 'C']);

      fake.jobFor('A').succeed();
      fake.jobFor('C').succeed();
      await run;

      expect(fake.maxRunning, 2);
      // In the order they finished.
      expect(
        controller.results.map((result) => result.name),
        ['B.iso', 'A.iso', 'C.iso'],
      );
      for (final job in fake.jobs) {
        expect(job.options.threads, controller.threadsPerConversion);
      }
    });

    test('two games that make the same .chd never run at the same time',
        () async {
      await openSameNameFolder();

      // Every change in the games being converted is published to live:
      // remember if X.cue and X.iso were ever there together.
      var sameChdAtOnce = false;
      void checkRunning() {
        final running = fileNamesOf(controller.live.value.jobs);
        if (running.contains('X.cue') && running.contains('X.iso')) {
          sameChdAtOnce = true;
        }
      }

      controller.live.addListener(checkRunning);

      controller.setConcurrency(2);
      final run = controller.startConversion();
      // X.iso must wait for X.cue, so Y.iso (another name) takes the
      // second slot.
      expect(fake.startedFiles, ['X.cue', 'Y.iso']);
      expect(fileNamesOf(controller.live.value.jobs), ['X.cue', 'Y.iso']);

      // Y.iso ends while X.cue still runs: X.iso still waits, so the free
      // slot stays empty.
      fake.jobForFile('Y.iso').succeed();
      await settle();
      expect(fake.startedFiles, ['X.cue', 'Y.iso']);
      expect(fileNamesOf(controller.live.value.jobs), ['X.cue']);
      expect(controller.phase, AppPhase.converting);

      // X.cue ends: now X.iso may start. (The real converter would skip it,
      // since X.chd exists by then.)
      fake.jobForFile('X.cue').succeed();
      await settle();
      expect(fake.startedFiles, ['X.cue', 'Y.iso', 'X.iso']);
      expect(fileNamesOf(controller.live.value.jobs), ['X.iso']);

      fake.jobForFile('X.iso').finish(
            ResultStatus.skipped,
            reason: 'A .chd with this name already exists',
          );
      await run;
      controller.live.removeListener(checkRunning);

      expect(controller.phase, AppPhase.finished);
      expect(
        controller.results.map((result) => result.name),
        ['Y.iso', 'X.cue', 'X.iso'],
      );
      expect(fake.maxRunning, 2);
      expect(sameChdAtOnce, isFalse);
    });

    test('shutdown stops the run and waits for it to end', () async {
      final run = controller.startConversion();
      await controller.shutdown();

      expect(controller.phase, AppPhase.finished);
      expect(controller.results.single.reason, 'Cancelled');
      expect(fake.startedNames, ['A']);
      await run;
    });

    test('shutdown right after the last game ends: history saved, no rescan',
        () async {
      final gamesBefore = controller.games;
      final run = controller.startConversion();
      fake.jobFor('A').succeed();
      await settle();
      fake.jobFor('B').succeed();
      await settle();

      // Called before the controller has even seen that C ended.
      fake.jobFor('C').succeed();
      await controller.shutdown();

      expect(controller.phase, AppPhase.finished);
      expect(
        controller.results.map((result) => result.status),
        [ResultStatus.ok, ResultStatus.ok, ResultStatus.ok],
      );
      // The folder was not scanned again: still the same list object.
      expect(controller.games, same(gamesBefore));
      final history = await controller.loadHistory();
      expect(history.single.results, hasLength(3));
      await run;
    });

    test('shutdown during the rescan at the end of a run does not wait for it',
        () async {
      final storage = SignallingStorage(storageDir);
      final otherFake = FakeConverter();
      final other = newController(otherFake, openStorage: () async => storage);
      addTearDown(other.dispose);
      await prepare(other);

      var runEnded = false;
      final run = other.startConversion();
      unawaited(run.then((_) => runEnded = true));
      otherFake.jobFor('A').succeed();
      await settle();
      otherFake.jobFor('B').succeed();
      await settle();
      // No settle() after the last game: that could let the whole end of
      // the run happen before the test looks.
      otherFake.jobFor('C').succeed();

      // The history is saved first, then the folder is scanned again.
      await storage.sessionSaved.future;
      // A zero-length timer only fires once every pending microtask has run,
      // so by then the controller has gone past saving the history and
      // started the rescan. The rescan reads the disk, which needs more
      // turns of the event loop than that, so it is still going on.
      await Future<void>.delayed(Duration.zero);
      expect(other.phase, AppPhase.converting); // Still finishing.
      expect(runEnded, isFalse);

      // The history is already saved, so shutdown returns at once. If it
      // waited for the rescan, the run would have ended when it returns.
      await other.shutdown();
      expect(runEnded, isFalse);
      expect(other.phase, AppPhase.converting);

      // The rescan still ends on its own.
      await run;
      expect(other.phase, AppPhase.finished);
      expect(await other.loadHistory(), hasLength(1));
    });

    test('startConversion and resume do nothing after shutdown', () async {
      await controller.shutdown();
      expect(controller.canStartConversion, isTrue);

      await controller.startConversion();
      controller.resume();
      expect(fake.jobs, isEmpty);
      expect(controller.phase, AppPhase.ready);
      expect(controller.live.value, same(LiveProgress.idle));
    });
  });

  group('pause and resume', () {
    test('pause lets the running game finish and starts no other', () async {
      final run = controller.startConversion();
      controller.pause();
      expect(controller.isPausing, isTrue);
      expect(controller.phase, AppPhase.converting);
      expect(controller.canPause, isFalse);
      expect(controller.canResume, isTrue);
      expect(controller.canCancel, isTrue);

      fake.jobFor('A').succeed();
      await settle();
      expect(controller.phase, AppPhase.paused);
      expect(controller.isPausing, isFalse);
      expect(fake.startedNames, ['A']); // B did not start.
      expect(controller.results, hasLength(1));
      expect(controller.live.value.jobs, isEmpty);
      expect(controller.canPause, isFalse);
      expect(controller.canResume, isTrue);
      expect(controller.canCancel, isTrue);

      // The time spent paused is not counted as converting time.
      final elapsedWhenPaused = controller.live.value.elapsed;
      const pauseLength = Duration(milliseconds: 40);
      await Future<void>.delayed(pauseLength);

      controller.resume();
      expect(controller.phase, AppPhase.converting);
      expect(controller.canPause, isTrue);
      expect(controller.canResume, isFalse);
      expect(fake.startedNames, ['A', 'B']);
      expect(
        controller.live.value.elapsed - elapsedWhenPaused,
        lessThan(pauseLength),
      );

      fake.jobFor('B').succeed();
      await settle();
      fake.jobFor('C').succeed();
      await run;
      expect(controller.phase, AppPhase.finished);
      expect(controller.results, hasLength(3));
    });

    test('resume before the running game ends withdraws the pause', () async {
      final run = controller.startConversion();
      controller.pause();
      controller.resume();
      expect(controller.isPausing, isFalse);
      expect(controller.canPause, isTrue);

      fake.jobFor('A').succeed();
      await settle();
      expect(controller.phase, AppPhase.converting);
      expect(fake.startedNames, ['A', 'B']);

      await controller.cancel();
      await run;
    });

    test('with two at once, pause waits for both; resume fills the free slot',
        () async {
      controller.setConcurrency(2);
      final run = controller.startConversion();
      controller.pause();

      fake.jobFor('A').succeed();
      await settle();
      // B still runs: not paused yet, and C did not start.
      expect(controller.phase, AppPhase.converting);
      expect(controller.isPausing, isTrue);
      expect(fake.startedNames, ['A', 'B']);

      controller.resume();
      expect(controller.isPausing, isFalse);
      expect(fake.startedNames, ['A', 'B', 'C']);
      expect(namesOf(controller.live.value.jobs), ['B', 'C']);

      fake.jobFor('B').succeed();
      fake.jobFor('C').succeed();
      await run;
      expect(controller.results, hasLength(3));
    });

    test('canPause only while games are waiting to start', () async {
      // The UI reads canPause when the controller notifies its listeners.
      final seen = <bool>[];
      controller.addListener(() => seen.add(controller.canPause));

      final run = controller.startConversion();
      expect(controller.canPause, isTrue); // B and C are waiting.

      fake.jobFor('A').succeed();
      await settle();
      expect(controller.canPause, isTrue); // C is waiting.

      fake.jobFor('B').succeed();
      await settle();
      // C, the last game, is running: pausing would hold nothing back.
      expect(namesOf(controller.live.value.jobs), ['C']);
      expect(controller.canPause, isFalse);
      expect(seen.last, isFalse); // The UI was told.
      controller.pause();
      expect(controller.isPausing, isFalse);

      fake.jobFor('C').succeed();
      await run;
    });

    test('with two at once, canPause is false once nothing waits', () async {
      controller.setConcurrency(2);
      final run = controller.startConversion();
      expect(controller.canPause, isTrue); // C is waiting.

      fake.jobFor('A').succeed();
      await settle();
      // B and C run, no game is left in the queue.
      expect(namesOf(controller.live.value.jobs), ['B', 'C']);
      expect(controller.canPause, isFalse);

      fake.jobFor('B').succeed();
      fake.jobFor('C').succeed();
      await run;
    });

    test('pause, resume and cancel while a game waits for the same .chd',
        () async {
      await openSameNameFolder();
      controller.setConcurrency(2);
      final run = controller.startConversion();
      fake.jobForFile('Y.iso').succeed();
      await settle();
      // Only X.cue runs; X.iso waits for it.
      expect(fileNamesOf(controller.live.value.jobs), ['X.cue']);
      expect(controller.canPause, isTrue);

      controller.pause();
      fake.jobForFile('X.cue').succeed();
      await settle();
      expect(controller.phase, AppPhase.paused);
      expect(fake.startedFiles, ['X.cue', 'Y.iso']); // X.iso did not start.

      controller.resume();
      expect(controller.phase, AppPhase.converting);
      expect(fileNamesOf(controller.live.value.jobs), ['X.iso']);
      expect(controller.canPause, isFalse); // X.iso is the last game.

      await controller.cancel();
      await run;
      expect(controller.phase, AppPhase.finished);
      expect(controller.results.last.reason, 'Cancelled');
    });
  });

  group('cancel', () {
    test('while converting: kills the running game and starts no other',
        () async {
      final run = controller.startConversion();
      fake.jobFor('A').succeed();
      await settle();
      final b = fake.jobFor('B');
      b.report(ChdmanPhase.compressing, 30);

      final cancelling = controller.cancel();
      expect(controller.isCancelling, isTrue);
      expect(b.cancel?.isCancelled, isTrue);
      expect(controller.canCancel, isFalse);
      expect(controller.canPause, isFalse);
      expect(controller.canResume, isFalse);

      await cancelling;
      expect(controller.phase, AppPhase.finished);
      expect(controller.isCancelling, isFalse);
      expect(fake.startedNames, ['A', 'B']); // C never started.
      expect(
        controller.results.map((result) => result.status),
        [ResultStatus.ok, ResultStatus.failed],
      );
      expect(controller.results.last.reason, 'Cancelled');
      expect(controller.live.value.jobs, isEmpty);
      expect(controller.live.value.remaining, isNull);
      await run; // startConversion() has returned too.

      final history = await controller.loadHistory();
      expect(history, hasLength(1));
      expect(
        history.single.results.map((result) => result.reason),
        [null, 'Cancelled'],
      );
    });

    test('while paused: ends the run right away', () async {
      final run = controller.startConversion();
      controller.pause();
      fake.jobFor('A').succeed();
      await settle();
      expect(controller.phase, AppPhase.paused);
      expect(controller.canCancel, isTrue);

      await controller.cancel();
      expect(controller.phase, AppPhase.finished);
      expect(fake.startedNames, ['A']);
      expect(controller.results, hasLength(1));
      await run;

      final history = await controller.loadHistory();
      expect(history.single.results.single.status, ResultStatus.ok);
    });
  });

  group('live progress', () {
    test('fraction is weighted by game size and chdman progress', () async {
      // D was converted before: it is skipped and its size does not count.
      await writeFile(gamesDir, 'D.iso', 4000);
      await writeFile(gamesDir, 'D.chd', 10);
      await controller.openFolder(gamesDir.path);
      expect(controller.games.last.alreadyConverted, isTrue);

      LiveProgress live() => controller.live.value;
      // A + B + C; D is not counted.
      const runBytes = 6000;

      final run = controller.startConversion();
      expect(live().total, 4);
      expect(live().completed, 0);
      expect(live().fraction, 0.0);

      // Compressing is 80 % of a game, verifying the other 20 %.
      final a = fake.jobFor('A');
      a.report(ChdmanPhase.compressing, 50);
      expect(
        live().jobs.single.progress,
        const ChdmanProgress(ChdmanPhase.compressing, 50),
      );
      expect(live().fraction, closeTo(1000 * 0.8 * 0.5 / runBytes, 1e-9));

      a.report(ChdmanPhase.verifying, 50);
      expect(live().fraction, closeTo(1000 * 0.9 / runBytes, 1e-9));

      a.succeed();
      await settle();
      expect(live().completed, 1);
      expect(namesOf(live().jobs), ['B']);
      expect(live().fraction, closeTo(1000 / runBytes, 1e-9));

      fake.jobFor('B').report(ChdmanPhase.compressing, 100);
      expect(
        live().fraction,
        closeTo((1000 + 3000 * 0.8) / runBytes, 1e-9),
      );
      // Not enough converting time yet for an estimate.
      expect(live().remaining, isNull);

      fake.jobFor('B').succeed();
      await settle();
      fake.jobFor('C').succeed();
      await run; // D is skipped right away, then the run ends.

      expect(controller.results.last.status, ResultStatus.skipped);
      expect(live().completed, 4);
      expect(live().fraction, 1.0);
      expect(live().jobs, isEmpty);
    });

    test('a game that fails only counts for the work really done', () async {
      // The time left is computed from the same bytes done and total, but it
      // is not checked here: there is no estimate before 15 s of converting.
      LiveProgress live() => controller.live.value;
      final run = controller.startConversion(); // A 1000, B 3000, C 2000.

      // A fails right away (for example a broken file): nothing was
      // converted, and its 1000 bytes are no longer work to do.
      fake.jobFor('A').finish(ResultStatus.failed, reason: 'Broken');
      await settle();
      expect(live().completed, 1);
      expect(live().fraction, 0.0);

      // B fails halfway through compressing: 3000 * 0.8 * 0.5 = 1200 bytes
      // were really converted, the other 1800 leave the total.
      final b = fake.jobFor('B');
      b.report(ChdmanPhase.compressing, 50);
      expect(live().fraction, closeTo(1200 / 5000, 1e-9));
      b.finish(ResultStatus.failed, reason: 'chdman failed');
      await settle();
      expect(live().fraction, closeTo(1200 / (1200 + 2000), 1e-9));

      final c = fake.jobFor('C');
      c.report(ChdmanPhase.compressing, 50);
      expect(live().fraction, closeTo((1200 + 800) / 3200, 1e-9));
      c.succeed();
      await run;
      expect(live().fraction, 1.0);
    });

    test('when every game fails right away, the fraction still ends at 1',
        () async {
      LiveProgress live() => controller.live.value;
      final run = controller.startConversion();

      fake.jobFor('A').finish(ResultStatus.failed, reason: 'Broken');
      await settle();
      fake.jobFor('B').finish(ResultStatus.failed, reason: 'Broken');
      await settle();
      // Nothing was converted: only C's 2000 bytes are left to do.
      expect(live().fraction, 0.0);

      // Now no byte is left at all: games are counted instead.
      fake.jobFor('C').finish(ResultStatus.failed, reason: 'Broken');
      await run;
      expect(live().completed, 3);
      expect(live().fraction, 1.0);
      expect(live().remaining, isNull);
    });

    test('is back to idle when another folder is opened', () async {
      final run = controller.startConversion();
      await controller.cancel();
      await run;
      expect(controller.live.value.total, 3);

      await controller.openFolder(gamesDir.path);
      expect(controller.live.value, same(LiveProgress.idle));
    });
  });

  group('single game and openPath', () {
    test('openGameFile lists only that game of its folder', () async {
      final b = p.join(gamesDir.path, 'B.iso');

      await controller.openGameFile(b);

      expect(controller.phase, AppPhase.ready);
      expect(controller.games.map((game) => game.relativeName), ['B.iso']);
      expect(controller.folder, gamesDir.path);
      expect(controller.singleGamePath, b);
      expect(controller.sourcePath, b);
      expect(controller.message, isNull);
    });

    test('a single game stays alone after its run', () async {
      final b = p.join(gamesDir.path, 'B.iso');
      await controller.openGameFile(b);

      final run = controller.startConversion();
      expect(controller.runTotal, 1);
      expect(fake.startedNames, ['B']);
      fake.jobFor('B').succeed();
      await run;

      expect(controller.phase, AppPhase.finished);
      // The end-of-run scan looked at B.iso only, not at A.iso and C.iso.
      expect(controller.games.map((game) => game.relativeName), ['B.iso']);
      expect(controller.singleGamePath, b);
      final history = await controller.loadHistory();
      expect(history.first.folder, gamesDir.path);
    });

    test('openFolder after a single game lists the whole folder', () async {
      await controller.openGameFile(p.join(gamesDir.path, 'B.iso'));

      await controller.openFolder(gamesDir.path);

      expect(controller.singleGamePath, isNull);
      expect(controller.sourcePath, gamesDir.path);
      expect(
        controller.games.map((game) => game.displayName),
        ['A', 'B', 'C'],
      );
    });

    test('openPath opens a folder as a folder and a game as a game', () async {
      final c = p.join(gamesDir.path, 'C.iso');

      await controller.openPath(c);
      expect(controller.singleGamePath, c);
      expect(controller.games.map((game) => game.displayName), ['C']);

      await controller.openPath(gamesDir.path);
      expect(controller.singleGamePath, isNull);
      expect(
        controller.games.map((game) => game.displayName),
        ['A', 'B', 'C'],
      );
    });

    test('openPath refuses other files and missing paths', () async {
      final text = await writeFile(gamesDir, 'readme.txt', 10);

      await controller.openPath(text.path);
      expect(controller.message, contains('.iso and .cue'));
      // Nothing else changed.
      expect(controller.sourcePath, gamesDir.path);
      expect(controller.games, hasLength(3));

      await controller.openPath(p.join(gamesDir.path, 'Missing.iso'));
      expect(controller.message, contains('does not exist'));

      await controller.openPath('  ');
      expect(controller.message, contains('Please drop'));
      expect(controller.games, hasLength(3));
    });

    test('openGameFile refuses a file that is not a game', () async {
      final text = await writeFile(gamesDir, 'readme.txt', 10);

      await controller.openGameFile(text.path);

      expect(controller.message, contains('.iso or .cue'));
      expect(controller.singleGamePath, isNull);
      expect(controller.games, hasLength(3));
    });

    test('nothing can be opened during a run', () async {
      final run = controller.startConversion();

      await controller.openPath(p.join(gamesDir.path, 'B.iso'));
      await controller.openGameFile(p.join(gamesDir.path, 'B.iso'));

      expect(controller.singleGamePath, isNull);
      expect(controller.games, hasLength(3));
      await controller.cancel();
      await run;
    });
  });

  group('history', () {
    test('loadHistory returns the saved runs, newest first', () async {
      final storage = AppStorage(storageDir);
      await storage.appendSession(emptySession('older', DateTime(2026, 1, 1)));
      await storage.appendSession(emptySession('newer', DateTime(2026, 2, 1)));

      final history = await controller.loadHistory();
      expect(history.map((session) => session.folder), ['newer', 'older']);
    });

    test('loadHistory is empty when the storage cannot be opened', () async {
      final other = newController(
        FakeConverter(),
        openStorage: () async => throw const FileSystemException('No access'),
      );
      addTearDown(other.dispose);
      await other.init();

      expect(await other.loadHistory(), isEmpty);
    });
  });

  group('timer', () {
    test('runs only while games are being converted', () async {
      final timers = TimerRecorder();
      final run = timers.run(controller.startConversion);
      expect(timers.activeCount, 1);

      controller.pause();
      fake.jobFor('A').succeed();
      await settle();
      expect(controller.phase, AppPhase.paused);
      expect(timers.activeCount, 0);

      timers.run(controller.resume);
      expect(timers.activeCount, 1);

      await controller.cancel();
      await run;
      expect(timers.activeCount, 0);
    });

    test('dispose stops the timer and cancels the run', () async {
      final timers = TimerRecorder();
      final otherFake = FakeConverter();
      final other = newController(otherFake);
      await prepare(other);

      final run = timers.run(other.startConversion);
      expect(timers.activeCount, 1);

      other.dispose();
      expect(timers.activeCount, 0);

      // The run ends on its own: A was stopped and B never started.
      await run;
      expect(otherFake.startedNames, ['A']);
      expect((await otherFake.jobFor('A').result).reason, 'Cancelled');
    });
  });
}
