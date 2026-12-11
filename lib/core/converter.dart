// Converts ONE game: fix the .cue if needed, create the .chd, verify it, and
// optionally delete the originals. Knows nothing about the UI.

import 'dart:io';

import 'chdman.dart';
import 'cue_sheet.dart';
import 'models.dart';

class Converter {
  Converter(this.chdman);

  final Chdman chdman;

  /// Steps, in this exact order:
  /// 1. [Game.alreadyConverted] (or the .chd exists now) -> skipped.
  /// 2. [Game.problem] != null -> failed with that reason.
  /// 3. An ISO while [ConversionOptions.supportsCreateDvd] is false (chdman
  ///    older than MAME 0.255) -> failed.
  /// 4. Delete the temporary file a crashed earlier run may have left behind
  ///    (`<name>.chd.easychd-part`). If that fails -> failed.
  /// 5. CUE only: read the .cue again, since it may have changed after the
  ///    scan. A problem now, or a fix other than [Game.pendingCueFix] ->
  ///    failed. The same fix is applied and noted; no fix needed now -> go
  ///    on without fixing.
  /// 6. createdvd (ISO) / createcd (CUE), writing to the temporary file.
  /// 7. verify the temporary file.
  /// 8. Rename it to the final .chd. If a .chd with that name appeared during
  ///    the conversion, it is kept and the result is failed.
  /// 9. Only now, and only if [ConversionOptions.deleteOriginals]: delete the
  ///    .iso, or the .cue and the track files found in step 5.
  ///
  /// The final .chd only gets its name once its content was verified, and a
  /// .chd this run did not write is never touched. On any failure, cancel or
  /// unexpected error the ONLY file deleted is the temporary file (retrying a
  /// few times; Windows may still hold it).
  ///
  /// Never throws: unexpected errors become a failed result.
  Future<ConversionResult> convert(
    Game game,
    ConversionOptions options, {
    void Function(ChdmanProgress progress)? onProgress,
    CancelToken? cancel,
  }) async {
    final stopwatch = Stopwatch()..start();
    final chdPath = game.chdPath;
    final tempPath = _tempChdPath(game);
    final notes = <String>[];

    ConversionResult finish(
      ResultStatus status, {
      String? reason,
      int? chdBytes,
    }) =>
        ConversionResult(
          gamePath: game.path,
          name: game.relativeName,
          status: status,
          originalBytes: game.sizeBytes,
          chdBytes: chdBytes,
          elapsed: stopwatch.elapsed,
          reason: reason,
          notes: notes,
        );

    try {
      // 1. Never overwrite (or delete) a .chd that is already there.
      if (game.alreadyConverted || await File(chdPath).exists()) {
        return finish(
          ResultStatus.skipped,
          reason: 'A .chd with this name already exists',
        );
      }

      // 2. A problem found while scanning, e.g. a missing .bin.
      final problem = game.problem;
      if (problem != null) {
        return finish(ResultStatus.failed, reason: problem);
      }

      // 3. Old chdman versions have no createdvd at all.
      if (game.kind == GameKind.iso && !options.supportsCreateDvd) {
        return finish(
          ResultStatus.failed,
          reason: 'This chdman is too old for ISO/DVD images: createdvd '
              'needs MAME 0.255 or newer.',
        );
      }

      // 4. A temporary file with our name can only come from an earlier run
      //    that crashed, so it is ours to delete. chdman would refuse to
      //    write over it anyway.
      try {
        await _deleteWithRetry(tempPath);
      } catch (error) {
        return finish(
          ResultStatus.failed,
          reason:
              'Could not remove a leftover temporary file: ${_errorText(error)}',
        );
      }

      // 5. Check the .cue again and fix it if needed. The files it lists
      //    NOW are the originals deleted at the end.
      var originals = [game.path];
      if (game.kind == GameKind.cue) {
        final inspection = await inspectCue(game.path);
        final problemNow = inspection.problem;
        if (problemNow != null) {
          return finish(ResultStatus.failed, reason: problemNow);
        }
        final fix = inspection.fix;
        if (fix != null) {
          // Only apply exactly the fix the user saw in the scan.
          if (fix != game.pendingCueFix) {
            return finish(
              ResultStatus.failed,
              reason: 'The .cue changed since the scan; scan the folder again',
            );
          }
          try {
            await applyCueFix(game.path, fix);
          } catch (error) {
            return finish(
              ResultStatus.failed,
              reason: 'Could not fix the .cue: ${_errorText(error)}',
            );
          }
          notes.add("Fixed .cue: '${fix.from}' -> '${fix.to}'");
        }
        originals = [game.path, ...inspection.binPaths];
      }

      // 6. Compress into the temporary file.
      final created =
          await _create(game, tempPath, options, onProgress, cancel);
      if (!created.succeeded) {
        await _deleteTempFile(tempPath, notes);
        return finish(
          ResultStatus.failed,
          reason: created.cancelled
              ? 'Cancelled'
              : 'chdman failed: ${_describe(created)}',
        );
      }

      // 7. Verify. The original is still untouched at this point.
      final verified = await chdman.verify(
        tempPath,
        onProgress: onProgress,
        cancel: cancel,
      );
      if (!verified.succeeded) {
        await _deleteTempFile(tempPath, notes);
        return finish(
          ResultStatus.failed,
          reason: verified.cancelled
              ? 'Cancelled'
              : 'Verify failed: ${_describe(verified)}',
        );
      }

      // 8. Give the verified file its final name, unless something else
      //    created a .chd with that name in the meantime.
      if (await File(chdPath).exists()) {
        await _deleteTempFile(tempPath, notes);
        return finish(
          ResultStatus.failed,
          reason: 'A .chd with this name appeared during the conversion; '
              'the existing file was kept',
        );
      }
      // Measured before the rename (same file, same size), so nothing that
      // can fail is left between the rename and the success result.
      final chdBytes = await File(tempPath).length();
      try {
        await _renameWithRetry(tempPath, chdPath);
      } catch (error) {
        await _deleteTempFile(tempPath, notes);
        return finish(
          ResultStatus.failed,
          reason: 'Could not rename the temporary file to the final .chd: '
              '${_errorText(error)}',
        );
      }

      // 9. The .chd is good: the originals may go now, if the user wants.
      if (options.deleteOriginals) {
        await _deleteOriginals(originals, notes);
      }
      return finish(ResultStatus.ok, chdBytes: chdBytes);
    } catch (error) {
      // Only the temporary file is ever ours to delete.
      await _deleteTempFile(tempPath, notes);
      return finish(
        ResultStatus.failed,
        reason: 'Unexpected error: ${_errorText(error)}',
      );
    }
  }

  /// Runs `createdvd` for an ISO or `createcd` for a CUE, writing the .chd to
  /// [outputPath].
  Future<ChdmanRunResult> _create(
    Game game,
    String outputPath,
    ConversionOptions options,
    void Function(ChdmanProgress progress)? onProgress,
    CancelToken? cancel,
  ) =>
      switch (game.kind) {
        GameKind.iso => chdman.createDvd(
            game.path,
            outputPath,
            threads: options.threads,
            onProgress: onProgress,
            cancel: cancel,
          ),
        GameKind.cue => chdman.createCd(
            game.path,
            outputPath,
            threads: options.threads,
            onProgress: onProgress,
            cancel: cancel,
          ),
      };

  /// Deletes this run's unfinished or unverified temporary file. If that
  /// fails, the reason is added to [notes] so the user knows it was left
  /// behind (the next run deletes it).
  Future<void> _deleteTempFile(String tempPath, List<String> notes) async {
    try {
      await _deleteWithRetry(tempPath);
    } catch (error) {
      notes.add(
        "Could not delete the temporary file '$tempPath': ${_errorText(error)}",
      );
    }
  }

  /// Deletes every original file. A file that cannot be deleted gets a note;
  /// the conversion itself still counts as successful.
  Future<void> _deleteOriginals(List<String> paths, List<String> notes) async {
    var allDeleted = true;
    for (final path in paths) {
      try {
        await _deleteWithRetry(path);
      } catch (error) {
        allDeleted = false;
        notes.add("Could not delete '$path': ${_errorText(error)}");
      }
    }
    if (allDeleted) notes.add('Originals deleted');
  }
}

/// Where chdman writes the .chd of [game] until it has been verified:
/// next to the final .chd, e.g. `Game.chd.easychd-part`. Being in the same
/// folder makes the final rename instant, and the unusual extension keeps
/// emulators and the scanner from mistaking it for a finished .chd.
String _tempChdPath(Game game) => '${game.chdPath}.easychd-part';

/// Deletes the file at [path], trying a few times: on Windows a file can stay
/// locked for a moment after the process that wrote it has exited (or while
/// an antivirus scans it). A file that does not exist counts as deleted.
/// Throws the last error when every attempt failed.
Future<void> _deleteWithRetry(String path) async {
  const attempts = 5;
  for (var attempt = 1;; attempt++) {
    try {
      await File(path).delete();
      return;
    } on PathNotFoundException {
      return;
    } on FileSystemException {
      if (attempt >= attempts) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
  }
}

/// Renames the file at [from] to [to], trying a few times for the same reason
/// as [_deleteWithRetry]: on Windows an antivirus may still be scanning the
/// file chdman has just written. Throws the last error when every attempt
/// failed.
Future<void> _renameWithRetry(String from, String to) async {
  const attempts = 5;
  for (var attempt = 1;; attempt++) {
    try {
      await File(from).rename(to);
      return;
    } on FileSystemException {
      if (attempt >= attempts) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
  }
}

/// chdman's last message, or its exit code when it printed nothing useful.
String _describe(ChdmanRunResult result) =>
    result.errorMessage ?? 'exit code ${result.exitCode}';

/// A short, human-readable text for [error]. For file errors this is the
/// operating system's message (e.g. "Access is denied") instead of Dart's
/// long `FileSystemException: ...` text.
String _errorText(Object error) {
  if (error is FileSystemException) {
    final osMessage = error.osError?.message;
    if (osMessage != null && osMessage.isNotEmpty) return osMessage;
    if (error.message.isNotEmpty) return error.message;
  }
  return error.toString();
}
