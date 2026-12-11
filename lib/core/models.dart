// Shared data types used by every layer of the app.
//
// These classes are deliberately "dumb": they only hold data and know how to
// turn themselves into JSON. All the behaviour (scanning, converting, ...)
// lives in the other files of `lib/core/`.

import 'package:path/path.dart' as p;

/// The two kinds of disc images Easy CHD knows how to convert.
enum GameKind {
  /// A DVD image (PS2 and similar), converted with `chdman createdvd`.
  iso,

  /// A CD image described by a .cue sheet plus one or more .bin tracks,
  /// converted with `chdman createcd`.
  cue,
}

/// Final outcome of converting one game.
enum ResultStatus {
  /// Converted and verified successfully.
  ok,

  /// Something went wrong; see [ConversionResult.reason].
  failed,

  /// Not converted because a .chd with the same name already existed.
  skipped,
}

/// Which step chdman is currently running.
enum ChdmanPhase { compressing, verifying }

/// A correction for a .cue sheet whose FILE line points to a .bin that does
/// not exist (for example `Game (USA).bin`) while the folder contains exactly
/// one .bin with another name (for example `Game.bin`).
class CueFix {
  const CueFix({required this.from, required this.to});

  /// File name exactly as written in the .cue FILE line.
  final String from;

  /// Name of the .bin that really exists next to the .cue (basename only).
  final String to;

  @override
  String toString() => "'$from' -> '$to'";

  @override
  bool operator ==(Object other) =>
      other is CueFix && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(from, to);
}

/// One game found while scanning a folder.
class Game {
  const Game({
    required this.path,
    required this.relativeName,
    required this.kind,
    required this.dataFiles,
    required this.sizeBytes,
    this.alreadyConverted = false,
    this.pendingCueFix,
    this.problem,
  });

  /// Absolute path of the .iso or .cue file.
  final String path;

  /// Path relative to the scanned folder, used for display.
  final String relativeName;

  final GameKind kind;

  /// Every file that makes up the game, as they exist on disk:
  /// `[iso]` for an ISO, or `[cue, bin1, bin2, ...]` for a CUE.
  /// These are the files deleted when "delete originals" is on.
  final List<String> dataFiles;

  /// Sum of the sizes of [dataFiles].
  final int sizeBytes;

  /// True when [chdPath] already existed at scan time.
  final bool alreadyConverted;

  /// Non-null when the .cue must be fixed before converting.
  final CueFix? pendingCueFix;

  /// Non-null when the game cannot be converted (for example a missing .bin
  /// that could not be fixed automatically). Human-readable, in English.
  final String? problem;

  /// The .chd is written next to the original, with the same name.
  String get chdPath => p.setExtension(path, '.chd');

  /// File name without folder and extension, e.g. `Onimusha 2`.
  String get displayName => p.basenameWithoutExtension(path);

  /// Whether the converter will actually run chdman for this game.
  bool get canConvert => problem == null && !alreadyConverted;
}

/// A progress update parsed from chdman's output.
class ChdmanProgress {
  const ChdmanProgress(this.phase, this.percent);

  final ChdmanPhase phase;

  /// From 0 to 100.
  final double percent;

  @override
  String toString() => 'ChdmanProgress(${phase.name}, $percent%)';

  @override
  bool operator ==(Object other) =>
      other is ChdmanProgress &&
      other.phase == phase &&
      other.percent == percent;

  @override
  int get hashCode => Object.hash(phase, percent);
}

/// Options that apply to every game of a conversion run.
class ConversionOptions {
  const ConversionOptions({
    required this.threads,
    this.deleteOriginals = false,
    this.supportsCreateDvd = true,
  });

  /// Value passed to chdman's `-np` (number of processors).
  final int threads;

  /// False when the installed chdman is older than MAME 0.255, which has no
  /// `createdvd` command: ISO games then fail right away with a clear reason
  /// instead of each one failing inside chdman.
  final bool supportsCreateDvd;

  /// Delete the original .iso (or .cue + .bin files) after the .chd was
  /// created AND verified successfully. Never deletes anything otherwise.
  final bool deleteOriginals;
}

/// The outcome of converting (or skipping) one game. One row of the results
/// table and one entry of the history file.
class ConversionResult {
  const ConversionResult({
    required this.gamePath,
    required this.name,
    required this.status,
    required this.originalBytes,
    required this.elapsed,
    this.chdBytes,
    this.reason,
    this.notes = const [],
  });

  /// Absolute path of the original .iso or .cue.
  final String gamePath;

  /// Display name (usually the relative name shown in the game list).
  final String name;

  final ResultStatus status;

  /// Size of the original files (ISO, or CUE + BINs).
  final int originalBytes;

  /// Size of the .chd; null when no .chd was produced.
  final int? chdBytes;

  /// Wall-clock time spent on this game (compress + verify).
  final Duration elapsed;

  /// Why it failed or was skipped. Null when [status] is [ResultStatus.ok].
  final String? reason;

  /// Extra information worth keeping, e.g.
  /// `Fixed .cue: 'Game (USA).bin' -> 'Game.bin'` or `Originals deleted`.
  final List<String> notes;

  /// Bytes saved by the conversion. Only successful conversions count.
  int get savedBytes =>
      status == ResultStatus.ok && chdBytes != null ? originalBytes - chdBytes! : 0;

  /// Saved bytes as a percentage (0-100) of [originalBytes].
  double get savedPercent =>
      originalBytes > 0 ? savedBytes * 100 / originalBytes : 0;

  Map<String, dynamic> toJson() => {
        'gamePath': gamePath,
        'name': name,
        'status': status.name,
        'originalBytes': originalBytes,
        'chdBytes': chdBytes,
        'elapsedMs': elapsed.inMilliseconds,
        'reason': reason,
        'notes': notes,
      };

  factory ConversionResult.fromJson(Map<String, dynamic> json) =>
      ConversionResult(
        gamePath: json['gamePath'] as String,
        name: json['name'] as String,
        status: ResultStatus.values.byName(json['status'] as String),
        originalBytes: json['originalBytes'] as int,
        chdBytes: json['chdBytes'] as int?,
        elapsed: Duration(milliseconds: json['elapsedMs'] as int),
        reason: json['reason'] as String?,
        notes: (json['notes'] as List<dynamic>? ?? const [])
            .cast<String>()
            .toList(),
      );
}

/// Totals for the footer of the results table and for the history.
/// Sizes only count successful conversions, so failed or skipped games do not
/// distort the savings.
class ResultTotals {
  factory ResultTotals.of(Iterable<ConversionResult> results) {
    var original = 0;
    var chd = 0;
    var elapsed = Duration.zero;
    var ok = 0;
    var failed = 0;
    var skipped = 0;
    for (final r in results) {
      elapsed += r.elapsed;
      switch (r.status) {
        case ResultStatus.ok:
          ok++;
          original += r.originalBytes;
          chd += r.chdBytes ?? 0;
        case ResultStatus.failed:
          failed++;
        case ResultStatus.skipped:
          skipped++;
      }
    }
    return ResultTotals._(original, chd, elapsed, ok, failed, skipped);
  }

  const ResultTotals._(
    this.originalBytes,
    this.chdBytes,
    this.elapsed,
    this.okCount,
    this.failedCount,
    this.skippedCount,
  );

  final int originalBytes;
  final int chdBytes;
  final Duration elapsed;
  final int okCount;
  final int failedCount;
  final int skippedCount;

  int get savedBytes => originalBytes - chdBytes;

  double get savedPercent =>
      originalBytes > 0 ? savedBytes * 100 / originalBytes : 0;
}

/// One conversion run, as saved in history.json.
class HistorySession {
  const HistorySession({
    required this.startedAt,
    required this.folder,
    required this.elapsed,
    required this.results,
  });

  final DateTime startedAt;

  /// The folder the user chose.
  final String folder;

  /// Total wall-clock time of the run.
  final Duration elapsed;

  final List<ConversionResult> results;

  ResultTotals get totals => ResultTotals.of(results);

  Map<String, dynamic> toJson() => {
        'startedAt': startedAt.toIso8601String(),
        'folder': folder,
        'elapsedMs': elapsed.inMilliseconds,
        'results': results.map((r) => r.toJson()).toList(),
      };

  factory HistorySession.fromJson(Map<String, dynamic> json) => HistorySession(
        startedAt: DateTime.parse(json['startedAt'] as String),
        folder: json['folder'] as String,
        elapsed: Duration(milliseconds: json['elapsedMs'] as int),
        results: (json['results'] as List<dynamic>)
            .map((e) => ConversionResult.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}
