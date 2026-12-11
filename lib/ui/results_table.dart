// One row per finished game, plus a bold totals row at the bottom.

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../core/format.dart';
import '../core/models.dart';

/// Shown in cells that have no value (e.g. "Saved" for a failed game).
const _dash = '—';

class ResultsTable extends StatefulWidget {
  const ResultsTable({
    super.key,
    required this.results,
    required this.totals,
    this.totalTime,
    this.onOpenFolder,
  });

  final List<ConversionResult> results;

  /// Totals of [results], for the last row.
  final ResultTotals totals;

  /// How long the whole run took, shown in the "Time" cell of the last row.
  ///
  /// When null, that cell shows [ResultTotals.elapsed], the sum of the
  /// games' own times. That sum is too big when games were converted at the
  /// same time (two games of 10 minutes side by side add up to 20 minutes,
  /// but the run took 10), so pass the run's real time whenever it is known.
  final Duration? totalTime;

  /// Called with the folder of a game when its "Open folder" button is
  /// pressed. When null (the history page), the table has no such buttons.
  final ValueChanged<String>? onOpenFolder;

  @override
  State<ResultsTable> createState() => _ResultsTableState();
}

class _ResultsTableState extends State<ResultsTable> {
  // The table can be taller AND wider than its area, so it has two scroll
  // views. Explicit controllers let both scrollbars be dragged with the
  // mouse.
  final _vertical = ScrollController();
  final _horizontal = ScrollController();

  @override
  void dispose() {
    _vertical.dispose();
    _horizontal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.results.isEmpty) {
      return const Card.outlined(
        margin: EdgeInsets.zero,
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Results will appear here as each game finishes.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    return Card.outlined(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) => ScrollConfiguration(
          // We add our own scrollbars below; this turns off the automatic
          // desktop ones so they don't show up twice.
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: Scrollbar(
            controller: _vertical,
            child: SingleChildScrollView(
              controller: _vertical,
              child: Scrollbar(
                controller: _horizontal,
                child: SingleChildScrollView(
                  controller: _horizontal,
                  scrollDirection: Axis.horizontal,
                  // At least as wide as the card, so a narrow table still
                  // fills it instead of floating on the left.
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minWidth: constraints.maxWidth),
                    child: _buildTable(context),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTable(BuildContext context) {
    return DataTable(
      // A bit denser than the default (48 px rows): this is a desktop app
      // and the table often shares the window with the game list.
      headingRowHeight: 44,
      dataRowMinHeight: 36,
      dataRowMaxHeight: 44,
      // The "Open folder" buttons come first: the table is often wider than
      // its card, and a last column would be hidden on the right.
      columns: [
        if (widget.onOpenFolder != null)
          const DataColumn(label: SizedBox.shrink()),
        const DataColumn(label: Text('Game')),
        const DataColumn(label: Text('Original'), numeric: true),
        const DataColumn(label: Text('CHD'), numeric: true),
        const DataColumn(label: Text('Saved'), numeric: true),
        const DataColumn(label: Text('Time'), numeric: true),
        const DataColumn(label: Text('Status')),
      ],
      rows: [
        for (final result in widget.results) _resultRow(result),
        _totalsRow(context, widget.totals),
      ],
    );
  }

  DataRow _resultRow(ConversionResult result) {
    final chdBytes = result.chdBytes;
    final saved = result.status == ResultStatus.ok
        ? '${formatBytes(result.savedBytes)} '
              '(${formatPercent(result.savedPercent)})'
        : _dash;

    return DataRow(
      cells: [
        if (widget.onOpenFolder case final onOpenFolder?)
          DataCell(
            IconButton(
              icon: const Icon(Icons.folder_open_outlined),
              tooltip: 'Open folder',
              visualDensity: VisualDensity.compact,
              onPressed: () => onOpenFolder(p.dirname(result.gamePath)),
            ),
          ),
        DataCell(_GameName(name: result.name)),
        DataCell(Text(formatBytes(result.originalBytes))),
        DataCell(Text(chdBytes == null ? _dash : formatBytes(chdBytes))),
        DataCell(Text(saved)),
        DataCell(Text(formatDuration(result.elapsed))),
        DataCell(_StatusCell(result: result)),
      ],
    );
  }

  DataRow _totalsRow(BuildContext context, ResultTotals totals) {
    const bold = TextStyle(fontWeight: FontWeight.bold);
    final summary =
        '${totals.okCount} OK · ${totals.failedCount} failed · '
        '${totals.skippedCount} skipped';

    return DataRow(
      color: WidgetStatePropertyAll(
        Theme.of(context).colorScheme.surfaceContainerHigh,
      ),
      cells: [
        if (widget.onOpenFolder != null) const DataCell(SizedBox.shrink()),
        const DataCell(Text('Total', style: bold)),
        DataCell(Text(formatBytes(totals.originalBytes), style: bold)),
        DataCell(Text(formatBytes(totals.chdBytes), style: bold)),
        DataCell(
          Text(
            '${formatBytes(totals.savedBytes)} '
            '(${formatPercent(totals.savedPercent)})',
            style: bold,
          ),
        ),
        // `??` uses the value on its right when the one on its left is null.
        DataCell(
          Text(
            formatDuration(widget.totalTime ?? totals.elapsed),
            style: bold,
          ),
        ),
        DataCell(Text(summary, style: bold)),
      ],
    );
  }
}

/// The game name, shortened with "…" when very long (full name on hover).
class _GameName extends StatelessWidget {
  const _GameName({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: Tooltip(
        message: name,
        child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}

/// "✅ OK", "❌ Failed" or "⏭️ Skipped". Hovering a failed or skipped status
/// shows the reason; an extra info icon lists the notes, if any.
class _StatusCell extends StatelessWidget {
  const _StatusCell({required this.result});

  final ConversionResult result;

  @override
  Widget build(BuildContext context) {
    final label = switch (result.status) {
      ResultStatus.ok => '✅ OK',
      ResultStatus.failed => '❌ Failed',
      ResultStatus.skipped => '⏭️ Skipped',
    };

    Widget status = Text(label);
    final reason = result.reason;
    if (reason != null && result.status != ResultStatus.ok) {
      status = Tooltip(message: reason, child: status);
    }

    if (result.notes.isEmpty) return status;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        status,
        const SizedBox(width: 8),
        Tooltip(
          message: result.notes.join('\n'),
          child: Icon(
            Icons.info_outline,
            size: 18,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
