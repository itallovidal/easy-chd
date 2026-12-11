// The history of past runs, newest first. Each run can be opened to see its
// results table.

import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../core/models.dart';
import 'results_table.dart';

/// The results table of a run never gets taller than this: it scrolls
/// instead.
const double _maxTableHeight = 400;

/// Rough heights of the results table's header and rows, used to make the
/// table just tall enough for a run with only a few games.
const double _tableHeaderHeight = 56;
const double _tableRowHeight = 40;

/// Formats [time] as "2026-03-07 09:05", in this computer's time zone.
String formatSessionDate(DateTime time) {
  final local = time.toLocal();
  String twoDigits(int value) => value.toString().padLeft(2, '0');
  return '${local.year}-${twoDigits(local.month)}-${twoDigits(local.day)} '
      '${twoDigits(local.hour)}:${twoDigits(local.minute)}';
}

/// The page opened by the "History" button of the app bar.
class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key, required this.loadHistory});

  /// Reads the saved runs, newest first (ConversionController.loadHistory).
  final Future<List<HistorySession>> Function() loadHistory;

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  /// Started once, when the page opens. (Starting it in build() would read
  /// the file again on every rebuild.)
  late final Future<List<HistorySession>> _history;

  @override
  void initState() {
    super.initState();
    _history = widget.loadHistory();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('History')),
      // FutureBuilder rebuilds when the history has been read.
      body: FutureBuilder<List<HistorySession>>(
        future: _history,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const _CenteredText('Could not read the history.');
          }
          final sessions = snapshot.data;
          if (sessions == null) {
            return const Center(child: CircularProgressIndicator());
          }
          return HistoryList(sessions: sessions);
        },
      ),
    );
  }
}

/// One entry per run. Tapping an entry opens its results table.
class HistoryList extends StatelessWidget {
  const HistoryList({super.key, required this.sessions});

  /// The runs to show, newest first.
  final List<HistorySession> sessions;

  @override
  Widget build(BuildContext context) {
    if (sessions.isEmpty) return const _CenteredText('No conversions yet.');

    // ListView.builder only builds the entries that are visible.
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: sessions.length,
      itemBuilder: (context, index) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: _SessionTile(session: sessions[index]),
      ),
    );
  }
}

/// One run: when, which folder, how it went. Expands to the results table.
class _SessionTile extends StatelessWidget {
  const _SessionTile({required this.session});

  final HistorySession session;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final totals = session.totals;
    final counts = '✅ ${totals.okCount} OK · '
        '❌ ${totals.failedCount} failed · '
        '⏭️ ${totals.skippedCount} skipped';
    final saved = 'Saved ${formatBytes(totals.savedBytes)} '
        '(${formatPercent(totals.savedPercent)}) · '
        'took ${formatDuration(session.elapsed)}';

    return Card.outlined(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        // No extra lines around the tile when it opens: the card already
        // has an outline.
        shape: const Border(),
        collapsedShape: const Border(),
        title: Text(
          formatSessionDate(session.startedAt),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Tooltip(
              message: session.folder,
              child: Text(
                session.folder,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text(counts, maxLines: 2, overflow: TextOverflow.ellipsis),
            Text(
              saved,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        // The results table is only built when the tile is opened.
        children: [
          if (session.results.isEmpty)
            const Text('No game was finished in this run.')
          else
            SizedBox(
              height: _tableHeight(session.results.length),
              child: ResultsTable(
                results: session.results,
                totals: totals,
                // The run's real time, as in "took …" above. (The sum of
                // the games' times is too big when two ran at once.)
                totalTime: session.elapsed,
              ),
            ),
        ],
      ),
    );
  }

  /// Room for the header, every game and the totals row, up to
  /// [_maxTableHeight].
  static double _tableHeight(int resultCount) => min(
        _maxTableHeight,
        _tableHeaderHeight + (resultCount + 1) * _tableRowHeight,
      );
}

/// A short text in the middle of the page.
class _CenteredText extends StatelessWidget {
  const _CenteredText(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Text(text, textAlign: TextAlign.center),
      ),
    );
  }
}
