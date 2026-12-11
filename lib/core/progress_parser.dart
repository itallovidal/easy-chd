// Parses chdman's console output into progress updates.
//
// chdman redraws its progress line with a carriage return ('\r') and no
// newline, e.g.:
//   \rCompressing, 45.3% complete... (ratio=40.5%)
//   \rVerifying, 12.0% complete...
// Output arrives in arbitrary chunks, so a line can be split between two
// chunks. This class keeps the unfinished tail between calls.

import 'dart:math' as math;

import 'models.dart';

/// Incremental parser: create one per chdman run and [feed] it every chunk of
/// text read from the process (stdout and stderr).
class ProgressParser {
  /// A progress message such as `Compressing, 45.3% complete` or
  /// `Verifying, 12.0% complete`. `[^0-9\r\n]*` skips the ", " between the
  /// phase and the number without crossing into another line, so a match
  /// never contains a line break.
  static final RegExp _progressPattern = RegExp(
    r'(Compressing|Verifying)[^0-9\r\n]*([0-9]+(?:\.[0-9]+)?)% complete',
    caseSensitive: false,
  );

  static final RegExp _lineBreak = RegExp(r'[\r\n]');

  /// chdman's lines are short, so the unfinished tail only gets longer than
  /// this when the output has no line breaks at all. The cap keeps memory
  /// bounded in that case.
  static const int _maxCarryLength = 1024;

  /// Text after the last line break seen so far (an unfinished line).
  String _carry = '';

  /// Position inside [_carry] up to which updates were already returned.
  /// A match can be found in the unfinished tail; without this, it would be
  /// found (and returned) again when the next chunk arrives.
  int _reportedUpTo = 0;

  /// Last non-empty line that ended with a line break, trimmed.
  String? _lastFinishedLine;

  /// Feeds a chunk of decoded text. Returns the most recent progress update
  /// found in the text seen so far that was not returned before, or null when
  /// this chunk completed no new update.
  ChdmanProgress? feed(String chunk) {
    final text = _carry + chunk;

    // The pattern requires "% complete" right after the number, so a line cut
    // in the middle of the number simply does not match until the rest of it
    // arrives.
    ChdmanProgress? latest;
    var reportedUpTo = _reportedUpTo;
    for (final match in _progressPattern.allMatches(text, _reportedUpTo)) {
      latest = _toProgress(match);
      reportedUpTo = match.end;
    }

    // Everything before the last line break is made of finished lines; the
    // rest is kept for the next chunk.
    final tailStart =
        math.max(text.lastIndexOf('\r'), text.lastIndexOf('\n')) + 1;
    if (tailStart > 0) {
      _rememberLastLine(text.substring(0, tailStart));
    }
    var tail = text.substring(tailStart);
    reportedUpTo = math.max(0, reportedUpTo - tailStart);

    if (tail.length > _maxCarryLength) {
      final dropped = tail.length - _maxCarryLength;
      tail = tail.substring(dropped);
      reportedUpTo = math.max(0, reportedUpTo - dropped);
    }

    _carry = tail;
    _reportedUpTo = reportedUpTo;
    return latest;
  }

  /// The last non-empty line seen (split on '\r' and '\n'), trimmed.
  /// Used as the error message when chdman fails.
  String? get lastLine {
    // An unfinished last line counts too: chdman's final message may not end
    // with a line break.
    final unfinished = _carry.trim();
    return unfinished.isNotEmpty ? unfinished : _lastFinishedLine;
  }

  void _rememberLastLine(String finishedText) {
    final lines = finishedText.split(_lineBreak);
    for (final line in lines.reversed) {
      final trimmed = line.trim();
      if (trimmed.isNotEmpty) {
        _lastFinishedLine = trimmed;
        return;
      }
    }
  }

  static ChdmanProgress _toProgress(RegExpMatch match) {
    final phase = match.group(1)!.toLowerCase() == 'verifying'
        ? ChdmanPhase.verifying
        : ChdmanPhase.compressing;
    return ChdmanProgress(phase, double.parse(match.group(2)!));
  }
}
