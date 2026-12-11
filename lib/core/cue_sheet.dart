// Reading, checking and fixing .cue sheets.
//
// A .cue lists the track files of a CD image in FILE lines:
//   FILE "Game (USA).bin" BINARY
//   FILE Game.bin BINARY
// The names are relative to the folder of the .cue.

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'models.dart';

/// Any line ending: Windows (\r\n), Unix (\n) or old Mac (\r).
final RegExp _lineBreak = RegExp(r'\r\n|\r|\n');

/// One FILE line, matched against a single line without its line ending.
///   group 1: indentation, the FILE keyword and the spaces after it
///   group 2: the name, when written between double quotes
///   group 3: the name, when written without quotes
///   group 4: the rest of the line (file type such as BINARY, trailing spaces)
/// An unquoted name may contain spaces: the file type is the last word.
final RegExp _fileLine = RegExp(
  r'^(\s*FILE\s+)(?:"([^"]*)"|(.+?))((?:\s+\S+)?\s*)$',
  caseSensitive: false,
);

/// Names in a .cue may use either separator (`Disc 1\Track 01.bin` or
/// `Disc 1/Track 01.bin`), whatever the OS that wrote it.
final RegExp _pathSeparators = RegExp(r'[\\/]');

/// Returns the file names referenced by FILE lines, in order, exactly as
/// written (without the quotes). FILE is matched case-insensitively.
List<String> parseCueFileNames(String cueText) {
  final names = <String>[];
  for (final line in cueText.split(_lineBreak)) {
    final match = _fileLine.firstMatch(line);
    if (match != null) {
      names.add(_fileNameOf(match));
    }
  }
  return names;
}

/// Returns [cueText] with the FILE entry named [from] renamed to [to].
/// The new name is always written between double quotes; the rest of the
/// line (file type such as BINARY) and every other line are kept unchanged.
String replaceCueFileName(String cueText, String from, String to) {
  // splitMapJoin visits the lines and the line endings separately, so the
  // original endings (\r\n or \n) are written back untouched.
  return cueText.splitMapJoin(
    _lineBreak,
    onMatch: (lineEnding) => lineEnding[0]!,
    onNonMatch: (line) {
      final match = _fileLine.firstMatch(line);
      if (match == null || _fileNameOf(match) != from) {
        return line;
      }
      return '${match.group(1)!}"$to"${match.group(4)!}';
    },
  );
}

/// What [inspectCue] found out about a .cue sheet.
class CueInspection {
  const CueInspection({required this.binPaths, this.fix, this.problem});

  /// Absolute paths of the track files that exist on disk, in FILE order.
  /// When [fix] is non-null this already contains the fixed file.
  final List<String> binPaths;

  /// Non-null when the .cue points to a missing file that can be fixed.
  final CueFix? fix;

  /// Non-null when the .cue cannot be converted (unreadable, no FILE lines,
  /// or missing files that cannot be fixed). Human-readable, in English.
  final String? problem;
}

/// Reads the .cue at [cuePath] and checks that every referenced file exists.
///
/// Fix rule: when the .cue references exactly ONE file, that file is missing,
/// and the .cue's folder contains exactly one `.bin` (any letter case; macOS
/// `._` metadata files do not count), the result carries a [CueFix] pointing
/// to that `.bin`. In every other case of a
/// missing file, [CueInspection.problem] says which files are missing.
///
/// Never writes anything.
Future<CueInspection> inspectCue(String cuePath) async {
  final String cueText;
  try {
    cueText = _decodeCue(await File(cuePath).readAsBytes()).text;
  } on FileSystemException catch (error) {
    final reason = error.osError?.message ?? error.message;
    return CueInspection(
      binPaths: const [],
      problem: 'Could not read the .cue file ($reason).',
    );
  }

  final names = parseCueFileNames(cueText);
  if (names.isEmpty) {
    return const CueInspection(
      binPaths: [],
      problem: 'The .cue file does not list any track file (no FILE lines).',
    );
  }

  // Sets keep insertion order (FILE order) and drop a file listed twice, so
  // it is not counted or deleted twice later.
  final cueFolder = p.dirname(cuePath);
  final existing = <String>{};
  final missing = <String>{};
  for (final name in names) {
    final trackPath = _trackPath(cueFolder, name);
    if (await File(trackPath).exists()) {
      existing.add(trackPath);
    } else {
      missing.add(name);
    }
  }

  if (missing.isEmpty) {
    return CueInspection(binPaths: existing.toList());
  }

  // The fix rule described above. Typical case: the .bin was renamed from
  // "Game (USA).bin" to "Game.bin" but the .cue was not updated.
  if (names.length == 1) {
    final onlyBin = await _singleBinIn(cueFolder);
    if (onlyBin != null) {
      return CueInspection(
        binPaths: [onlyBin],
        fix: CueFix(from: names.single, to: p.basename(onlyBin)),
      );
    }
  }

  return CueInspection(
    binPaths: existing.toList(),
    problem: 'Missing track file(s): ${missing.join(', ')}',
  );
}

/// Rewrites the .cue at [cuePath] applying [fix]. Keeps the file's original
/// text encoding (UTF-8 when it decodes as UTF-8, otherwise Latin-1).
Future<void> applyCueFix(String cuePath, CueFix fix) async {
  final file = File(cuePath);
  final original = _decodeCue(await file.readAsBytes());
  final fixedText = replaceCueFileName(original.text, fix.from, fix.to);
  if (fixedText == original.text) {
    // No FILE line uses fix.from any more (fixed in the meantime?): leave
    // the file untouched. If it is really broken, chdman reports it.
    return;
  }
  await file.writeAsBytes(
    _encodeCue(fixedText, original.encoding),
    flush: true,
  );
}

/// The file name of a [_fileLine] match, without quotes.
String _fileNameOf(RegExpMatch match) => match.group(2) ?? match.group(3)!;

/// Absolute path of the track [name] listed in a .cue inside [cueFolder].
///
/// Names are usually relative to the .cue's folder, but some tools write
/// absolute paths (`/home/me/Game.bin`, `C:\Games\Game.bin`). Those are used
/// as they are: p.join drops everything before an absolute part (and on
/// Windows a name like `\Games\Game.bin` keeps the drive of the .cue).
String _trackPath(String cueFolder, String name) {
  if (p.isAbsolute(name)) {
    return p.normalize(p.join(cueFolder, name));
  }
  return p.joinAll([cueFolder, ...name.split(_pathSeparators)]);
}

/// Decodes the bytes of a .cue. Most are ASCII or UTF-8, but older Windows
/// tools wrote accented names in Latin-1, which is not valid UTF-8. The
/// encoding is returned too so [applyCueFix] can write the file back the
/// same way.
({String text, Encoding encoding}) _decodeCue(List<int> bytes) {
  try {
    return (text: utf8.decode(bytes), encoding: utf8);
  } on FormatException {
    return (text: latin1.decode(bytes), encoding: latin1);
  }
}

/// Encodes [text] with [preferred], except when [preferred] is Latin-1 and
/// the text has characters Latin-1 cannot store (the new name comes from the
/// disk, where any character is allowed): then UTF-8 is used.
List<int> _encodeCue(String text, Encoding preferred) {
  if (preferred == latin1 && text.codeUnits.any((unit) => unit > 0xFF)) {
    return utf8.encode(text);
  }
  return preferred.encode(text);
}

/// Returns the only `.bin` file (any letter case) directly inside [folder],
/// or null when there is none, there are several, or the folder cannot be
/// listed.
Future<String?> _singleBinIn(String folder) async {
  final bins = <String>[];
  try {
    await for (final entity in Directory(folder).list()) {
      final name = p.basename(entity.path);
      if (entity is File &&
          // "._Game.bin" files are macOS metadata left on USB/exFAT drives,
          // not tracks.
          !name.startsWith('._') &&
          p.extension(name).toLowerCase() == '.bin') {
        bins.add(entity.path);
      }
    }
  } on FileSystemException {
    return null;
  }
  return bins.length == 1 ? bins.single : null;
}
