// Finds the games (.iso and .cue files) inside a folder.

import 'dart:io';

import 'package:path/path.dart' as p;

import 'cue_sheet.dart';
import 'models.dart';

/// File extensions (lower case) that mark a game.
const Set<String> _gameExtensions = {'.iso', '.cue'};

/// System folders Windows creates on every drive. They never hold games the
/// user wants converted (deleted games live in $RECYCLE.BIN).
const Set<String> _ignoredFolders = {
  r'$recycle.bin',
  'system volume information',
};

/// Recursively scans [root] for `.iso` and `.cue` files (extension matched
/// case-insensitively) and returns them sorted by [Game.relativeName].
///
/// - Does not follow symbolic links.
/// - Folders or files that cannot be read are skipped, not fatal.
/// - For a .cue, uses `inspectCue` to fill [Game.dataFiles],
///   [Game.pendingCueFix] and [Game.problem].
/// - [Game.alreadyConverted] is true when the .chd already exists.
Future<List<Game>> scanFolder(String root) async {
  final rootPath = p.normalize(p.absolute(root));
  final games = <Game>[];

  // One game at a time: a parallel scan of a big library could open
  // thousands of files at once and hit the OS limit of open files.
  for (final path in await _findGameFiles(rootPath)) {
    final game = await _scanGame(rootPath, path);
    if (game != null) {
      games.add(game);
    }
  }

  games.sort(_byRelativeName);
  return games;
}

/// Whether [path] names a game file (`.iso` or `.cue`, any letter case). Only
/// looks at the name: the file may not exist.
bool isGameFile(String path) => _isGameFile(path);

/// Scans the single game file [path] (an `.iso` or a `.cue`), for converting
/// one game without its folder. Returns a list (like [scanFolder]) with that
/// one game, whose [Game.relativeName] is just the file name.
///
/// Returns an empty list when the file cannot be read any more. Throws an
/// [ArgumentError] when [path] is not an `.iso` or `.cue` file name.
Future<List<Game>> scanGameFile(String path) async {
  if (!_isGameFile(path)) {
    throw ArgumentError.value(path, 'path', 'not an .iso or .cue file');
  }
  final file = p.normalize(p.absolute(path));
  final game = await _scanGame(p.dirname(file), file);
  return game == null ? const [] : [game];
}

/// Lists every game file below [root].
///
/// Walks one folder at a time instead of using a single recursive `list()`,
/// so a folder that cannot be read (permission denied, removed while
/// scanning, ...) only skips that folder and not the rest of the scan.
Future<List<String>> _findGameFiles(String root) async {
  final found = <String>[];
  final foldersToVisit = <Directory>[Directory(root)];

  while (foldersToVisit.isNotEmpty) {
    final folder = foldersToVisit.removeLast();
    try {
      // With followLinks: false, symbolic links come back as Link objects and
      // are ignored. That also protects against folder loops.
      await for (final entity in folder.list(followLinks: false)) {
        final name = p.basename(entity.path).toLowerCase();
        if (entity is Directory) {
          if (!_ignoredFolders.contains(name)) foldersToVisit.add(entity);
        } else if (entity is File &&
            // "._Game.iso" files are macOS metadata left on USB/exFAT
            // drives, not games.
            !name.startsWith('._') &&
            _isGameFile(entity.path)) {
          found.add(entity.path);
        }
      }
    } on FileSystemException {
      // Unreadable folder: skip it (games found before the error are kept).
    }
  }
  return found;
}

bool _isGameFile(String path) =>
    _gameExtensions.contains(p.extension(path).toLowerCase());

/// Builds the [Game] for one .iso or .cue file, or returns null when its
/// files cannot be read any more (e.g. deleted while scanning).
Future<Game?> _scanGame(String root, String path) async {
  final kind =
      p.extension(path).toLowerCase() == '.iso' ? GameKind.iso : GameKind.cue;

  // An ISO is a single file. A CUE also brings its track files, and maybe a
  // fix to apply or a problem that prevents converting it.
  final inspection = kind == GameKind.cue
      ? await inspectCue(path)
      : const CueInspection(binPaths: []);
  final dataFiles = [path, ...inspection.binPaths];

  final int sizeBytes;
  try {
    sizeBytes = await _totalSize(dataFiles);
  } on FileSystemException {
    return null;
  }

  // The game is built once without the flag so the .chd location comes from
  // Game.chdPath (a single rule for the whole app), then rebuilt with
  // alreadyConverted: true when that .chd exists.
  Game build({bool alreadyConverted = false}) => Game(
        path: path,
        relativeName: p.relative(path, from: root),
        kind: kind,
        dataFiles: dataFiles,
        sizeBytes: sizeBytes,
        alreadyConverted: alreadyConverted,
        pendingCueFix: inspection.fix,
        problem: inspection.problem,
      );

  final game = build();
  return await File(game.chdPath).exists()
      ? build(alreadyConverted: true)
      : game;
}

Future<int> _totalSize(List<String> paths) async {
  var total = 0;
  for (final path in paths) {
    total += await File(path).length();
  }
  return total;
}

/// Case-insensitive order, so `ace combat` and `Ace Combat 2` sit together.
/// Names that differ only in case are then ordered exactly, so the result
/// does not depend on the order the OS listed the files.
int _byRelativeName(Game a, Game b) {
  final ignoringCase =
      a.relativeName.toLowerCase().compareTo(b.relativeName.toLowerCase());
  return ignoringCase != 0
      ? ignoringCase
      : a.relativeName.compareTo(b.relativeName);
}
