// Tests for ConversionController's runs: one or two games at a time, pause,
// resume, cancel, live progress and history.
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

  /// The job of the game called [name] ('A' for A.iso).
  FakeJob jobFor(String name) =>
      jobs.singleWhere((job) => job.game.displayName == name);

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

    test('shutdown stops the run and waits for it to end', () async {
      final run = controller.startConversion();
      await controller.shutdown();

      expect(controller.phase, AppPhase.finished);
      expect(controller.results.single.reason, 'Cancelled');
      expect(fake.startedNames, ['A']);
      await run;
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

    test('is back to idle when another folder is opened', () async {
      final run = controller.startConversion();
      await controller.cancel();
      await run;
      expect(controller.live.value.total, 3);

      await controller.openFolder(gamesDir.path);
      expect(controller.live.value, same(LiveProgress.idle));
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
