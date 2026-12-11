// Tests for Converter, with a fake chdman, so no real program is run.

import 'dart:io';

import 'package:easy_chd/core/chdman.dart';
import 'package:easy_chd/core/converter.dart';
import 'package:easy_chd/core/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// A stand-in for the real chdman.
///
/// In Dart every class is also an interface: `implements Chdman` promises to
/// have the same public members as [Chdman] without inheriting any of its
/// code. The [Converter] only sees a `Chdman`, so it cannot tell the
/// difference.
class FakeChdman implements Chdman {
  FakeChdman({
    this.createExitCode = 0,
    this.verifyExitCode = 0,
    this.whileCreating,
  });

  /// Exit code reported by createDvd / createCd (0 = success).
  final int createExitCode;

  /// Exit code reported by verify (0 = success).
  final int verifyExitCode;

  /// Runs in the middle of createDvd / createCd, e.g. to press "Cancel" or
  /// to make another .chd appear.
  final Future<void> Function()? whileCreating;

  /// Every call received, in order, e.g. `['createcd', 'verify']`.
  final List<String> calls = [];

  /// The `threads` value of the last create call.
  int? lastThreads;

  /// The output (`-o`) path of the last create call.
  String? lastOutputPath;

  /// The input (`-i`) path of the last verify call.
  String? lastVerifiedPath;

  @override
  String get executable => 'fake-chdman';

  @override
  Future<ChdmanRunResult> createDvd(
    String isoPath,
    String chdPath, {
    required int threads,
    void Function(ChdmanProgress progress)? onProgress,
    CancelToken? cancel,
  }) {
    calls.add('createdvd');
    return _create(chdPath, threads, onProgress, cancel);
  }

  @override
  Future<ChdmanRunResult> createCd(
    String cuePath,
    String chdPath, {
    required int threads,
    void Function(ChdmanProgress progress)? onProgress,
    CancelToken? cancel,
  }) {
    calls.add('createcd');
    return _create(chdPath, threads, onProgress, cancel);
  }

  @override
  Future<ChdmanRunResult> verify(
    String chdPath, {
    void Function(ChdmanProgress progress)? onProgress,
    CancelToken? cancel,
  }) async {
    calls.add('verify');
    lastVerifiedPath = chdPath;
    onProgress?.call(const ChdmanProgress(ChdmanPhase.verifying, 100));
    return ChdmanRunResult(
      exitCode: verifyExitCode,
      errorMessage: verifyExitCode == 0 ? null : 'Error: fake verify failure',
    );
  }

  /// Behaves like the real chdman: refuses to write over an existing file,
  /// and writes a small fake .chd BEFORE deciding the outcome (the real one
  /// leaves a partial file behind when it fails halfway). This lets the tests
  /// check that the converter cleans it up.
  Future<ChdmanRunResult> _create(
    String chdPath,
    int threads,
    void Function(ChdmanProgress progress)? onProgress,
    CancelToken? cancel,
  ) async {
    lastThreads = threads;
    lastOutputPath = chdPath;
    if (await File(chdPath).exists()) {
      return const ChdmanRunResult(
        exitCode: 1,
        errorMessage: 'Error: file already exists',
      );
    }

    await File(chdPath).writeAsString('fake chd data');
    onProgress?.call(const ChdmanProgress(ChdmanPhase.compressing, 50));
    final hook = whileCreating;
    if (hook != null) await hook();

    final cancelled = cancel != null && cancel.isCancelled;
    final failed = cancelled || createExitCode != 0;
    return ChdmanRunResult(
      exitCode: cancelled ? 1 : createExitCode,
      errorMessage: failed ? 'Error: fake create failure' : null,
      cancelled: cancelled,
    );
  }
}

/// Creates a temporary folder whose name has spaces, accents and an
/// apostrophe, like many real game folders. It is deleted after the test.
Future<Directory> createTempFolder() async {
  final folder = await Directory.systemTemp.createTemp("Easy CHD ação l'été ");
  addTearDown(() => folder.delete(recursive: true));
  return folder;
}

/// Creates a fake .iso in [folder] and returns its [Game].
Future<Game> createIsoGame(
  Directory folder, {
  bool alreadyConverted = false,
  String? problem,
}) async {
  final iso = File(p.join(folder.path, "Jogo d'Ação (Europe).iso"));
  await iso.writeAsString('fake iso data');
  return Game(
    path: iso.path,
    relativeName: p.basename(iso.path),
    kind: GameKind.iso,
    dataFiles: [iso.path],
    sizeBytes: await iso.length(),
    alreadyConverted: alreadyConverted,
    problem: problem,
  );
}

/// Creates a fake .cue with two .bin tracks in [folder] and returns its
/// [Game].
Future<Game> createCueGame(Directory folder) async {
  final cue = File(p.join(folder.path, "Café d'Or.cue"));
  final bin1 = File(p.join(folder.path, "Café d'Or (Track 1).bin"));
  final bin2 = File(p.join(folder.path, "Café d'Or (Track 2).bin"));
  await bin1.writeAsString('track 1 data');
  await bin2.writeAsString('track 2 data');
  await cue.writeAsString(
    'FILE "${p.basename(bin1.path)}" BINARY\n'
    '  TRACK 01 MODE2/2352\n'
    '    INDEX 01 00:00:00\n'
    'FILE "${p.basename(bin2.path)}" BINARY\n'
    '  TRACK 02 AUDIO\n'
    '    INDEX 01 00:00:00\n',
  );

  final dataFiles = [cue.path, bin1.path, bin2.path];
  var sizeBytes = 0;
  for (final path in dataFiles) {
    sizeBytes += await File(path).length();
  }
  return Game(
    path: cue.path,
    relativeName: p.basename(cue.path),
    kind: GameKind.cue,
    dataFiles: dataFiles,
    sizeBytes: sizeBytes,
  );
}

/// The fix found by the scan in the single-track tests below.
const scannedFix = CueFix(from: "Jogo d'Ação (USA).bin", to: "Jogo d'Ação.bin");

/// Creates "Jogo d'Ação.bin" and a .cue whose only FILE line names
/// [fileInCue], and returns its [Game] as the scan saw it, with
/// [pendingCueFix].
Future<Game> createSingleTrackCueGame(
  Directory folder, {
  required String fileInCue,
  CueFix? pendingCueFix,
}) async {
  final bin = File(p.join(folder.path, "Jogo d'Ação.bin"));
  final cue = File(p.join(folder.path, "Jogo d'Ação.cue"));
  await bin.writeAsString('track data');
  await cue.writeAsString(
    'FILE "$fileInCue" BINARY\n'
    '  TRACK 01 MODE2/2352\n'
    '    INDEX 01 00:00:00\n',
  );
  return Game(
    path: cue.path,
    relativeName: p.basename(cue.path),
    kind: GameKind.cue,
    dataFiles: [cue.path, bin.path],
    sizeBytes: await cue.length() + await bin.length(),
    pendingCueFix: pendingCueFix,
  );
}

/// The temporary file the converter makes chdman write to, until the .chd
/// has been verified.
String tempPathOf(Game game) => '${game.chdPath}.easychd-part';

/// Shorthand used by the expectations below.
Future<bool> exists(String path) => File(path).exists();

void main() {
  group('Converter', () {
    test('ISO: createdvd and verify use the temporary file, which then '
        'becomes the .chd; the original is kept', () async {
      final folder = await createTempFolder();
      final game = await createIsoGame(folder);
      var chdExistedWhileCreating = true;
      final chdman = FakeChdman(
        whileCreating: () async {
          chdExistedWhileCreating = await exists(game.chdPath);
        },
      );
      final progress = <ChdmanProgress>[];

      final result = await Converter(chdman).convert(
        game,
        const ConversionOptions(threads: 3),
        onProgress: progress.add,
      );

      expect(result.status, ResultStatus.ok);
      expect(result.reason, isNull);
      expect(result.name, game.relativeName);
      expect(result.gamePath, game.path);
      expect(result.originalBytes, game.sizeBytes);
      expect(result.chdBytes, await File(game.chdPath).length());
      expect(chdman.calls, ['createdvd', 'verify']);
      expect(chdman.lastOutputPath, tempPathOf(game));
      expect(chdman.lastVerifiedPath, tempPathOf(game));
      expect(chdman.lastThreads, 3);
      expect(progress, isNotEmpty);
      // The final name only exists once the .chd was verified.
      expect(chdExistedWhileCreating, isFalse);
      expect(await File(game.chdPath).readAsString(), 'fake chd data');
      expect(await exists(tempPathOf(game)), isFalse);
      expect(await exists(game.path), isTrue);
    });

    test('verify fails: no .chd and no temporary file left, original kept',
        () async {
      final folder = await createTempFolder();
      final game = await createIsoGame(folder);
      final chdman = FakeChdman(verifyExitCode: 1);

      // deleteOriginals is on: the original must survive anyway.
      final result = await Converter(chdman).convert(
        game,
        const ConversionOptions(threads: 2, deleteOriginals: true),
      );

      expect(result.status, ResultStatus.failed);
      expect(result.reason, 'Verify failed: Error: fake verify failure');
      expect(result.chdBytes, isNull);
      expect(chdman.calls, ['createdvd', 'verify']);
      expect(await exists(game.chdPath), isFalse);
      expect(await exists(tempPathOf(game)), isFalse);
      expect(await File(game.path).readAsString(), 'fake iso data');
    });

    test('create fails: nothing left behind and verify is not run', () async {
      final folder = await createTempFolder();
      final game = await createIsoGame(folder);
      final chdman = FakeChdman(createExitCode: 1);

      final result = await Converter(chdman).convert(
        game,
        const ConversionOptions(threads: 2, deleteOriginals: true),
      );

      expect(result.status, ResultStatus.failed);
      expect(result.reason, 'chdman failed: Error: fake create failure');
      expect(chdman.calls, ['createdvd']);
      expect(await exists(game.chdPath), isFalse);
      expect(await exists(tempPathOf(game)), isFalse);
      expect(await exists(game.path), isTrue);
    });

    test('a leftover temporary file from a crashed run is removed first',
        () async {
      final folder = await createTempFolder();
      final game = await createIsoGame(folder);
      await File(tempPathOf(game)).writeAsString('half-written by a crash');
      final chdman = FakeChdman();

      final result = await Converter(chdman).convert(
        game,
        const ConversionOptions(threads: 2),
      );

      // The fake chdman refuses to write over an existing file, so this only
      // succeeds when the leftover was deleted before createdvd.
      expect(result.status, ResultStatus.ok);
      expect(chdman.calls, ['createdvd', 'verify']);
      expect(await File(game.chdPath).readAsString(), 'fake chd data');
      expect(await exists(tempPathOf(game)), isFalse);
    });

    test('a leftover that cannot be removed: failed, chdman never called',
        () async {
      final folder = await createTempFolder();
      final game = await createIsoGame(folder);
      // A folder cannot be deleted as a file on any OS.
      await Directory(tempPathOf(game)).create();
      final chdman = FakeChdman();

      final result = await Converter(chdman).convert(
        game,
        const ConversionOptions(threads: 2),
      );

      expect(result.status, ResultStatus.failed);
      expect(
        result.reason,
        startsWith('Could not remove a leftover temporary file: '),
      );
      expect(chdman.calls, isEmpty);
      expect(await exists(game.chdPath), isFalse);
      expect(await exists(game.path), isTrue);
    });

    test('a .chd that appears during the conversion is kept: failed',
        () async {
      final folder = await createTempFolder();
      final game = await createIsoGame(folder);
      final chdman = FakeChdman(
        whileCreating: () async {
          await File(game.chdPath).writeAsString('made by someone else');
        },
      );

      final result = await Converter(chdman).convert(
        game,
        const ConversionOptions(threads: 2, deleteOriginals: true),
      );

      expect(result.status, ResultStatus.failed);
      expect(
        result.reason,
        'A .chd with this name appeared during the conversion; '
        'the existing file was kept',
      );
      expect(result.chdBytes, isNull);
      expect(chdman.calls, ['createdvd', 'verify']);
      expect(await File(game.chdPath).readAsString(), 'made by someone else');
      expect(await exists(tempPathOf(game)), isFalse);
      expect(await File(game.path).readAsString(), 'fake iso data');
    });

    test('ISO with a chdman older than 0.255: failed, chdman never called',
        () async {
      final folder = await createTempFolder();
      final game = await createIsoGame(folder);
      final chdman = FakeChdman();

      final result = await Converter(chdman).convert(
        game,
        const ConversionOptions(
          threads: 2,
          deleteOriginals: true,
          supportsCreateDvd: false,
        ),
      );

      expect(result.status, ResultStatus.failed);
      expect(
        result.reason,
        'This chdman is too old for ISO/DVD images: createdvd needs '
        'MAME 0.255 or newer.',
      );
      expect(chdman.calls, isEmpty);
      expect(await exists(game.chdPath), isFalse);
      expect(await exists(tempPathOf(game)), isFalse);
      expect(await exists(game.path), isTrue);
    });

    test('CUE with a chdman older than 0.255: still converted', () async {
      final folder = await createTempFolder();
      final game = await createCueGame(folder);
      final chdman = FakeChdman();

      final result = await Converter(chdman).convert(
        game,
        const ConversionOptions(threads: 2, supportsCreateDvd: false),
      );

      expect(result.status, ResultStatus.ok);
      expect(chdman.calls, ['createcd', 'verify']);
      expect(await exists(game.chdPath), isTrue);
    });

    test('CUE + deleteOriginals: the .cue and every .bin are deleted',
        () async {
      final folder = await createTempFolder();
      final game = await createCueGame(folder);
      final chdman = FakeChdman();

      final result = await Converter(chdman).convert(
        game,
        const ConversionOptions(threads: 4, deleteOriginals: true),
      );

      expect(result.status, ResultStatus.ok);
      expect(result.notes, contains('Originals deleted'));
      expect(chdman.calls, ['createcd', 'verify']);
      expect(chdman.lastOutputPath, tempPathOf(game));
      expect(chdman.lastThreads, 4);
      expect(await exists(game.chdPath), isTrue);
      expect(game.dataFiles, hasLength(3));
      for (final path in game.dataFiles) {
        expect(await exists(path), isFalse, reason: path);
      }
    });

    test('deleteOriginals only deletes the files the .cue lists now',
        () async {
      final folder = await createTempFolder();
      final scanned = await createCueGame(folder);
      // The scan also listed Other.bin, but the .cue no longer mentions it.
      final other = File(p.join(folder.path, 'Other.bin'));
      await other.writeAsString('not part of this game any more');
      final game = Game(
        path: scanned.path,
        relativeName: scanned.relativeName,
        kind: scanned.kind,
        dataFiles: [...scanned.dataFiles, other.path],
        sizeBytes: scanned.sizeBytes,
      );

      final result = await Converter(FakeChdman()).convert(
        game,
        const ConversionOptions(threads: 2, deleteOriginals: true),
      );

      expect(result.status, ResultStatus.ok);
      expect(result.notes, contains('Originals deleted'));
      for (final path in scanned.dataFiles) {
        expect(await exists(path), isFalse, reason: path);
      }
      expect(await exists(other.path), isTrue);
    });

    test('CUE without deleteOriginals: every original is kept', () async {
      final folder = await createTempFolder();
      final game = await createCueGame(folder);

      final result = await Converter(FakeChdman()).convert(
        game,
        const ConversionOptions(threads: 4),
      );

      expect(result.status, ResultStatus.ok);
      expect(result.notes, isNot(contains('Originals deleted')));
      expect(await exists(game.chdPath), isTrue);
      for (final path in game.dataFiles) {
        expect(await exists(path), isTrue, reason: path);
      }
    });

    test('already converted: skipped, chdman never called', () async {
      final folder = await createTempFolder();
      final game = await createIsoGame(folder, alreadyConverted: true);
      await File(game.chdPath).writeAsString('existing chd');
      final chdman = FakeChdman();

      final result = await Converter(chdman).convert(
        game,
        const ConversionOptions(threads: 2, deleteOriginals: true),
      );

      expect(result.status, ResultStatus.skipped);
      expect(result.reason, 'A .chd with this name already exists');
      expect(chdman.calls, isEmpty);
      expect(await File(game.chdPath).readAsString(), 'existing chd');
      expect(await exists(game.path), isTrue);
    });

    test('a .chd that appeared after the scan is never overwritten', () async {
      final folder = await createTempFolder();
      final game = await createIsoGame(folder); // alreadyConverted: false
      await File(game.chdPath).writeAsString('existing chd');
      final chdman = FakeChdman();

      final result = await Converter(chdman).convert(
        game,
        const ConversionOptions(threads: 2),
      );

      expect(result.status, ResultStatus.skipped);
      expect(chdman.calls, isEmpty);
      expect(await File(game.chdPath).readAsString(), 'existing chd');
    });

    test('pendingCueFix: the .cue is rewritten and a note is added', () async {
      final folder = await createTempFolder();
      final game = await createSingleTrackCueGame(
        folder,
        fileInCue: scannedFix.from,
        pendingCueFix: scannedFix,
      );

      final result = await Converter(FakeChdman()).convert(
        game,
        const ConversionOptions(threads: 2),
      );

      expect(result.status, ResultStatus.ok);
      expect(
        result.notes,
        contains("Fixed .cue: 'Jogo d'Ação (USA).bin' -> 'Jogo d'Ação.bin'"),
      );
      final cueText = await File(game.path).readAsString();
      expect(cueText, contains('FILE "${scannedFix.to}" BINARY'));
      expect(cueText, isNot(contains(scannedFix.from)));
    });

    test('pendingCueFix no longer needed: the .cue is not rewritten',
        () async {
      final folder = await createTempFolder();
      // Fixed by hand (or by another run) after the scan.
      final game = await createSingleTrackCueGame(
        folder,
        fileInCue: scannedFix.to,
        pendingCueFix: scannedFix,
      );
      final cueBefore = await File(game.path).readAsString();
      final chdman = FakeChdman();

      final result = await Converter(chdman).convert(
        game,
        const ConversionOptions(threads: 2),
      );

      expect(result.status, ResultStatus.ok);
      expect(result.notes, isNot(contains(startsWith('Fixed .cue'))));
      expect(chdman.calls, ['createcd', 'verify']);
      expect(await File(game.path).readAsString(), cueBefore);
    });

    test('a .cue that now needs another fix: failed, nothing changed',
        () async {
      final folder = await createTempFolder();
      // Edited after the scan: now it names yet another missing file.
      final game = await createSingleTrackCueGame(
        folder,
        fileInCue: "Jogo d'Ação (Europe).bin",
        pendingCueFix: scannedFix,
      );
      final cueBefore = await File(game.path).readAsString();
      final chdman = FakeChdman();

      final result = await Converter(chdman).convert(
        game,
        const ConversionOptions(threads: 2),
      );

      expect(result.status, ResultStatus.failed);
      expect(
        result.reason,
        'The .cue changed since the scan; scan the folder again',
      );
      expect(chdman.calls, isEmpty);
      expect(await File(game.path).readAsString(), cueBefore);
    });

    test('a track deleted after the scan: failed, chdman never called',
        () async {
      final folder = await createTempFolder();
      final game = await createCueGame(folder);
      await File(game.dataFiles.last).delete();
      final chdman = FakeChdman();

      final result = await Converter(chdman).convert(
        game,
        const ConversionOptions(threads: 2, deleteOriginals: true),
      );

      expect(result.status, ResultStatus.failed);
      expect(
        result.reason,
        'Missing track file(s): ${p.basename(game.dataFiles.last)}',
      );
      expect(chdman.calls, isEmpty);
      expect(await exists(game.path), isTrue);
    });

    test('a game with a problem fails without calling chdman', () async {
      final folder = await createTempFolder();
      final game = await createIsoGame(
        folder,
        problem: 'Missing file: Track 2.bin',
      );
      final chdman = FakeChdman();

      final result = await Converter(chdman).convert(
        game,
        const ConversionOptions(threads: 2),
      );

      expect(result.status, ResultStatus.failed);
      expect(result.reason, 'Missing file: Track 2.bin');
      expect(chdman.calls, isEmpty);
      expect(await exists(game.chdPath), isFalse);
    });

    test('cancel during create: failed "Cancelled", nothing left behind',
        () async {
      final folder = await createTempFolder();
      final game = await createIsoGame(folder);
      final token = CancelToken();
      final chdman = FakeChdman(
        whileCreating: () async {
          token.cancel();
        },
      );

      final result = await Converter(chdman).convert(
        game,
        const ConversionOptions(threads: 2, deleteOriginals: true),
        cancel: token,
      );

      expect(result.status, ResultStatus.failed);
      expect(result.reason, 'Cancelled');
      expect(chdman.calls, ['createdvd']);
      expect(await exists(game.chdPath), isFalse);
      expect(await exists(tempPathOf(game)), isFalse);
      expect(await exists(game.path), isTrue);
    });
  });
}
