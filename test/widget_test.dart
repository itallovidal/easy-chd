// Widget tests for the parts of the screen that only show data.
//
// They get plain data (lists of games / results / runs, a chdman version,
// live progress numbers), so they need no plugins, no files and no chdman.
// (This file also stops `flutter create .` from adding its default counter
// test, which would fail on this app.)

import 'package:easy_chd/conversion_controller.dart';
import 'package:easy_chd/core/chdman.dart';
import 'package:easy_chd/core/format.dart';
import 'package:easy_chd/core/models.dart';
import 'package:easy_chd/ui/chdman_banner.dart';
import 'package:easy_chd/ui/confirm_dialogs.dart';
import 'package:easy_chd/ui/game_list.dart';
import 'package:easy_chd/ui/history.dart';
import 'package:easy_chd/ui/options_bar.dart';
import 'package:easy_chd/ui/progress_panel.dart';
import 'package:easy_chd/ui/results_table.dart';
import 'package:easy_chd/ui/run_controls.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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
    });

    testWidgets('says when there is no history yet', (tester) async {
      await tester.pumpWidget(_app(const HistoryList(sessions: [])));

      expect(find.text('No conversions yet.'), findsOneWidget);
    });
  });
}
