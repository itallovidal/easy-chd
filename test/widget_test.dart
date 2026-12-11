// Widget tests for the parts of the screen that only show data.
//
// They get plain data (lists of games / results, a chdman version), so they
// need no plugins, no files and no chdman. (This file also stops
// `flutter create .` from adding its default counter test, which would fail
// on this app.)

import 'package:easy_chd/core/chdman.dart';
import 'package:easy_chd/core/format.dart';
import 'package:easy_chd/core/models.dart';
import 'package:easy_chd/ui/chdman_banner.dart';
import 'package:easy_chd/ui/game_list.dart';
import 'package:easy_chd/ui/progress_panel.dart';
import 'package:easy_chd/ui/results_table.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// Puts [child] in the minimal app it needs (theme, text direction,
/// tooltips).
Widget _app(Widget child) => MaterialApp(home: Scaffold(body: child));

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

void main() {
  group('ResultsTable', () {
    const okResult = ConversionResult(
      gamePath: '/games/Okami.iso',
      name: 'Okami.iso',
      status: ResultStatus.ok,
      originalBytes: 4000000,
      chdBytes: 3000000,
      elapsed: Duration(seconds: 90),
      notes: ["Fixed .cue: 'A.bin' -> 'B.bin'"],
    );
    const failedResult = ConversionResult(
      gamePath: '/games/Broken.cue',
      name: 'Broken.cue',
      status: ResultStatus.failed,
      originalBytes: 700000,
      elapsed: Duration(seconds: 5),
      reason: 'chdman exited with code 1',
    );
    const skippedResult = ConversionResult(
      gamePath: '/games/Done.iso',
      name: 'Done.iso',
      status: ResultStatus.skipped,
      originalBytes: 1000,
      elapsed: Duration.zero,
      reason: 'Already converted',
    );
    const results = [okResult, failedResult, skippedResult];

    testWidgets('shows one row per result with its status', (tester) async {
      await tester.pumpWidget(
        _app(ResultsTable(results: results, totals: ResultTotals.of(results))),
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
      final totals = ResultTotals.of(results);
      await tester.pumpWidget(
        _app(ResultsTable(results: results, totals: totals)),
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
    const games = [
      Game(
        path: '/games/Okami.iso',
        relativeName: 'Okami.iso',
        kind: GameKind.iso,
        dataFiles: ['/games/Okami.iso'],
        sizeBytes: 4000000,
      ),
      Game(
        path: '/games/Crash/Crash.cue',
        relativeName: 'Crash/Crash.cue',
        kind: GameKind.cue,
        dataFiles: ['/games/Crash/Crash.cue', '/games/Crash/Crash.bin'],
        sizeBytes: 600000,
        pendingCueFix: CueFix(from: 'Crash (USA).bin', to: 'Crash.bin'),
      ),
      Game(
        path: '/games/Done.iso',
        relativeName: 'Done.iso',
        kind: GameKind.iso,
        dataFiles: ['/games/Done.iso'],
        sizeBytes: 1000,
        alreadyConverted: true,
      ),
    ];

    testWidgets('shows the games and the total size', (tester) async {
      await tester.pumpWidget(
        _app(const GameList(games: games, totalBytes: 4601000)),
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
      tester.view.physicalSize = const Size(420, 520);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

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

  group('ProgressPanel', () {
    testWidgets('shows the current game and its step', (tester) async {
      await tester.pumpWidget(
        _app(
          const ProgressPanel(
            completed: 1,
            total: 3,
            currentGameName: 'Okami.iso',
            progress: ChdmanProgress(ChdmanPhase.compressing, 45.3),
          ),
        ),
      );

      expect(find.text('Overall progress'), findsOneWidget);
      expect(find.text('1 of 3 games'), findsOneWidget);
      expect(find.text('Okami.iso'), findsOneWidget);
      expect(find.text('Compressing ${formatPercent(45.3)}'), findsOneWidget);
    });

    testWidgets('says "Finishing…" after the last game', (tester) async {
      await tester.pumpWidget(
        _app(const ProgressPanel(completed: 3, total: 3)),
      );

      expect(find.text('Finishing…'), findsOneWidget);
      expect(find.text('3 of 3 games'), findsOneWidget);
    });
  });
}
