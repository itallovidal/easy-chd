import 'package:easy_chd/core/models.dart';
import 'package:easy_chd/core/progress_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ProgressParser.feed', () {
    test('parses a compressing update', () {
      final parser = ProgressParser();

      final progress =
          parser.feed('\rCompressing, 45.3% complete... (ratio=40.5%)');

      expect(progress, const ChdmanProgress(ChdmanPhase.compressing, 45.3));
    });

    test('parses the verify phase', () {
      final parser = ProgressParser();

      expect(
        parser.feed('\rVerifying, 12.0% complete...'),
        const ChdmanProgress(ChdmanPhase.verifying, 12.0),
      );
    });

    test('waits for the rest of a line cut in the middle of the number', () {
      final parser = ProgressParser();

      expect(parser.feed('\rCompressing, 4'), isNull);
      expect(
        parser.feed('5.3% complete... (ratio=40.5%)'),
        const ChdmanProgress(ChdmanPhase.compressing, 45.3),
      );
    });

    test('waits for the rest of a line cut inside "% complete"', () {
      final parser = ProgressParser();

      expect(parser.feed('\rVerifying, 80.5% comp'), isNull);
      expect(
        parser.feed('lete...'),
        const ChdmanProgress(ChdmanPhase.verifying, 80.5),
      );
    });

    test('does not return the same update twice', () {
      final parser = ProgressParser();

      expect(
        parser.feed('\rCompressing, 45.3% complete... (rat'),
        const ChdmanProgress(ChdmanPhase.compressing, 45.3),
      );
      expect(parser.feed('io=40.5%)'), isNull);
      expect(parser.feed('\r'), isNull);
    });

    test('returns the last of several updates in one chunk', () {
      final parser = ProgressParser();

      final progress = parser.feed(
        '\rCompressing, 10.0% complete... (ratio=40.0%)'
        '\rCompressing, 20.5% complete... (ratio=41.0%)'
        '\rCompressing, 30.1% complete... (ratio=42.0%)',
      );

      expect(progress, const ChdmanProgress(ChdmanPhase.compressing, 30.1));
    });

    test('handles the carriage return at the end of the line', () {
      // Real chdman builds print "...%)  \r" rather than "\r...".
      final parser = ProgressParser();

      expect(
        parser.feed('Compressing, 1.0% complete... (ratio=50.0%)  \r'),
        const ChdmanProgress(ChdmanPhase.compressing, 1.0),
      );
      expect(
        parser.feed('Compressing, 2.0% complete... (ratio=50.0%)  \r'),
        const ChdmanProgress(ChdmanPhase.compressing, 2.0),
      );
    });

    test('handles CRLF line endings', () {
      final parser = ProgressParser();

      final progress = parser.feed(
        'Compressing, 99.9% complete... (ratio=40.5%)\r\n'
        'Verifying, 50.0% complete...\r\n',
      );

      expect(progress, const ChdmanProgress(ChdmanPhase.verifying, 50.0));
    });

    test('ignores letter case', () {
      final parser = ProgressParser();

      expect(
        parser.feed('VERIFYING, 7.5% COMPLETE\r'),
        const ChdmanProgress(ChdmanPhase.verifying, 7.5),
      );
    });

    test('returns null for output without progress', () {
      final parser = ProgressParser();

      expect(
        parser.feed(
          'chdman - MAME Compressed Hunks of Data (CHD) manager 0.270\n',
        ),
        isNull,
      );
      expect(parser.feed('Output CHD:   game.chd\n'), isNull);
      expect(parser.feed('Compressing, abc% complete\r'), isNull);
      expect(parser.feed('45.3% complete\r'), isNull);
      expect(parser.feed(''), isNull);
    });

    test('keeps working after a long text without line breaks', () {
      final parser = ProgressParser();

      expect(parser.feed('x' * 100000), isNull);
      expect(
        parser.feed('\rVerifying, 50.0% complete...\r'),
        const ChdmanProgress(ChdmanPhase.verifying, 50.0),
      );
    });
  });

  group('ProgressParser.lastLine', () {
    test('is null before any output', () {
      expect(ProgressParser().lastLine, isNull);
    });

    test('is the error message printed after the progress', () {
      final parser = ProgressParser();

      parser.feed('\rCompressing, 12.0% complete... (ratio=40.5%)');
      parser.feed('\rError: file already exists\n');

      expect(parser.lastLine, 'Error: file already exists');
    });

    test('ignores empty lines and surrounding spaces', () {
      final parser = ProgressParser();

      parser.feed('  Error: file already exists   \r\n\r\n  \n');

      expect(parser.lastLine, 'Error: file already exists');
    });

    test('joins a message split across chunks', () {
      final parser = ProgressParser();

      parser.feed('\rError: file al');
      parser.feed('ready exists\n');

      expect(parser.lastLine, 'Error: file already exists');
    });

    test('includes a last line without a line break', () {
      final parser = ProgressParser();

      parser.feed('Compressing, 5.0% complete... (ratio=40.5%)  \r');
      parser.feed('Error: something went wrong');

      expect(parser.lastLine, 'Error: something went wrong');
    });
  });
}
