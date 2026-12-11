import 'package:easy_chd/core/format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const kb = 1024;
  const mb = 1024 * kb;
  const gb = 1024 * mb;
  const tb = 1024 * gb;

  group('formatBytes', () {
    test('shows whole bytes without decimals', () {
      expect(formatBytes(0), '0 B');
      expect(formatBytes(512), '512 B');
      expect(formatBytes(1023), '1023 B');
    });

    test('shows KB and MB with one decimal', () {
      expect(formatBytes(kb), '1.0 KB');
      expect(formatBytes(1536), '1.5 KB');
      expect(formatBytes(700 * mb), '700.0 MB');
    });

    test('shows GB and TB with two decimals', () {
      expect(formatBytes(4692251771), '4.37 GB');
      expect(formatBytes(gb + gb ~/ 2), '1.50 GB');
      expect(formatBytes(2 * tb), '2.00 TB');
    });

    test('moves to the next unit instead of showing 1024', () {
      expect(formatBytes(mb - 1), '1.0 MB');
    });

    test('stays in TB for huge sizes', () {
      expect(formatBytes(5 * 1024 * tb), '5120.00 TB');
    });

    test('keeps the sign of negative values', () {
      expect(formatBytes(-1), '-1 B');
      expect(formatBytes(-1536), '-1.5 KB');
      expect(formatBytes(-4692251771), '-4.37 GB');
    });
  });

  group('formatDuration', () {
    test('shows seconds only under a minute', () {
      expect(formatDuration(Duration.zero), '0s');
      expect(formatDuration(const Duration(seconds: 12)), '12s');
      expect(formatDuration(const Duration(milliseconds: 1999)), '1s');
    });

    test('shows minutes and two-digit seconds under an hour', () {
      expect(formatDuration(const Duration(minutes: 1)), '1m 00s');
      expect(formatDuration(const Duration(minutes: 4, seconds: 5)), '4m 05s');
    });

    test('shows hours, minutes and seconds', () {
      expect(
        formatDuration(const Duration(hours: 1, minutes: 2, seconds: 3)),
        '1h 02m 03s',
      );
      expect(formatDuration(const Duration(hours: 1)), '1h 00m 00s');
      expect(formatDuration(const Duration(hours: 25, minutes: 1)),
          '25h 01m 00s');
    });

    test('keeps the sign of negative durations', () {
      expect(formatDuration(const Duration(seconds: -65)), '-1m 05s');
      expect(formatDuration(const Duration(milliseconds: -400)), '0s');
    });
  });

  group('formatPercent', () {
    test('shows one decimal', () {
      expect(formatPercent(0), '0.0%');
      expect(formatPercent(45.3), '45.3%');
      expect(formatPercent(45.26), '45.3%');
      expect(formatPercent(100), '100.0%');
    });

    test('keeps the sign of negative values', () {
      expect(formatPercent(-12.34), '-12.3%');
    });

    test('does not show "-0.0%"', () {
      expect(formatPercent(-0.04), '0.0%');
    });
  });
}
