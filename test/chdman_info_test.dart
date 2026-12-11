// Tests for ChdmanInfo.fromOutput, which reads chdman's usage screen.

import 'package:easy_chd/core/chdman.dart';
import 'package:flutter_test/flutter_test.dart';

/// The first lines chdman prints when run without arguments, for [version]
/// (e.g. `0.264`).
String usageScreen(String version) {
  final digits = version.replaceAll('.', '');
  return 'chdman - MAME Compressed Hunks of Data (CHD) manager '
      '$version (mame$digits)\n'
      'Usage:\n'
      '   chdman info [options], where valid options are:\n';
}

void main() {
  group('ChdmanInfo.fromOutput', () {
    test('reads the version from the real banner', () {
      final info = ChdmanInfo.fromOutput(
        'chdman - MAME Compressed Hunks of Data (CHD) manager 0.264 '
        '(mame0264)\n',
      );

      expect(info, isNotNull);
      expect(info!.version, '0.264');
      expect(info.minorVersion, 264);
      expect(info.supportsCreateDvd, isTrue);
    });

    test('0.242 (Ubuntu 22.04) has no createdvd', () {
      final info = ChdmanInfo.fromOutput(usageScreen('0.242'));

      expect(info, isNotNull);
      expect(info!.minorVersion, 242);
      expect(info.supportsCreateDvd, isFalse);
    });

    test('0.255 is the first version with createdvd', () {
      final info = ChdmanInfo.fromOutput(usageScreen('0.255'));

      expect(info, isNotNull);
      expect(info!.minorVersion, 255);
      expect(info.supportsCreateDvd, isTrue);
    });

    test('returns null for a program that is not chdman', () {
      expect(
        ChdmanInfo.fromOutput('Usage: cat [OPTION]... [FILE]...\n'),
        isNull,
      );
      expect(ChdmanInfo.fromOutput(''), isNull);
    });

    test('chdman without a readable version: unknown, but allowed', () {
      final info = ChdmanInfo.fromOutput(
        'chdman - MAME Compressed Hunks of Data (CHD) manager\n'
        'Usage:\n',
      );

      expect(info, isNotNull);
      expect(info!.version, isNull);
      expect(info.minorVersion, isNull);
      expect(info.supportsCreateDvd, isTrue);
    });
  });
}
