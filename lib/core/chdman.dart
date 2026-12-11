// Runs the chdman command-line tool and reports its progress.

import 'dart:convert';
import 'dart:io';

import 'models.dart';
import 'platform_utils.dart';
import 'progress_parser.dart';

/// Lets the UI ask a running conversion to stop.
///
/// Whoever starts work registers a callback with [onCancel]; calling [cancel]
/// runs every registered callback once.
class CancelToken {
  bool _cancelled = false;
  final List<void Function()> _callbacks = [];

  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final callback in List.of(_callbacks)) {
      callback();
    }
    _callbacks.clear();
  }

  /// Registers [callback] to run when [cancel] is called. If the token is
  /// already cancelled, runs it right away. Returns a function that removes
  /// the callback (call it when the work finished normally).
  void Function() onCancel(void Function() callback) {
    if (_cancelled) {
      callback();
      return () {};
    }
    _callbacks.add(callback);
    return () => _callbacks.remove(callback);
  }
}

/// How a single chdman invocation ended.
class ChdmanRunResult {
  const ChdmanRunResult({
    required this.exitCode,
    this.errorMessage,
    this.cancelled = false,
  });

  /// Process exit code (0 = success). -1 when the process could not start.
  final int exitCode;

  /// Last meaningful line chdman printed (or the start error), for display.
  final String? errorMessage;

  /// True when the run was stopped through a [CancelToken].
  final bool cancelled;

  bool get succeeded => exitCode == 0 && !cancelled;
}

/// What `chdman`, run without arguments, says about itself. Its first line
/// looks like:
///   chdman - MAME Compressed Hunks of Data (CHD) manager 0.264 (mame0264)
class ChdmanInfo {
  const ChdmanInfo({this.version});

  /// Parses chdman's usage text. Returns null when the text does not look
  /// like chdman at all (the user picked some other program).
  static ChdmanInfo? fromOutput(String output) {
    if (!output.toLowerCase().contains('chdman')) return null;
    final match = RegExp(r'manager\s+(0\.\d+)').firstMatch(output);
    return ChdmanInfo(version: match?.group(1));
  }

  /// MAME version such as `0.264`; null when it could not be read.
  final String? version;

  /// The number after `0.` (264 for `0.264`); null when unknown.
  int? get minorVersion {
    final text = version;
    return text == null ? null : int.tryParse(text.split('.').last);
  }

  /// `createdvd` (needed for ISO/DVD images) exists since MAME 0.255.
  /// An unknown version is given the benefit of the doubt.
  bool get supportsCreateDvd {
    final minor = minorVersion;
    return minor == null || minor >= minimumMinorForCreateDvd;
  }

  static const int minimumMinorForCreateDvd = 255;
}

/// Runs [executable] once without arguments (asynchronously, with a short
/// timeout) and parses its output with [ChdmanInfo.fromOutput]. Returns null
/// when it cannot be started or does not look like chdman.
Future<ChdmanInfo?> probeChdman(String executable) async {
  try {
    // Without arguments chdman prints its usage screen and exits with a
    // non-zero code. That is expected, so the exit code is not checked.
    final result = await Process.run(executable, const [])
        .timeout(const Duration(seconds: 10));
    // The banner may be printed on either pipe, so both are searched.
    return ChdmanInfo.fromOutput('${result.stdout}\n${result.stderr}');
  } catch (_) {
    // Could not be started (ProcessException), did not finish in time
    // (TimeoutException) or failed in another way: either way it is not a
    // chdman we can use.
    return null;
  }
}

/// Thin wrapper around the chdman executable.
///
/// Every run uses `startLowPriority` (platform_utils.dart), reads stdout AND
/// stderr (both must be drained or the process can block), and feeds each
/// pipe's text to its own `ProgressParser`.
class Chdman {
  Chdman(this.executable);

  /// Absolute path of chdman / chdman.exe.
  final String executable;

  /// `chdman createdvd -hs 2048 -i <iso> -o <chd> -np <threads>`
  /// (`-hs 2048` is the hunk size recommended by PCSX2).
  Future<ChdmanRunResult> createDvd(
    String isoPath,
    String chdPath, {
    required int threads,
    void Function(ChdmanProgress progress)? onProgress,
    CancelToken? cancel,
  }) =>
      _run(
        [
          'createdvd',
          '-hs',
          '2048',
          '-i',
          isoPath,
          '-o',
          chdPath,
          '-np',
          '$threads',
        ],
        onProgress: onProgress,
        cancel: cancel,
      );

  /// `chdman createcd -i <cue> -o <chd> -np <threads>`
  Future<ChdmanRunResult> createCd(
    String cuePath,
    String chdPath, {
    required int threads,
    void Function(ChdmanProgress progress)? onProgress,
    CancelToken? cancel,
  }) =>
      _run(
        ['createcd', '-i', cuePath, '-o', chdPath, '-np', '$threads'],
        onProgress: onProgress,
        cancel: cancel,
      );

  /// `chdman verify -i <chd>`
  Future<ChdmanRunResult> verify(
    String chdPath, {
    void Function(ChdmanProgress progress)? onProgress,
    CancelToken? cancel,
  }) =>
      _run(
        ['verify', '-i', chdPath],
        onProgress: onProgress,
        cancel: cancel,
      );

  /// Runs `chdman <args>` and waits until it has completely finished.
  ///
  /// Every path is its own item of [args] and no shell is involved, so names
  /// with spaces, accents or apostrophes need no quoting at all.
  Future<ChdmanRunResult> _run(
    List<String> args, {
    void Function(ChdmanProgress progress)? onProgress,
    CancelToken? cancel,
  }) async {
    // The user already pressed Cancel: do not even start chdman.
    if (cancel != null && cancel.isCancelled) {
      return const ChdmanRunResult(
        exitCode: -1,
        errorMessage: 'Cancelled',
        cancelled: true,
      );
    }

    final Process process;
    try {
      process = await startLowPriority(executable, args);
    } on ProcessException catch (error) {
      return ChdmanRunResult(
        exitCode: -1,
        errorMessage: 'Could not start chdman: ${error.message}',
      );
    }

    // One parser per pipe. Progress may come from either, but the error
    // message must come from stderr: when stdout is a pipe it is only flushed
    // when chdman exits, so its header lines ("Output CHD: ...") can arrive
    // AFTER the "Error: ..." line and would hide it.
    final stdoutParser = ProgressParser();
    final stderrParser = ProgressParser();

    // Reads one pipe until it closes, passing the text to [parser].
    Future<void> readAll(Stream<List<int>> bytes, ProgressParser parser) async {
      // allowMalformed: a file name in an unexpected encoding must not crash
      // the reading; it just shows up with replacement characters.
      final text = const Utf8Decoder(allowMalformed: true).bind(bytes);
      await for (final chunk in text) {
        final progress = parser.feed(chunk);
        if (progress != null) onProgress?.call(progress);
      }
    }

    // Start reading both pipes right away. If one of them is not read and
    // its buffer fills up, chdman blocks forever waiting to write.
    final stdoutDone = readAll(process.stdout, stdoutParser);
    final stderrDone = readAll(process.stderr, stderrParser);

    final removeCancelCallback = cancel?.onCancel(() {
      process.kill();
    });
    try {
      try {
        // Wait until both pipes are fully read, so the last lines (usually
        // the error message) are not lost.
        await Future.wait([stdoutDone, stderrDone], eagerError: true);
      } catch (_) {
        // Reading failed (for example onProgress threw). Stop chdman, since
        // nobody reads its output anymore, then report the error.
        process.kill();
        // Wait until chdman has really exited (at most 10 seconds), so the
        // caller never deletes a file that chdman is still writing.
        await process.exitCode.timeout(
          const Duration(seconds: 10),
          onTimeout: () => -1,
        );
        rethrow;
      }
      final exitCode = await process.exitCode;
      return ChdmanRunResult(
        exitCode: exitCode,
        errorMessage: exitCode == 0
            ? null
            : stderrParser.lastLine ?? stdoutParser.lastLine,
        cancelled: cancel != null && cancel.isCancelled,
      );
    } finally {
      removeCancelCallback?.call();
    }
  }
}
