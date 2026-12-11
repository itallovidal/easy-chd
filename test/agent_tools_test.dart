// Tests for AgentTools: what an AI agent can do, on a real
// ConversionController with a fake converter (no chdman is run).

import 'dart:async';
import 'dart:io';

import 'package:easy_chd/agent/agent_tools.dart';
import 'package:easy_chd/conversion_controller.dart';
import 'package:easy_chd/core/app_storage.dart';
import 'package:easy_chd/core/chdman.dart';
import 'package:easy_chd/core/converter.dart';
import 'package:easy_chd/core/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// A stand-in for the real [Converter]: each game "converts" until the test
/// ends it with [finishAll] (or the run is cancelled).
class _FakeConverter implements Converter {
  @override
  final Chdman chdman = Chdman('fake');

  final List<({Game game, ConversionOptions options})> calls = [];
  final List<Completer<ConversionResult>> _pending = [];

  @override
  Future<ConversionResult> convert(
    Game game,
    ConversionOptions options, {
    void Function(ChdmanProgress progress)? onProgress,
    CancelToken? cancel,
  }) {
    calls.add((game: game, options: options));
    final result = Completer<ConversionResult>();
    _pending.add(result);
    onProgress?.call(const ChdmanProgress(ChdmanPhase.compressing, 25));
    cancel?.onCancel(
      () => _finish(result, game, ResultStatus.failed, reason: 'Cancelled'),
    );
    // Remembered so finishAll can end it successfully.
    _games[result] = game;
    return result.future;
  }

  final Map<Completer<ConversionResult>, Game> _games = {};

  /// Ends every game still being converted, successfully.
  void finishAll() {
    for (final result in List.of(_pending)) {
      _finish(result, _games[result]!, ResultStatus.ok);
    }
  }

  void _finish(
    Completer<ConversionResult> result,
    Game game,
    ResultStatus status, {
    String? reason,
  }) {
    _pending.remove(result);
    if (result.isCompleted) return;
    result.complete(
      ConversionResult(
        gamePath: game.path,
        name: game.relativeName,
        status: status,
        originalBytes: game.sizeBytes,
        chdBytes: status == ResultStatus.ok ? game.sizeBytes ~/ 2 : null,
        elapsed: const Duration(seconds: 1),
        reason: reason,
      ),
    );
  }
}

/// Lets the controller react (a game ending, a run starting).
Future<void> settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late Directory tempDir;
  late Directory gamesDir;
  late _FakeConverter fake;
  late ConversionController controller;
  late AgentTools tools;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('easy_chd_agent_tools_');
    gamesDir = await Directory(p.join(tempDir.path, 'games')).create();
    final storageDir =
        await Directory(p.join(tempDir.path, 'storage')).create();
    for (final (name, size) in [('A.iso', 1000), ('B.iso', 3000)]) {
      await File(p.join(gamesDir.path, name))
          .writeAsBytes(List<int>.filled(size, 0));
    }
    fake = _FakeConverter();
    controller = ConversionController(
      converterFactory: (_) => fake,
      probe: (_) async => const ChdmanInfo(version: '0.264'),
      finder: ({savedPath}) async => '/fake/chdman',
      openStorage: () async => AppStorage(storageDir),
    );
    await controller.init();
    tools = AgentTools(controller);
  });

  tearDown(() async {
    controller.dispose();
    await tempDir.delete(recursive: true);
  });

  group('opening', () {
    test('open_folder lists the games and tells the user', () async {
      final answer = await tools.openFolder(gamesDir.path);

      final games = answer['games']! as List<Object?>;
      expect(games, hasLength(2));
      final a = games.first! as Map<String, Object?>;
      expect(a['name'], 'A.iso');
      expect(a['status'], 'will_convert');
      expect(a['kind'], 'iso');
      expect(answer['canStart'], isTrue);
      expect(controller.folder, gamesDir.path);
      expect(controller.message, 'An agent opened the folder ${gamesDir.path}.');
    });

    test('open_game opens only that game', () async {
      final b = p.join(gamesDir.path, 'B.iso');

      final answer = await tools.openGame(b);

      expect(answer['singleGame'], b);
      expect((answer['games']! as List).single, containsPair('name', 'B.iso'));
    });

    test('a folder that does not exist is an error', () async {
      await expectLater(
        tools.openFolder(p.join(tempDir.path, 'missing')),
        throwsA(
          isA<AgentToolError>().having(
            (error) => error.message,
            'message',
            contains('does not exist'),
          ),
        ),
      );
    });

    test('a file that is not a game is an error', () async {
      final text = File(p.join(gamesDir.path, 'notes.txt'))
        ..writeAsStringSync('hi');

      await expectLater(
        tools.openGame(text.path),
        throwsA(isA<AgentToolError>()),
      );
    });
  });

  group('status and options', () {
    test('get_status describes the app', () async {
      await tools.openFolder(gamesDir.path);

      final status = tools.getStatus();

      expect(status['phase'], 'ready');
      expect(status['folder'], gamesDir.path);
      expect(status['chdman'], containsPair('version', '0.264'));
      expect(status['chdman'], containsPair('supportsIso', true));
      expect(status['games'], containsPair('toConvert', 2));
      expect(status['canStart'], isTrue);
      expect(status['run'], isNull);
    });

    test('set_options changes the options and checks them', () async {
      final answer = tools.setOptions(concurrency: 2, deleteOriginals: true);

      expect(answer['options'], containsPair('concurrency', 2));
      expect(controller.deleteOriginals, isTrue);
      expect(
        () => tools.setOptions(concurrency: 3),
        throwsA(isA<AgentToolError>()),
      );
    });
  });

  group('runs', () {
    setUp(() => tools.openFolder(gamesDir.path));

    test('start, follow, pause, resume and finish a run', () async {
      final started = await tools.startConversion();
      expect(started['result'], 'started');
      expect(controller.phase, AppPhase.converting);
      expect(controller.message, 'An agent started the conversion.');

      final status = tools.getStatus();
      final run = status['run']! as Map<String, Object?>;
      expect(run['total'], 2);
      expect((run['converting']! as List).single,
          containsPair('game', 'A.iso'));

      tools.pause();
      expect(controller.isPausing, isTrue);
      tools.resume();
      expect(controller.isPausing, isFalse);

      // wait_for_run returns once the run has ended.
      final waiting = tools.waitForRun();
      fake.finishAll(); // A
      await settle();
      fake.finishAll(); // B
      final answer = await waiting;

      expect(answer['timedOut'], isFalse);
      expect(controller.phase, AppPhase.finished);
      final results = tools.getResults();
      expect(results['results'], hasLength(2));
      expect(results['totals'], containsPair('ok', 2));
      // Exact byte counts, so agents can add runs up (the fake halves sizes).
      expect(results['totals'], containsPair('originalBytes', 4000));
      expect(results['totals'], containsPair('chdBytes', 2000));
      expect(results['totals'], containsPair('savedBytes', 2000));
    });

    test('wait_for_run gives up after its timeout', () async {
      await tools.startConversion();

      final answer =
          await tools.waitForRun(timeout: const Duration(milliseconds: 50));

      expect(answer['timedOut'], isTrue);
      await tools.cancel();
    });

    test('cancel ends the run', () async {
      await tools.startConversion();

      await tools.cancel();

      expect(controller.phase, AppPhase.finished);
      expect(
        () => tools.pause(),
        throwsA(isA<AgentToolError>()),
      );
    });

    test('nothing can be opened or changed during a run', () async {
      await tools.startConversion();

      await expectLater(
        tools.openFolder(gamesDir.path),
        throwsA(isA<AgentToolError>()),
      );
      expect(
        () => tools.setOptions(concurrency: 2),
        throwsA(isA<AgentToolError>()),
      );
      await expectLater(
        tools.startConversion(),
        throwsA(isA<AgentToolError>()),
      );
      await tools.cancel();
    });

    test('get_history lists the runs, newest first', () async {
      await tools.startConversion();
      await tools.cancel();

      final history = await tools.getHistory();

      final runs = history['runs']! as List;
      expect(runs, hasLength(1));
      expect(runs.single, containsPair('folder', gamesDir.path));
    });
  });

  group('delete originals', () {
    setUp(() async {
      await tools.openFolder(gamesDir.path);
      tools.setOptions(deleteOriginals: true);
    });

    test('is declined when there is no screen to ask on', () async {
      final answer = await tools.startConversion();

      expect(answer['result'], 'declined');
      expect(controller.phase, AppPhase.ready);
      expect(fake.calls, isEmpty);
    });

    test('waits for the user, who says no', () async {
      final answer = Completer<bool>();
      int? askedCount;
      controller.deleteConfirmer = ({
        required int gameCount,
        required int totalBytes,
      }) {
        askedCount = gameCount;
        return answer.future;
      };

      final started = await tools.startConversion();
      expect(started['result'], 'awaiting_confirmation');
      expect(askedCount, 2);
      expect(tools.getStatus()['awaitingConfirmation'], isTrue);
      // The agent cannot start twice or change things meanwhile.
      await expectLater(
        tools.startConversion(),
        throwsA(isA<AgentToolError>()),
      );
      expect(
        () => tools.setOptions(deleteOriginals: false),
        throwsA(isA<AgentToolError>()),
      );

      answer.complete(false);
      await settle();

      expect(tools.getStatus()['awaitingConfirmation'], isFalse);
      expect(controller.phase, AppPhase.ready);
      expect(fake.calls, isEmpty);
    });

    test('waits for the user, who says yes', () async {
      final answer = Completer<bool>();
      controller.deleteConfirmer = ({
        required int gameCount,
        required int totalBytes,
      }) =>
          answer.future;

      await tools.startConversion();
      final waiting = tools.waitForRun();
      answer.complete(true);
      await settle();

      expect(controller.phase, AppPhase.converting);
      expect(fake.calls.first.options.deleteOriginals, isTrue);

      fake.finishAll();
      await settle();
      fake.finishAll();
      expect((await waiting)['timedOut'], isFalse);
    });
  });
}
