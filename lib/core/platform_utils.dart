// EVERYTHING that differs between Windows and Linux lives in this file.
// No other file in the project should check Platform.isWindows / isLinux.
//
// Windows and Linux are the supported systems, but the tests may also run on
// macOS, so every function here has a generic fallback and never throws just
// because the OS is a different one.

import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:path/path.dart' as p;

/// `chdman.exe` on Windows, `chdman` on Linux.
String get chdmanExecutableName =>
    Platform.isWindows ? 'chdman.exe' : 'chdman';

/// One or two sentences telling the user how to get chdman on this OS.
/// Shown in the "chdman not found" banner.
String get chdmanInstallHint {
  const locateManually = 'You can also choose the chdman file by hand with '
      'the button next to this message.';
  if (Platform.isWindows) {
    return 'Download the official MAME Windows build from mamedev.org and '
        'copy chdman.exe next to easy_chd.exe (or add its folder to PATH). '
        '$locateManually';
  }
  if (Platform.isLinux) {
    // Ubuntu 22.04 (and Zorin OS 17 / Mint 21) ships chdman 0.242, which has
    // no createdvd (ISO support needs 0.255+). The MAME PPA has current
    // versions for Ubuntu-based distros.
    return "Install it with 'sudo apt install mame-tools' (Ubuntu 24.04+, "
        'Debian 13+). ISO images need chdman 0.255 or newer: on Ubuntu 22.04 '
        "based distros, add the MAME PPA first ('sudo add-apt-repository "
        "ppa:c.falco/mame'). $locateManually";
  }
  return 'Install the chdman tool that comes with MAME and make sure it is on '
      'your PATH. $locateManually';
}

/// Looks for chdman, in this order:
/// 1. [savedPath], if it points to an existing file;
/// 2. next to the app's own executable (`Platform.resolvedExecutable`);
/// 3. every folder of the PATH environment variable.
/// Returns the absolute path, or null when chdman was not found.
Future<String?> findChdman({String? savedPath}) async {
  if (savedPath != null && savedPath.isNotEmpty && await _isFile(savedPath)) {
    return p.absolute(savedPath);
  }

  final candidates = [
    p.join(p.dirname(Platform.resolvedExecutable), chdmanExecutableName),
    for (final folder in _pathFolders()) p.join(folder, chdmanExecutableName),
  ];
  for (final candidate in candidates) {
    if (await _isFile(candidate)) return p.absolute(candidate);
  }
  return null;
}

/// Starts [executable] with [args] at LOW priority so the computer (and this
/// app's UI) stays responsive while chdman uses every CPU core.
///
/// - Windows: starts the process, then lowers it to BELOW_NORMAL with
///   `SetPriorityClass` (kernel32.dll via dart:ffi). If that fails it is
///   only logged.
/// - Linux: starts it through `nice -n 10`. `nice` replaces itself with
///   chdman (exec), so the returned process IS chdman and can be killed.
///   Falls back to a normal start if `nice` is not available.
Future<Process> startLowPriority(String executable, List<String> args) async {
  if (Platform.isWindows) {
    // Windows has no `nice`, so the priority is lowered right after the
    // start. chdman runs at normal priority for a few milliseconds only.
    final process = await Process.start(executable, args);
    _lowerPriorityOnWindows(process.pid);
    return process;
  }
  if (Platform.isLinux) {
    try {
      return await Process.start('nice', ['-n', '10', executable, ...args]);
    } on ProcessException {
      // `nice` is missing (very unusual): run chdman at normal priority.
      return Process.start(executable, args);
    }
  }
  return Process.start(executable, args);
}

/// Opens [folder] in the system's file manager (Explorer on Windows, the
/// desktop's default file manager on Linux) and returns right away.
///
/// - Windows: `explorer.exe <folder>`. Its exit code is ignored: Explorer
///   returns 1 even when it opened the folder.
/// - Linux: `xdg-open <folder>`, which comes with every desktop.
///
/// Throws a [FileSystemException] when [folder] does not exist, or a
/// [ProcessException] when the file manager could not be started.
Future<void> openInFileManager(String folder) async {
  if (!await Directory(folder).exists()) {
    throw FileSystemException('The folder does not exist', folder);
  }
  final String program;
  if (Platform.isWindows) {
    program = 'explorer.exe';
  } else if (Platform.isMacOS) {
    program = 'open';
  } else {
    program = 'xdg-open';
  }
  // Detached: the file manager is not a child of Easy CHD, so it stays open
  // when the app closes, and nobody waits for it to exit.
  await Process.start(program, [folder], mode: ProcessStartMode.detached);
}

/// The folder where Claude Code looks for the user's own skills (one
/// subfolder per skill, each with a SKILL.md):
/// - `$CLAUDE_CONFIG_DIR/skills` when that variable is set (it moves
///   Claude Code's whole `.claude` folder);
/// - otherwise `.claude/skills` in the home folder: `%USERPROFILE%` on
///   Windows, `$HOME` elsewhere.
///
/// Returns null when there is no home folder. [environment] replaces
/// `Platform.environment` in tests.
String? claudeSkillsFolder({Map<String, String>? environment}) {
  final env = environment ?? Platform.environment;
  final configDir = env['CLAUDE_CONFIG_DIR']?.trim();
  if (configDir != null && configDir.isNotEmpty) {
    return p.join(configDir, 'skills');
  }
  final home = (Platform.isWindows ? env['USERPROFILE'] : env['HOME'])?.trim();
  if (home == null || home.isEmpty) return null;
  return p.join(home, '.claude', 'skills');
}

/// True when [path] is an existing file. Odd PATH entries (invalid
/// characters, folders without permission) simply count as "not found".
Future<bool> _isFile(String path) async {
  try {
    return await File(path).exists();
  } on FileSystemException {
    return false;
  }
}

/// The folders listed in the PATH environment variable, in order.
List<String> _pathFolders() {
  final pathVariable = Platform.environment['PATH'];
  if (pathVariable == null) return const [];

  final separator = Platform.isWindows ? ';' : ':';
  final folders = <String>[];
  for (final rawEntry in pathVariable.split(separator)) {
    // Windows users often write entries like ` "C:\Program Files\MAME" `,
    // and Windows itself accepts the spaces and the quotes.
    final entry =
        Platform.isWindows ? _withoutQuotes(rawEntry.trim()) : rawEntry;
    if (entry.isNotEmpty) folders.add(entry);
  }
  return folders;
}

/// Removes one pair of double quotes surrounding [text], if present.
String _withoutQuotes(String text) {
  if (text.length >= 2 && text.startsWith('"') && text.endsWith('"')) {
    return text.substring(1, text.length - 1);
  }
  return text;
}

// ---- Windows process priority (dart:ffi) --------------------------------------
//
// The three kernel32.dll functions below are called directly with dart:ffi.
// package:win32 (6.x) does not include SetPriorityClass at all, and binding
// these three by hand keeps the code small and free of an extra dependency.
//
// C types -> Dart FFI types: HANDLE -> IntPtr (a pointer-sized integer),
// DWORD -> Uint32, BOOL -> Int32.
//
// Dart initializes top-level variables lazily (on first use), so kernel32.dll
// is only opened when one of them is first called, which only ever happens on
// Windows. On Linux this code is compiled but never runs.

/// Access right needed to change a process's priority class.
const int _processSetInformation = 0x0200;

/// "Below normal" priority class.
const int _belowNormalPriorityClass = 0x00004000;

final ffi.DynamicLibrary _kernel32 = ffi.DynamicLibrary.open('kernel32.dll');

/// `HANDLE OpenProcess(DWORD dwDesiredAccess, BOOL bInheritHandle, DWORD dwProcessId)`
final int Function(int, int, int) _openProcess = _kernel32.lookupFunction<
    ffi.IntPtr Function(ffi.Uint32, ffi.Int32, ffi.Uint32),
    int Function(int, int, int)>('OpenProcess');

/// `BOOL SetPriorityClass(HANDLE hProcess, DWORD dwPriorityClass)`
final int Function(int, int) _setPriorityClass = _kernel32.lookupFunction<
    ffi.Int32 Function(ffi.IntPtr, ffi.Uint32),
    int Function(int, int)>('SetPriorityClass');

/// `BOOL CloseHandle(HANDLE hObject)`
final int Function(int) _closeHandle = _kernel32.lookupFunction<
    ffi.Int32 Function(ffi.IntPtr), int Function(int)>('CloseHandle');

/// Lowers the Windows process [pid] to BELOW_NORMAL priority.
///
/// Every failure is only logged: chdman then simply keeps running at normal
/// priority, which is slower for the rest of the system but still correct.
void _lowerPriorityOnWindows(int pid) {
  try {
    final handle = _openProcess(_processSetInformation, 0, pid);
    if (handle == 0) {
      debugPrint(
        'Easy CHD: OpenProcess($pid) failed; chdman keeps its normal priority.',
      );
      return;
    }
    try {
      if (_setPriorityClass(handle, _belowNormalPriorityClass) == 0) {
        debugPrint(
          'Easy CHD: SetPriorityClass failed; chdman keeps its normal priority.',
        );
      }
    } finally {
      _closeHandle(handle);
    }
  } catch (error) {
    debugPrint('Easy CHD: could not lower the priority of chdman: $error');
  }
}
