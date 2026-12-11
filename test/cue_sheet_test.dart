import 'dart:convert';
import 'dart:io';

import 'package:easy_chd/core/cue_sheet.dart';
import 'package:easy_chd/core/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// "Ação", written with escapes so the test does not depend on how this
/// source file is saved (precomposed vs. decomposed accents).
const accented = 'A\u00e7\u00e3o';

void main() {
  group('parseCueFileNames', () {
    test('reads quoted names', () {
      const cue = 'FILE "Game (USA).bin" BINARY\n'
          '  TRACK 01 MODE2/2352\n'
          '    INDEX 01 00:00:00\n';

      expect(parseCueFileNames(cue), ['Game (USA).bin']);
    });

    test('reads unquoted names', () {
      expect(parseCueFileNames('FILE Game.bin BINARY\n'), ['Game.bin']);
    });

    test('reads an unquoted name with spaces', () {
      expect(
        parseCueFileNames('FILE Game (USA).bin BINARY'),
        ['Game (USA).bin'],
      );
    });

    test('matches FILE in any case and after indentation', () {
      const cue = '  file "a.bin" binary\r\n\tFiLe b.bin BINARY\r\n';

      expect(parseCueFileNames(cue), ['a.bin', 'b.bin']);
    });

    test('returns every track in order', () {
      const cue = 'FILE "Game (Track 1).bin" BINARY\n'
          '  TRACK 01 MODE2/2352\n'
          '    INDEX 01 00:00:00\n'
          'FILE "Game (Track 2).bin" BINARY\n'
          '  TRACK 02 AUDIO\n'
          '    INDEX 00 00:00:00\n'
          '    INDEX 01 00:02:00\n';

      expect(
        parseCueFileNames(cue),
        ['Game (Track 1).bin', 'Game (Track 2).bin'],
      );
    });

    test('ignores lines that are not FILE lines', () {
      const cue = 'REM FILE "comment.bin"\n'
          'TITLE "FILE"\n'
          'FILENAME.bin\n'
          'CATALOG 0000000000000\n';

      expect(parseCueFileNames(cue), isEmpty);
    });
  });

  group('replaceCueFileName', () {
    test('renames only the matching entry and quotes the new name', () {
      const cue = 'FILE "Game (Track 1).bin" BINARY\n'
          '  TRACK 01 MODE2/2352\n'
          'FILE Track2.bin BINARY\n'
          '  TRACK 02 AUDIO\n';

      expect(
        replaceCueFileName(cue, 'Track2.bin', 'Game (Track 2).bin'),
        'FILE "Game (Track 1).bin" BINARY\n'
        '  TRACK 01 MODE2/2352\n'
        'FILE "Game (Track 2).bin" BINARY\n'
        '  TRACK 02 AUDIO\n',
      );
    });

    test('keeps CRLF line endings, indentation and keyword case', () {
      const cue = '  file "Jogo (USA).bin" binary\r\n  TRACK 01 MODE2/2352\r\n';

      expect(
        replaceCueFileName(cue, 'Jogo (USA).bin', 'Jogo.bin'),
        '  file "Jogo.bin" binary\r\n  TRACK 01 MODE2/2352\r\n',
      );
    });

    test('returns the text unchanged when no entry matches', () {
      const cue = 'FILE "Game.bin" BINARY\n';

      expect(replaceCueFileName(cue, 'Other.bin', 'New.bin'), cue);
    });
  });

  group('inspectCue and applyCueFix', () {
    late String dir;

    setUp(() async {
      final temp = await Directory.systemTemp.createTemp('easy_chd_cue_');
      dir = p.normalize(temp.path);
    });

    tearDown(() async {
      await Directory(dir).delete(recursive: true);
    });

    /// Writes [bytes] to [relativePath] inside [dir] (creating folders) and
    /// returns the full path.
    Future<String> write(String relativePath, List<int> bytes) async {
      final file = File(p.join(dir, relativePath));
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes);
      return file.path;
    }

    Future<String> writeText(String relativePath, String text) =>
        write(relativePath, utf8.encode(text));

    test('finds every track when all files exist', () async {
      final cue = await writeText(
        'Game.cue',
        'FILE "Game (Track 1).bin" BINARY\n'
            '  TRACK 01 MODE2/2352\n'
            'FILE Track2.bin BINARY\n'
            '  TRACK 02 AUDIO\n',
      );
      final track1 = await write('Game (Track 1).bin', [0]);
      final track2 = await write('Track2.bin', [0]);

      final result = await inspectCue(cue);

      expect(result.binPaths, [track1, track2]);
      expect(result.fix, isNull);
      expect(result.problem, isNull);
    });

    test('fixes a renamed .bin and is clean after applyCueFix', () async {
      const original = 'FILE "Jogo (USA).bin" BINARY\n'
          '  TRACK 01 MODE2/2352\n'
          '    INDEX 01 00:00:00\n';
      final cue = await writeText('Jogo (USA).cue', original);
      final bin = await write('Jogo.bin', [0]);

      final result = await inspectCue(cue);

      expect(result.fix, const CueFix(from: 'Jogo (USA).bin', to: 'Jogo.bin'));
      expect(result.binPaths, [bin]);
      expect(result.problem, isNull);
      // inspectCue never writes.
      expect(await File(cue).readAsString(), original);

      await applyCueFix(cue, result.fix!);

      expect(
        await File(cue).readAsString(),
        'FILE "Jogo.bin" BINARY\n'
        '  TRACK 01 MODE2/2352\n'
        '    INDEX 01 00:00:00\n',
      );
      final again = await inspectCue(cue);
      expect(again.fix, isNull);
      expect(again.problem, isNull);
      expect(again.binPaths, [bin]);
    });

    test('does not guess when the folder has several .bin files', () async {
      final cue = await writeText('Game.cue', 'FILE "Game (USA).bin" BINARY\n');
      await write('Game.bin', [0]);
      await write('Other.bin', [0]);

      final result = await inspectCue(cue);

      expect(result.fix, isNull);
      expect(result.problem, 'Missing track file(s): Game (USA).bin');
      expect(result.binPaths, isEmpty);
    });

    test('ignores macOS "._" metadata files when looking for the only .bin',
        () async {
      final cue = await writeText('Game.cue', 'FILE "Game (USA).bin" BINARY\n');
      final bin = await write('Game.bin', [0]);
      await write('._Game.bin', [0]);

      final result = await inspectCue(cue);

      expect(result.fix, const CueFix(from: 'Game (USA).bin', to: 'Game.bin'));
      expect(result.binPaths, [bin]);
      expect(result.problem, isNull);
    });

    test('uses an absolute FILE path as it is', () async {
      final track = await write(p.join('Elsewhere', 'Game.bin'), [0]);
      // The .cue's own folder has no .bin at all, so this only passes when
      // the absolute path is followed.
      final cue = await writeText(
        p.join('Cue', 'Game.cue'),
        'FILE "$track" BINARY\n',
      );

      final result = await inspectCue(cue);

      expect(result.problem, isNull);
      expect(result.fix, isNull);
      expect(result.binPaths, [track]);
    });

    test('never fixes a .cue with several FILE lines', () async {
      final cue = await writeText(
        'Game.cue',
        'FILE "Game (Track 1).bin" BINARY\n'
            'FILE "Game (Track 2).bin" BINARY\n',
      );
      final track1 = await write('Game (Track 1).bin', [0]);

      final result = await inspectCue(cue);

      expect(result.fix, isNull);
      expect(result.problem, 'Missing track file(s): Game (Track 2).bin');
      expect(result.binPaths, [track1]);
    });

    test('accepts a name that differs only in letter case', () async {
      // Windows and macOS file systems ignore case, so GAME.BIN is found as
      // written. On Linux it is missing and the single-.bin rule fixes it.
      // Only what holds on both is checked.
      final cue = await writeText('game.cue', 'FILE "GAME.BIN" BINARY\n');
      await write('game.bin', [0]);

      final result = await inspectCue(cue);

      expect(result.problem, isNull);
      expect(result.binPaths, hasLength(1));
      expect(p.basename(result.binPaths.single).toLowerCase(), 'game.bin');
      if (result.fix != null) {
        expect(result.fix, const CueFix(from: 'GAME.BIN', to: 'game.bin'));
      }
    });

    test('resolves names in subfolders written with either separator',
        () async {
      final cue = await writeText(
        'Game.cue',
        'FILE "Disc\\Track 1.bin" BINARY\n'
            'FILE "Disc/Track 2.bin" BINARY\n',
      );
      final track1 = await write(p.join('Disc', 'Track 1.bin'), [0]);
      final track2 = await write(p.join('Disc', 'Track 2.bin'), [0]);

      final result = await inspectCue(cue);

      expect(result.problem, isNull);
      expect(result.binPaths, [track1, track2]);
    });

    test('reports a .cue without FILE lines', () async {
      final cue = await writeText('Empty.cue', 'REM nothing here\n');

      final result = await inspectCue(cue);

      expect(result.problem, isNotNull);
      expect(result.fix, isNull);
      expect(result.binPaths, isEmpty);
    });

    test('reports a .cue that cannot be read', () async {
      final result = await inspectCue(p.join(dir, 'Missing.cue'));

      expect(result.problem, isNotNull);
      expect(result.fix, isNull);
      expect(result.binPaths, isEmpty);
    });

    test('applyCueFix keeps CRLF line endings', () async {
      final cue = await writeText(
        'Game.cue',
        'FILE "Game (USA).bin" BINARY\r\n'
            '  TRACK 01 MODE2/2352\r\n'
            '    INDEX 01 00:00:00\r\n',
      );

      await applyCueFix(
        cue,
        const CueFix(from: 'Game (USA).bin', to: 'Game.bin'),
      );

      expect(
        await File(cue).readAsString(),
        'FILE "Game.bin" BINARY\r\n'
        '  TRACK 01 MODE2/2352\r\n'
        '    INDEX 01 00:00:00\r\n',
      );
    });

    test('round-trips a Latin-1 .cue with an accented name', () async {
      final cue = await write(
        '$accented (USA).cue',
        latin1.encode('FILE "$accented (USA).bin" BINARY\r\n'
            '  TRACK 01 MODE2/2352\r\n'),
      );
      final bin = await write('$accented.bin', [0]);

      final result = await inspectCue(cue);

      expect(
        result.fix,
        const CueFix(from: '$accented (USA).bin', to: '$accented.bin'),
      );
      expect(result.binPaths, [bin]);

      await applyCueFix(cue, result.fix!);

      // Still Latin-1, byte for byte.
      expect(
        await File(cue).readAsBytes(),
        latin1.encode('FILE "$accented.bin" BINARY\r\n'
            '  TRACK 01 MODE2/2352\r\n'),
      );
      final again = await inspectCue(cue);
      expect(again.fix, isNull);
      expect(again.problem, isNull);
      expect(again.binPaths, [bin]);
    });

    test('applyCueFix keeps a UTF-8 .cue in UTF-8', () async {
      final cue = await writeText(
        'Game.cue',
        'FILE "$accented (USA).bin" BINARY\n',
      );

      await applyCueFix(
        cue,
        const CueFix(from: '$accented (USA).bin', to: '$accented.bin'),
      );

      expect(
        await File(cue).readAsBytes(),
        utf8.encode('FILE "$accented.bin" BINARY\n'),
      );
    });

    test('applyCueFix writes UTF-8 when Latin-1 cannot hold the new name',
        () async {
      const oldName = 'Café (USA).bin'; // "é" exists in Latin-1...
      const newName = 'Café €.bin'; // ...but "€" does not.
      final cue = await write(
        'Cafe.cue',
        latin1.encode('FILE "$oldName" BINARY\n'),
      );

      await applyCueFix(cue, const CueFix(from: oldName, to: newName));

      expect(
        await File(cue).readAsBytes(),
        utf8.encode('FILE "$newName" BINARY\n'),
      );
    });
  });
}
