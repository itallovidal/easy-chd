// Widget tests for the parts of the screen that only show data, plus the
// "Delete originals?" step of the home page.
//
// Most tests get plain data (lists of games / results / runs, a chdman
// version, live progress numbers), so they need no plugins, no files and no
// chdman. The home page tests use a real ConversionController with a fake
// converter and small game files in a temporary folder; they need no
// plugins either (the drop zone only listens for drops, it never calls its
// plugin by itself).
// (This file also stops `flutter create .` from adding its default counter
// test, which would fail on this app.)

import 'dart:async';
import 'dart:io';

import 'package:easy_chd/agent/agent_server.dart';
import 'package:easy_chd/agent/skill_installer.dart';
import 'package:easy_chd/conversion_controller.dart';
import 'package:easy_chd/core/app_storage.dart';
import 'package:easy_chd/core/chdman.dart';
import 'package:easy_chd/core/converter.dart';
import 'package:easy_chd/core/format.dart';
import 'package:easy_chd/core/models.dart';
import 'package:easy_chd/ui/agent_dialog.dart';
import 'package:easy_chd/ui/chdman_banner.dart';
import 'package:easy_chd/ui/confirm_dialogs.dart';
import 'package:easy_chd/ui/folder_drop_zone.dart';
import 'package:easy_chd/ui/game_list.dart';
import 'package:easy_chd/ui/history.dart';
import 'package:easy_chd/ui/home_page.dart';
import 'package:easy_chd/ui/options_bar.dart';
import 'package:easy_chd/ui/progress_panel.dart';
import 'package:easy_chd/ui/results_table.dart';
import 'package:easy_chd/ui/run_controls.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// Puts [child] in the minimal app it needs (theme, text direction,
/// tooltips, dialogs).
Widget _app(Widget child) => MaterialApp(home: Scaffold(body: child));

/// Makes the test window [width] x [height] pixels until the test ends.
void _useWindowSize(WidgetTester tester, double width, double height) {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

const _installHint = 'Install chdman from MAME.';

/// A [ChdmanBanner] for chdman at [path] (null: not found).
ChdmanBanner _banner({
  String? path = '/usr/bin/chdman',
  ChdmanInfo? info,
  bool enabled = true,
}) =>
    ChdmanBanner(
      chdmanPath: path,
      info: info,
      installHint: _installHint,
      enabled: enabled,
      onChdmanChosen: (_) {},
      onError: (_) {},
    );

/// The button (FilledButton, OutlinedButton, …) labelled [label].
ButtonStyleButton _button(WidgetTester tester, String label) =>
    tester.widget<ButtonStyleButton>(
      find.ancestor(
        of: find.text(label),
        matching: find.bySubtype<ButtonStyleButton>(),
      ),
    );

const _okResult = ConversionResult(
  gamePath: '/games/Okami.iso',
  name: 'Okami.iso',
  status: ResultStatus.ok,
  originalBytes: 4000000,
  chdBytes: 3000000,
  elapsed: Duration(seconds: 90),
  notes: ["Fixed .cue: 'A.bin' -> 'B.bin'"],
);
const _failedResult = ConversionResult(
  gamePath: '/games/Broken.cue',
  name: 'Broken.cue',
  status: ResultStatus.failed,
  originalBytes: 700000,
  elapsed: Duration(seconds: 5),
  reason: 'chdman exited with code 1',
);
const _skippedResult = ConversionResult(
  gamePath: '/games/Done.iso',
  name: 'Done.iso',
  status: ResultStatus.skipped,
  originalBytes: 1000,
  elapsed: Duration.zero,
  reason: 'Already converted',
);
const _results = [_okResult, _failedResult, _skippedResult];

const _okami = Game(
  path: '/games/Okami.iso',
  relativeName: 'Okami.iso',
  kind: GameKind.iso,
  dataFiles: ['/games/Okami.iso'],
  sizeBytes: 4000000,
);
const _crash = Game(
  path: '/games/Crash/Crash.cue',
  relativeName: 'Crash/Crash.cue',
  kind: GameKind.cue,
  dataFiles: ['/games/Crash/Crash.cue', '/games/Crash/Crash.bin'],
  sizeBytes: 600000,
  pendingCueFix: CueFix(from: 'Crash (USA).bin', to: 'Crash.bin'),
);
const _done = Game(
  path: '/games/Done.iso',
  relativeName: 'Done.iso',
  kind: GameKind.iso,
  dataFiles: ['/games/Done.iso'],
  sizeBytes: 1000,
  alreadyConverted: true,
);
const _games = [_okami, _crash, _done];

/// A stand-in for the real [Converter] (`implements` gives it the same
/// public members without any of its code). It runs no chdman: it writes
/// down the options of every game it is asked to convert, and that game
/// only ends (as failed) when the run is cancelled.
class _RecordingConverter implements Converter {
  @override
  final Chdman chdman = Chdman('fake');

  /// The options of every convert() call, in order.
  final List<ConversionOptions> calls = [];

  @override
  Future<ConversionResult> convert(
    Game game,
    ConversionOptions options, {
    void Function(ChdmanProgress progress)? onProgress,
    CancelToken? cancel,
  }) {
    calls.add(options);
    final result = Completer<ConversionResult>();
    cancel?.onCancel(
      () => result.complete(
        ConversionResult(
          gamePath: game.path,
          name: game.relativeName,
          status: ResultStatus.failed,
          originalBytes: game.sizeBytes,
          elapsed: Duration.zero,
          reason: 'Cancelled',
        ),
      ),
    );
    return result.future;
  }
}

/// An [AppStorage] that keeps nothing and never touches the disk. (Real
/// file access does not finish inside a widget test's fake clock.)
class _MemoryStorage extends AppStorage {
  _MemoryStorage() : super(Directory.systemTemp);

  @override
  Future<String?> loadChdmanPath() async => null;

  @override
  Future<void> saveChdmanPath(String path) async {}

  @override
  Future<List<HistorySession>> loadHistory() async => [];

  @override
  Future<void> appendSession(HistorySession session) async {}
}

/// Makes the folder [name] inside [parent], with a small .iso file for each
/// name in [gameFiles], and returns the folder's path.
String _gamesFolder(Directory parent, String name, List<String> gameFiles) {
  final folder = Directory(p.join(parent.path, name))..createSync();
  for (final file in gameFiles) {
    File(p.join(folder.path, file))
        .writeAsBytesSync(List<int>.filled(1000, 0));
  }
  return folder.path;
}

void main() {
  group('ResultsTable', () {
    testWidgets('shows one row per result with its status', (tester) async {
      await tester.pumpWidget(
        _app(
          ResultsTable(results: _results, totals: ResultTotals.of(_results)),
        ),
      );

      expect(find.text('Okami.iso'), findsOneWidget);
      expect(find.text('✅ OK'), findsOneWidget);
      expect(find.text('❌ Failed'), findsOneWidget);
      expect(find.text('⏭️ Skipped'), findsOneWidget);
      // The reason is in the tooltip of the failed status.
      expect(find.byTooltip('chdman exited with code 1'), findsOneWidget);
      // The notes are in the tooltip of the info icon.
      expect(
        find.byTooltip("Fixed .cue: 'A.bin' -> 'B.bin'"),
        findsOneWidget,
      );
    });

    testWidgets('shows the totals row', (tester) async {
      final totals = ResultTotals.of(_results);
      await tester.pumpWidget(
        _app(ResultsTable(results: _results, totals: totals)),
      );

      expect(find.text('Total'), findsOneWidget);
      expect(find.text('1 OK · 1 failed · 1 skipped'), findsOneWidget);
      // Only the successful game counts in the saved total.
      expect(
        find.text(
          '${formatBytes(totals.savedBytes)} '
          '(${formatPercent(totals.savedPercent)})',
        ),
        // Same text in the "Okami" row and in the totals row.
        findsNWidgets(2),
      );
      // Without a run time, the totals row adds up the games' times
      // (1m 30s + 5s + 0s).
      expect(find.text(formatDuration(totals.elapsed)), findsOneWidget);
    });

    testWidgets('shows the run time in the totals row when given', (
      tester,
    ) async {
      final totals = ResultTotals.of(_results);
      await tester.pumpWidget(
        _app(
          ResultsTable(
            results: _results,
            totals: totals,
            // Games converted at the same time: the run took less than the
            // sum of the games' times (1m 35s).
            totalTime: const Duration(minutes: 1),
          ),
        ),
      );

      expect(find.text('1m 00s'), findsOneWidget);
      expect(find.text(formatDuration(totals.elapsed)), findsNothing);
      // Each game keeps its own time.
      expect(find.text('1m 30s'), findsOneWidget);
      expect(find.text('5s'), findsOneWidget);
    });

    testWidgets('shows a placeholder when there are no results yet', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(ResultsTable(results: const [], totals: ResultTotals.of([]))),
      );

      expect(
        find.text('Results will appear here as each game finishes.'),
        findsOneWidget,
      );
    });
  });

  group('ResultsTable "Open folder"', () {
    testWidgets('opens the folder of a game', (tester) async {
      _useWindowSize(tester, 1400, 600);
      final opened = <String>[];
      await tester.pumpWidget(
        _app(
          ResultsTable(
            results: const [_okResult],
            totals: ResultTotals.of(const [_okResult]),
            onOpenFolder: opened.add,
          ),
        ),
      );

      await tester.tap(find.byTooltip('Open folder'));
      expect(opened, ['/games']);
    });

    testWidgets('has no such buttons without a callback', (tester) async {
      _useWindowSize(tester, 1400, 600);
      await tester.pumpWidget(
        _app(
          ResultsTable(results: _results, totals: ResultTotals.of(_results)),
        ),
      );

      expect(find.byTooltip('Open folder'), findsNothing);
    });
  });

  group('FolderDropZone', () {
    /// A drop zone that ignores what it is given.
    FolderDropZone zone({
      String? folder,
      String? singleGamePath,
      bool enabled = true,
    }) =>
        FolderDropZone(
          folder: folder,
          singleGamePath: singleGamePath,
          enabled: enabled,
          onPathChosen: (_) {},
          onError: (_) {},
        );

    testWidgets('offers a folder or a game before anything is chosen', (
      tester,
    ) async {
      await tester.pumpWidget(_app(zone()));

      expect(find.text('Drop a folder or a game here'), findsOneWidget);
      expect(find.text('Choose folder…'), findsOneWidget);
      expect(find.text('Choose game…'), findsOneWidget);
    });

    testWidgets('shows the game when a single game was opened', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(zone(folder: '/games', singleGamePath: '/games/Okami.iso')),
      );

      expect(find.text('/games/Okami.iso'), findsOneWidget);
      expect(find.text('Choose folder…'), findsOneWidget);
      expect(find.text('Choose game…'), findsOneWidget);
    });

    testWidgets('disables its buttons while disabled', (tester) async {
      await tester.pumpWidget(_app(zone(folder: '/games', enabled: false)));

      expect(_button(tester, 'Choose folder…').enabled, isFalse);
      expect(_button(tester, 'Choose game…').enabled, isFalse);
    });

    testWidgets('fits in a narrow window', (tester) async {
      _useWindowSize(tester, 360, 400);
      await tester.pumpWidget(
        _app(zone(folder: '/a/very/long/folder/name/with/many/parts/in/it')),
      );

      expect(tester.takeException(), isNull);
    });
  });

  group('AgentDialog', () {
    const running = AgentServerStatus(
      state: AgentServerState.running,
      url: 'http://127.0.0.1:47823/mcp',
      token: 'secret-token',
    );

    /// Shows the dialog for [status]; "New token" adds to [newTokens].
    Future<void> showDialogFor(
      WidgetTester tester,
      AgentServerStatus status, {
      List<String>? newTokens,
      SkillInstaller? skills,
    }) async {
      _useWindowSize(tester, 1000, 1000);
      await tester.pumpWidget(
        _app(
          AgentDialog(
            status: ValueNotifier(status),
            onNewToken: () => newTokens?.add('new'),
            skills: skills,
          ),
        ),
      );
    }

    /// Lets the dialog's real file access run until [finder] finds a widget.
    Future<void> waitFor(WidgetTester tester, Finder finder) async {
      for (var i = 0; i < 200 && finder.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(finder, findsOneWidget);
    }

    group('skills', () {
      late Directory tempDir;
      late SkillInstaller skills;

      setUp(() async {
        tempDir = await Directory.systemTemp.createTemp('easy_chd_dialog_');
        skills = SkillInstaller(
          folder: p.join(tempDir.path, 'skills'),
          loadSkills: () async => [
            BundledSkill(
              'easy-chd-convert',
              '<!-- ${SkillInstaller.marker} -->\n',
            ),
          ],
        );
      });

      tearDown(() => tempDir.delete(recursive: true));

      testWidgets('installs the skills with one click', (tester) async {
        await showDialogFor(tester, running, skills: skills);
        await waitFor(tester, find.textContaining('Not installed yet'));

        await tester.tap(find.text('Install skills'));
        await waitFor(tester, find.text('Skills installed'));

        expect(
          File(p.join(tempDir.path, 'skills', 'easy-chd-convert', 'SKILL.md'))
              .existsSync(),
          isTrue,
        );
        expect(find.textContaining('Installed in'), findsOneWidget);
        // Nothing left to install: the button is off.
        final button = tester.widget<ButtonStyleButton>(
          find.ancestor(
            of: find.text('Skills installed'),
            matching: find.byWidgetPredicate(
              (widget) => widget is ButtonStyleButton,
            ),
          ),
        );
        expect(button.onPressed, isNull);
      });

      testWidgets('offers an update when the app has newer skills',
          (tester) async {
        final file = File(
          p.join(tempDir.path, 'skills', 'easy-chd-convert', 'SKILL.md'),
        );
        await tester.runAsync(() async {
          await file.parent.create(recursive: true);
          await file.writeAsString('<!-- ${SkillInstaller.marker} --> old');
        });

        await showDialogFor(tester, running, skills: skills);

        await waitFor(tester, find.text('Update skills'));
        expect(find.textContaining('newer skills'), findsOneWidget);
      });

      testWidgets('leaves a skill made by someone else alone', (tester) async {
        final file = File(
          p.join(tempDir.path, 'skills', 'easy-chd-convert', 'SKILL.md'),
        );
        await tester.runAsync(() async {
          await file.parent.create(recursive: true);
          await file.writeAsString('my own skill');
        });

        await showDialogFor(tester, running, skills: skills);

        await waitFor(tester, find.textContaining('Left alone'));
        expect(find.textContaining('easy-chd-convert.'), findsOneWidget);
      });

      testWidgets('has no skills part without a skills folder',
          (tester) async {
        await showDialogFor(tester, running);
        expect(find.text('Skills for Claude Code'), findsNothing);
      });
    });

    testWidgets('gives the Claude Code command and copies it', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final newTokens = <String>[];
      await showDialogFor(tester, running, newTokens: newTokens);

      expect(
        find.text('Ready for agents at http://127.0.0.1:47823/mcp'),
        findsOneWidget,
      );
      final command = running.claudeCommand!;
      expect(command, contains('Authorization: Bearer secret-token'));
      expect(find.text(command), findsOneWidget);

      await tester.tap(find.text('Copy command'));
      await tester.pump();
      expect(copied, command);
      expect(find.text('Copied'), findsOneWidget);
      // "Copied" goes back to "Copy command" after a moment.
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Copy command'), findsOneWidget);

      await tester.tap(find.text('New token'));
      expect(newTokens, ['new']);
    });

    testWidgets('says why agents cannot connect', (tester) async {
      await showDialogFor(
        tester,
        const AgentServerStatus(
          state: AgentServerState.failed,
          token: 'secret-token',
          error: 'Port 47823 is already in use.',
        ),
      );

      expect(
        find.textContaining('Port 47823 is already in use.'),
        findsOneWidget,
      );
      expect(find.text('Copy command'), findsNothing);
    });

    testWidgets('the home page has no Agents button without a server', (
      tester,
    ) async {
      final controller = ConversionController(
        converterFactory: (_) => _RecordingConverter(),
        probe: (_) async => null,
        finder: ({savedPath}) async => null,
        openStorage: () async => _MemoryStorage(),
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(home: HomePage(controller: controller)),
      );

      expect(find.byTooltip('Agents (MCP)'), findsNothing);
      expect(find.byTooltip('History'), findsOneWidget);
    });
  });

  group('GameList', () {
    testWidgets('shows the games and the total size', (tester) async {
      await tester.pumpWidget(
        _app(const GameList(games: _games, totalBytes: 4601000)),
      );

      expect(find.text('Okami.iso'), findsOneWidget);
      expect(find.text('Crash/Crash.cue'), findsOneWidget);
      expect(find.text('ISO'), findsNWidgets(2));
      expect(find.text('CUE'), findsOneWidget);
      expect(find.text('Already converted'), findsOneWidget);
      expect(
        find.byTooltip(
          "The .cue points to 'Crash (USA).bin', will be fixed to 'Crash.bin'",
        ),
        findsOneWidget,
      );
      expect(
        find.text('3 games · total ${formatBytes(4601000)}'),
        findsOneWidget,
      );
    });

    testWidgets('highlights the games being converted', (tester) async {
      await tester.pumpWidget(
        _app(
          const GameList(
            games: _games,
            totalBytes: 4601000,
            activeGamePaths: {'/games/Okami.iso', '/games/Done.iso'},
          ),
        ),
      );

      final tiles = tester.widgetList<ListTile>(find.byType(ListTile));
      expect(tiles.map((tile) => tile.selected).toList(), [true, false, true]);
    });

    testWidgets('shows a spinner while scanning', (tester) async {
      await tester.pumpWidget(
        _app(const GameList(games: [], totalBytes: 0, isScanning: true)),
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Looking for games…'), findsOneWidget);
    });
  });

  group('ChdmanBanner', () {
    testWidgets('warns when chdman is too old for ISO games', (tester) async {
      await tester.pumpWidget(
        _app(_banner(info: const ChdmanInfo(version: '0.242'))),
      );

      expect(
        find.text(
          "This chdman (0.242) can't convert ISO/DVD images: createdvd "
          'needs MAME 0.255 or newer. CUE/BIN games still work.',
        ),
        findsOneWidget,
      );
      expect(find.text(_installHint), findsOneWidget);
      expect(
        find.text('Using chdman 0.242 · /usr/bin/chdman'),
        findsOneWidget,
      );
    });

    testWidgets('shows the version and no warning for a recent chdman', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(_banner(info: const ChdmanInfo(version: '0.264'))),
      );

      expect(
        find.text('Using chdman 0.264 · /usr/bin/chdman'),
        findsOneWidget,
      );
      expect(find.textContaining("can't convert"), findsNothing);
      expect(find.text(_installHint), findsNothing);
    });

    testWidgets('disables "Change…" while converting', (tester) async {
      await tester.pumpWidget(
        _app(
          _banner(info: const ChdmanInfo(version: '0.264'), enabled: false),
        ),
      );

      final button = tester.widget<TextButton>(
        find.widgetWithText(TextButton, 'Change…'),
      );
      expect(button.onPressed, isNull);
    });

    testWidgets('fits in a narrow window', (tester) async {
      _useWindowSize(tester, 420, 520);

      await tester.pumpWidget(
        _app(
          SingleChildScrollView(
            child: Column(
              children: [
                _banner(path: null),
                _banner(info: const ChdmanInfo(version: '0.242')),
                _banner(info: const ChdmanInfo(version: '0.264')),
              ],
            ),
          ),
        ),
      );

      // A row that overflows is reported as an exception.
      expect(tester.takeException(), isNull);
      expect(find.text('chdman not found'), findsOneWidget);
    });
  });

  group('OptionsBar', () {
    testWidgets('reports the changes', (tester) async {
      bool? deleteOriginals;
      int? concurrency;
      await tester.pumpWidget(
        _app(
          OptionsBar(
            deleteOriginals: false,
            onDeleteOriginalsChanged: (value) {
              deleteOriginals = value;
            },
            concurrency: 1,
            onConcurrencyChanged: (value) {
              concurrency = value;
            },
            threadsPerConversion: 8,
          ),
        ),
      );

      expect(find.text('At once'), findsOneWidget);
      expect(find.text('chdman uses 8 threads per game'), findsOneWidget);
      expect(
        find.text(
          'Only after the .chd passes chdman verify. '
          'For .cue games, the .bin files are deleted too.',
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Delete originals after converting'));
      await tester.pump();
      expect(deleteOriginals, isTrue);

      await tester.tap(find.text('2'));
      await tester.pump();
      expect(concurrency, 2);
    });

    testWidgets('cannot be changed while disabled', (tester) async {
      var changes = 0;
      await tester.pumpWidget(
        _app(
          OptionsBar(
            deleteOriginals: true,
            onDeleteOriginalsChanged: (_) {
              changes++;
            },
            concurrency: 2,
            onConcurrencyChanged: (_) {
              changes++;
            },
            threadsPerConversion: 1,
            enabled: false,
          ),
        ),
      );

      expect(find.text('chdman uses 1 thread per game'), findsOneWidget);
      final toggle = tester.widget<SwitchListTile>(find.byType(SwitchListTile));
      expect(toggle.onChanged, isNull);
      final segments = tester.widget<SegmentedButton<int>>(
        find.byType(SegmentedButton<int>),
      );
      expect(segments.onSelectionChanged, isNull);

      await tester.tap(find.text('Delete originals after converting'));
      await tester.tap(find.text('1'));
      await tester.pump();
      expect(changes, 0);
    });

    testWidgets('fits in a narrow window', (tester) async {
      _useWindowSize(tester, 320, 600);

      await tester.pumpWidget(
        _app(
          SingleChildScrollView(
            child: OptionsBar(
              deleteOriginals: false,
              onDeleteOriginalsChanged: (_) {},
              concurrency: 1,
              onConcurrencyChanged: (_) {},
              threadsPerConversion: 16,
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('At once'), findsOneWidget);
    });
  });

  group('RunControls', () {
    testWidgets('shows Pause and Cancel while converting', (tester) async {
      await tester.pumpWidget(
        _app(RunControls(showResume: false, onPause: () {}, onCancel: () {})),
      );

      expect(find.text('Resume'), findsNothing);
      expect(_button(tester, 'Pause').onPressed, isNotNull);
      expect(_button(tester, 'Cancel').onPressed, isNotNull);
    });

    testWidgets('shows Resume while paused', (tester) async {
      var resumed = false;
      await tester.pumpWidget(
        _app(
          RunControls(
            showResume: true,
            onResume: () {
              resumed = true;
            },
          ),
        ),
      );

      expect(find.text('Pause'), findsNothing);
      await tester.tap(find.text('Resume'));
      await tester.pump();
      expect(resumed, isTrue);
      // No callback (for example while cancelling): the button is disabled.
      expect(_button(tester, 'Cancel').onPressed, isNull);
    });
  });

  group('Confirmation dialogs', () {
    testWidgets('"Delete originals?" says how many games and how much data', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(const DeleteOriginalsDialog(gameCount: 3, totalBytes: 4601000)),
      );

      expect(find.text('Delete originals?'), findsOneWidget);
      expect(
        find.textContaining('3 games (${formatBytes(4601000)})'),
        findsOneWidget,
      );
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Convert and delete'), findsOneWidget);
    });

    testWidgets('"Stop converting?" returns the answer', (tester) async {
      bool? answer;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                answer = await confirmStopConverting(context);
              },
              child: const Text('Open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Stop converting?'), findsOneWidget);
      expect(
        find.text(
          'Games being converted now are stopped and their partial files '
          'deleted. Finished games are kept.',
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Stop'));
      await tester.pumpAndSettle();
      expect(answer, isTrue);
      expect(find.text('Stop converting?'), findsNothing);
    });
  });

  group('ProgressPanel', () {
    testWidgets('shows both games being converted', (tester) async {
      await tester.pumpWidget(
        _app(
          const ProgressPanel(
            status: RunStatus.converting,
            progress: LiveProgress(
              jobs: [
                ActiveJob(
                  game: _okami,
                  progress: ChdmanProgress(ChdmanPhase.compressing, 45.3),
                ),
                ActiveJob(
                  game: _crash,
                  progress: ChdmanProgress(ChdmanPhase.verifying, 12),
                ),
              ],
              completed: 1,
              total: 4,
              fraction: 0.4,
              elapsed: Duration(minutes: 12, seconds: 3),
            ),
          ),
        ),
      );

      expect(find.text('Converting'), findsOneWidget);
      expect(find.text('1 of 4 games'), findsOneWidget);
      expect(find.text('Elapsed 12m 03s'), findsOneWidget);
      // No estimate yet (remaining is null).
      expect(find.text('Estimating time left…'), findsOneWidget);
      expect(find.text('Okami.iso'), findsOneWidget);
      expect(find.text('Compressing ${formatPercent(45.3)}'), findsOneWidget);
      expect(find.text('Crash/Crash.cue'), findsOneWidget);
      expect(find.text('Verifying ${formatPercent(12)}'), findsOneWidget);
      // The overall bar, plus one bar per game.
      expect(find.byType(LinearProgressIndicator), findsNWidgets(3));
    });

    testWidgets('shows the time left once it is known', (tester) async {
      await tester.pumpWidget(
        _app(
          const ProgressPanel(
            status: RunStatus.converting,
            progress: LiveProgress(
              jobs: [ActiveJob(game: _okami)],
              completed: 2,
              total: 4,
              fraction: 0.5,
              elapsed: Duration(minutes: 30),
              remaining: Duration(minutes: 25),
            ),
          ),
        ),
      );

      expect(find.text('About 25m left'), findsOneWidget);
      expect(find.text('Elapsed 30m 00s'), findsOneWidget);
      // chdman has not printed a percentage yet.
      expect(find.text('Starting…'), findsOneWidget);
    });

    testWidgets('says what the run is doing', (tester) async {
      const titles = {
        RunStatus.pausing: 'Pausing — finishing the current game(s)…',
        RunStatus.paused: 'Paused',
        RunStatus.cancelling: 'Cancelling…',
        RunStatus.finished: 'Finished',
      };
      for (final entry in titles.entries) {
        await tester.pumpWidget(
          _app(
            ProgressPanel(
              status: entry.key,
              progress: const LiveProgress(completed: 1, total: 3),
            ),
          ),
        );
        expect(find.text(entry.value), findsOneWidget);
      }
    });

    testWidgets('says "Finishing…" after the last game', (tester) async {
      await tester.pumpWidget(
        _app(
          const ProgressPanel(
            status: RunStatus.converting,
            progress: LiveProgress(completed: 3, total: 3, fraction: 1),
          ),
        ),
      );

      expect(find.text('Finishing…'), findsOneWidget);
      expect(find.text('3 of 3 games'), findsOneWidget);
      // Nothing is left to wait for.
      expect(find.textContaining('left'), findsNothing);
    });

    testWidgets('fits in a narrow window', (tester) async {
      _useWindowSize(tester, 320, 600);
      const longGame = Game(
        path: '/games/Long.iso',
        relativeName: 'Some folder/A Very Long Game Name (USA) '
            '(En,Fr,De,Es,It) (Disc 1).iso',
        kind: GameKind.iso,
        dataFiles: ['/games/Long.iso'],
        sizeBytes: 4000000,
      );

      await tester.pumpWidget(
        _app(
          const SingleChildScrollView(
            child: ProgressPanel(
              status: RunStatus.pausing,
              progress: LiveProgress(
                jobs: [
                  ActiveJob(
                    game: longGame,
                    progress: ChdmanProgress(ChdmanPhase.compressing, 99.9),
                  ),
                  ActiveJob(
                    game: _okami,
                    progress: ChdmanProgress(ChdmanPhase.verifying, 50),
                  ),
                ],
                completed: 120,
                total: 999,
                fraction: 0.1,
                elapsed: Duration(hours: 10, minutes: 1, seconds: 2),
                remaining: Duration(hours: 99, minutes: 59),
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('About 99h 59m left'), findsOneWidget);
    });
  });

  group('HistoryList', () {
    final sessions = [
      HistorySession(
        startedAt: DateTime(2026, 3, 7, 9, 5),
        folder: '/games/ps2',
        elapsed: const Duration(minutes: 12, seconds: 3),
        results: _results,
      ),
      HistorySession(
        startedAt: DateTime(2025, 12, 31, 23, 59),
        folder: '/games/psx',
        elapsed: const Duration(seconds: 5),
        results: const [],
      ),
    ];

    testWidgets('shows one entry per run', (tester) async {
      await tester.pumpWidget(_app(HistoryList(sessions: sessions)));

      final totals = ResultTotals.of(_results);
      expect(find.text('2026-03-07 09:05'), findsOneWidget);
      expect(find.text('/games/ps2'), findsOneWidget);
      expect(
        find.text('✅ 1 OK · ❌ 1 failed · ⏭️ 1 skipped'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Saved ${formatBytes(totals.savedBytes)} '
          '(${formatPercent(totals.savedPercent)}) · took 12m 03s',
        ),
        findsOneWidget,
      );
      expect(find.text('2025-12-31 23:59'), findsOneWidget);
      expect(find.text('/games/psx'), findsOneWidget);
      expect(
        find.text('✅ 0 OK · ❌ 0 failed · ⏭️ 0 skipped'),
        findsOneWidget,
      );
    });

    testWidgets('opens a run to show its results', (tester) async {
      await tester.pumpWidget(_app(HistoryList(sessions: sessions)));
      // The results table is only built once the entry is opened.
      expect(find.text('Okami.iso'), findsNothing);

      await tester.tap(find.text('2026-03-07 09:05'));
      await tester.pumpAndSettle();

      expect(find.text('Okami.iso'), findsOneWidget);
      expect(find.text('Total'), findsOneWidget);
      // The totals row shows how long the run took (session.elapsed), not
      // the sum of the games' times (1m 35s).
      expect(find.text('12m 03s'), findsOneWidget);
      expect(find.text('1m 35s'), findsNothing);
    });

    testWidgets('says when there is no history yet', (tester) async {
      await tester.pumpWidget(_app(const HistoryList(sessions: [])));

      expect(find.text('No conversions yet.'), findsOneWidget);
    });
  });

  group('HomePage "Delete originals?"', () {
    late Directory tempDir;
    late String secondFolder;
    late _RecordingConverter converter;
    late ConversionController controller;

    setUp(() async {
      tempDir = Directory.systemTemp.createTempSync('easy_chd_home_page_');
      final firstFolder = _gamesFolder(tempDir, 'first', ['A.iso']);
      secondFolder = _gamesFolder(tempDir, 'second', ['B.iso', 'C.iso']);
      converter = _RecordingConverter();
      controller = ConversionController(
        converterFactory: (_) => converter,
        probe: (_) async => const ChdmanInfo(version: '0.289'),
        finder: ({savedPath}) async => '/fake/chdman',
        openStorage: () async => _MemoryStorage(),
      );
      // setUp runs outside the widget test's fake clock, so the real file
      // access of the folder scan works here.
      await controller.init();
      await controller.openFolder(firstFolder);
      controller.setDeleteOriginals(true);
    });

    tearDown(() {
      controller.dispose();
      tempDir.deleteSync(recursive: true);
    });

    /// Shows the home page and presses "Convert": the dialog opens.
    Future<void> pressConvert(WidgetTester tester) async {
      _useWindowSize(tester, 1200, 900);
      await tester.pumpWidget(
        MaterialApp(home: HomePage(controller: controller)),
      );
      await tester.tap(find.text('Convert 1 game'));
      await tester.pumpAndSettle();
      expect(find.text('Delete originals?'), findsOneWidget);
    }

    /// The drop zone of the home page.
    FolderDropZone dropZone(WidgetTester tester) =>
        tester.widget<FolderDropZone>(find.byType(FolderDropZone));

    testWidgets('starts the run when the folder did not change', (
      tester,
    ) async {
      await pressConvert(tester);
      await tester.tap(find.text('Convert and delete'));
      // Not pumpAndSettle(): the bar of a game with no progress yet moves
      // forever, so the screen never "settles" during a run.
      await tester.pump(const Duration(milliseconds: 500));

      expect(controller.phase, AppPhase.converting);
      expect(converter.calls, hasLength(1));
      expect(converter.calls.single.deleteOriginals, isTrue);

      // Ends the run. Unlike cancel(), shutdown() does not scan the folder
      // again, which would need real file access.
      await controller.shutdown();
      await tester.pump();
      expect(controller.phase, AppPhase.finished);
    });

    testWidgets('does not start when another folder was opened meanwhile', (
      tester,
    ) async {
      await pressConvert(tester);
      // Drops are ignored while the dialog is open...
      expect(dropZone(tester).enabled, isFalse);

      // ...but if another folder still got opened (desktop_drop delivers
      // drops even under a dialog), the answer must not apply to it.
      // runAsync lets the real file access of the scan finish.
      await tester.runAsync(() => controller.openFolder(secondFolder));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Convert and delete'));
      await tester.pumpAndSettle();

      expect(converter.calls, isEmpty);
      expect(controller.phase, AppPhase.ready);
      expect(
        find.text(
          'The folder changed; please review it and press Convert again.',
        ),
        findsOneWidget,
      );
      expect(dropZone(tester).enabled, isTrue);
    });
  });

  group('HomePage "Open folder"', () {
    late Directory tempDir;
    late String folder;
    late ConversionController controller;

    setUp(() async {
      tempDir = Directory.systemTemp.createTempSync('easy_chd_open_folder_');
      folder = _gamesFolder(tempDir, 'games', ['A.iso']);
      controller = ConversionController(
        converterFactory: (_) => _RecordingConverter(),
        probe: (_) async => const ChdmanInfo(version: '0.289'),
        finder: ({savedPath}) async => '/fake/chdman',
        openStorage: () async => _MemoryStorage(),
      );
      // Real file access works in setUp (see "Delete originals?" above).
      await controller.init();
      await controller.openFolder(folder);
    });

    tearDown(() {
      controller.dispose();
      tempDir.deleteSync(recursive: true);
    });

    /// Shows the home page, which opens folders with [openFolder].
    Future<void> showPage(
      WidgetTester tester,
      Future<void> Function(String folder) openFolder,
    ) async {
      _useWindowSize(tester, 1400, 900);
      await tester.pumpWidget(
        MaterialApp(
          home: HomePage(controller: controller, openFolder: openFolder),
        ),
      );
    }

    /// Presses "Convert", then ends the run.
    Future<void> runOnce(WidgetTester tester) async {
      await tester.tap(find.text('Convert 1 game'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(controller.phase, AppPhase.converting);
      expect(find.text('Open folder'), findsNothing);

      // Ends the run without scanning the folder again (see above).
      await controller.shutdown();
      await tester.pump();
      expect(controller.phase, AppPhase.finished);
    }

    testWidgets('is not offered before a run', (tester) async {
      await showPage(tester, (_) async {});

      expect(find.text('Open folder'), findsNothing);
    });

    testWidgets('opens the folder once the run has ended', (tester) async {
      final opened = <String>[];
      await showPage(tester, (path) async => opened.add(path));
      await runOnce(tester);

      await tester.tap(find.text('Open folder'));
      // The results table has a button for the folder of each game, too.
      await tester.tap(find.byTooltip('Open folder'));

      expect(opened, [folder, folder]);
    });

    testWidgets('shows a message when the folder cannot be opened', (
      tester,
    ) async {
      await showPage(
        tester,
        (_) async => throw const ProcessException('xdg-open', []),
      );
      await runOnce(tester);

      await tester.tap(find.text('Open folder'));
      await tester.pump();

      expect(controller.message, startsWith('Could not open the folder'));
    });
  });
}
