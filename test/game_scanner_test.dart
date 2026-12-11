import 'dart:convert';
import 'dart:io';

import 'package:easy_chd/core/game_scanner.dart';
import 'package:easy_chd/core/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// "Ação", written with escapes so the test does not depend on how this
/// source file is saved (precomposed vs. decomposed accents).
const accented = 'A\u00e7\u00e3o';

const onimusha = "Onimusha 2 - Samurai's Destiny";

void main() {
  late String root;

  setUp(() async {
    final temp = await Directory.systemTemp.createTemp('easy_chd_scan_');
    root = p.normalize(temp.path);
  });

  tearDown(() async {
    await Directory(root).delete(recursive: true);
  });

  /// Creates [relativePath] inside [root] (and its folders) holding [text],
  /// or [size] zero bytes when [text] is null. Returns the full path.
  Future<String> createFile(
    String relativePath, {
    int size = 0,
    String? text,
  }) async {
    final file = File(p.join(root, relativePath));
    await file.parent.create(recursive: true);
    await file.writeAsBytes(
      text != null ? utf8.encode(text) : List<int>.filled(size, 0),
    );
    return file.path;
  }

  test('finds ISO and CUE games with names, sizes and status', () async {
    final iso = await createFile(p.join(onimusha, '$onimusha.iso'), size: 100);
    final cue = await createFile(
      p.join(accented, 'Jogo (USA).cue'),
      text: 'FILE "Jogo (USA).bin" BINARY\n'
          '  TRACK 01 MODE2/2352\n'
          '    INDEX 01 00:00:00\n',
    );
    final bin = await createFile(p.join(accented, 'Jogo.bin'), size: 200);
    final upper = await createFile('UPPER.ISO', size: 50);
    final done = await createFile(p.join('Done', 'Done.iso'), size: 10);
    await createFile(p.join('Done', 'Done.chd'), size: 5);
    // Not games: must be ignored.
    await createFile('readme.txt', text: 'hello');
    await createFile(p.join(accented, 'cover.jpg'), size: 3);

    final games = await scanFolder(root);

    // Sorted ignoring case; .bin and other files are not listed.
    expect(games.map((game) => game.relativeName), [
      p.join(accented, 'Jogo (USA).cue'),
      p.join('Done', 'Done.iso'),
      p.join(onimusha, '$onimusha.iso'),
      'UPPER.ISO',
    ]);

    final cueGame = games[0];
    expect(cueGame.kind, GameKind.cue);
    expect(cueGame.path, cue);
    expect(cueGame.dataFiles, [cue, bin]);
    expect(cueGame.sizeBytes, await File(cue).length() + 200);
    expect(
      cueGame.pendingCueFix,
      const CueFix(from: 'Jogo (USA).bin', to: 'Jogo.bin'),
    );
    expect(cueGame.problem, isNull);
    expect(cueGame.alreadyConverted, isFalse);

    final doneGame = games[1];
    expect(doneGame.path, done);
    expect(doneGame.alreadyConverted, isTrue);
    expect(doneGame.canConvert, isFalse);

    final isoGame = games[2];
    expect(isoGame.kind, GameKind.iso);
    expect(isoGame.path, iso);
    expect(isoGame.dataFiles, [iso]);
    expect(isoGame.sizeBytes, 100);
    expect(isoGame.pendingCueFix, isNull);
    expect(isoGame.problem, isNull);
    expect(isoGame.alreadyConverted, isFalse);
    expect(isoGame.canConvert, isTrue);

    final upperGame = games[3];
    expect(upperGame.kind, GameKind.iso);
    expect(upperGame.path, upper);
    expect(upperGame.sizeBytes, 50);
  });

  test('keeps a .cue with missing tracks, with a problem', () async {
    final cue = await createFile(
      p.join('Broken', 'Broken.cue'),
      text: 'FILE "Broken (Track 1).bin" BINARY\n'
          'FILE "Broken (Track 2).bin" BINARY\n',
    );

    final games = await scanFolder(root);

    expect(games, hasLength(1));
    final game = games.single;
    expect(game.problem, contains('Broken (Track 2).bin'));
    expect(game.dataFiles, [cue]);
    expect(game.sizeBytes, await File(cue).length());
    expect(game.canConvert, isFalse);
  });

  test('returns an empty list for an empty folder', () async {
    expect(await scanFolder(root), isEmpty);
  });

  test('returns an empty list for a folder that does not exist', () async {
    expect(await scanFolder(p.join(root, 'missing')), isEmpty);
  });

  group('scanGameFile', () {
    test('lists only that game, named by its file name', () async {
      final iso =
          await createFile(p.join(onimusha, '$onimusha.iso'), size: 100);
      // Other games in the same folder are not listed.
      await createFile(p.join(onimusha, 'Other.iso'), size: 10);

      final games = await scanGameFile(iso);

      expect(games, hasLength(1));
      final game = games.single;
      expect(game.path, iso);
      expect(game.relativeName, '$onimusha.iso');
      expect(game.kind, GameKind.iso);
      expect(game.sizeBytes, 100);
      expect(game.canConvert, isTrue);
    });

    test('brings the tracks and the fix of a .cue', () async {
      final cue = await createFile(
        p.join(accented, 'Jogo (USA).cue'),
        text: 'FILE "Jogo (USA).bin" BINARY\n'
            '  TRACK 01 MODE2/2352\n'
            '    INDEX 01 00:00:00\n',
      );
      final bin = await createFile(p.join(accented, 'Jogo.bin'), size: 200);

      final game = (await scanGameFile(cue)).single;

      expect(game.kind, GameKind.cue);
      expect(game.dataFiles, [cue, bin]);
      expect(
        game.pendingCueFix,
        const CueFix(from: 'Jogo (USA).bin', to: 'Jogo.bin'),
      );
    });

    test('knows when the game was already converted', () async {
      final iso = await createFile('Done.iso', size: 10);
      await createFile('Done.chd', size: 5);

      final game = (await scanGameFile(iso)).single;

      expect(game.alreadyConverted, isTrue);
      expect(game.canConvert, isFalse);
    });

    test('accepts a relative path and any letter case', () async {
      final upper = await createFile('UPPER.ISO', size: 50);

      final game = (await scanGameFile(p.relative(upper))).single;

      expect(game.path, upper);
    });

    test('returns an empty list for a game that does not exist', () async {
      expect(await scanGameFile(p.join(root, 'Missing.iso')), isEmpty);
    });

    test('refuses a file that is not a game', () async {
      final text = await createFile('readme.txt', text: 'hello');

      expect(() => scanGameFile(text), throwsArgumentError);
      expect(isGameFile(text), isFalse);
      expect(isGameFile('Game.ISO'), isTrue);
      expect(isGameFile('Game.cue'), isTrue);
    });
  });
}
