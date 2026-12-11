// Small JSON files in the app's support folder:
// - settings.json: the chdman path the user picked by hand, and the port
//   and token of the agent (MCP) server;
// - history.json: every conversion run, newest last.
//
// These files hold the user's data, so they must never be lost by accident:
// - a missing file just means "nothing saved yet";
// - a file that exists but cannot be read right now (locked by an antivirus
//   or a backup tool, no permission, ...) is never written over;
// - a damaged file is renamed to `<name>.corrupt-<yyyyMMdd-HHmmss>` and kept
//   before a new one is written;
// - writes run one after the other, never at the same time.

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'models.dart';

class AppStorage {
  /// Uses [directory] for both files. Tests pass a temporary folder.
  AppStorage(this.directory);

  /// Opens the storage in `getApplicationSupportDirectory()` (package
  /// path_provider), creating the folder if needed.
  static Future<AppStorage> open() async {
    final directory = await getApplicationSupportDirectory();
    await directory.create(recursive: true);
    return AppStorage(directory);
  }

  final Directory directory;

  static const _settingsFileName = 'settings.json';
  static const _historyFileName = 'history.json';

  /// Indented JSON, so people can open and read the files themselves.
  static const _encoder = JsonEncoder.withIndent('  ');

  /// The most recent write started by this object. Each new write waits for
  /// it first (see [_serialized]). Starts as an already finished future, so
  /// the first write runs right away.
  Future<void> _lastWrite = Future<void>.value();

  // ---- Settings ---------------------------------------------------------------

  /// Null when nothing was saved yet, or settings.json cannot be read or is
  /// damaged. Never throws.
  Future<String?> loadChdmanPath() async {
    final settings = await _tryReadJson(_settingsFileName);
    if (settings is! Map<String, dynamic>) return null;
    final path = settings['chdmanPath'];
    return path is String && path.isNotEmpty ? path : null;
  }

  /// Saves [path] in settings.json, keeping every other setting.
  ///
  /// A damaged settings.json is first renamed to `settings.json.corrupt-...`.
  /// Throws a [FileSystemException] when settings.json exists but cannot be
  /// read (see [_readBytes]); the file is then left untouched.
  Future<void> saveChdmanPath(String path) {
    return _serialized(() async {
      // Start from the current settings so keys this version of the app does
      // not know about (written by a newer version, say) are kept.
      final settings = await _readSettingsForWriting();
      settings['chdmanPath'] = path;
      await _writeAtomically(_settingsFileName, _encoder.convert(settings));
    });
  }

  /// The settings of the agent server (see lib/agent/agent_server.dart):
  /// `mcpPort`, the port it listens on, and `mcpToken`, the secret agents
  /// must send. Each is null when not saved yet (or not valid), or when
  /// settings.json cannot be read or is damaged. Never throws.
  Future<({int? port, String? token})> loadAgentSettings() async {
    final settings = await _tryReadJson(_settingsFileName);
    if (settings is! Map<String, dynamic>) return (port: null, token: null);
    final port = settings['mcpPort'];
    final token = settings['mcpToken'];
    return (
      port: port is int && port > 0 && port <= 65535 ? port : null,
      token: token is String && token.isNotEmpty ? token : null,
    );
  }

  /// Saves [token] as `mcpToken` in settings.json, keeping every other
  /// setting. Throws like [saveChdmanPath].
  Future<void> saveAgentToken(String token) {
    return _serialized(() async {
      final settings = await _readSettingsForWriting();
      settings['mcpToken'] = token;
      await _writeAtomically(_settingsFileName, _encoder.convert(settings));
    });
  }

  // ---- History ----------------------------------------------------------------

  /// Every saved session, oldest first.
  ///
  /// Never throws (a history problem must not crash the app): returns an
  /// empty list when there is no history yet, or history.json cannot be read
  /// or is damaged. Damaged sessions inside a good file are skipped; the
  /// others are still returned.
  Future<List<HistorySession>> loadHistory() async {
    final decoded = await _tryReadJson(_historyFileName);
    if (decoded is! List) return [];

    final sessions = <HistorySession>[];
    for (final entry in decoded) {
      // A damaged entry is skipped; the other sessions are still shown.
      try {
        sessions.add(HistorySession.fromJson(entry as Map<String, dynamic>));
      } catch (_) {
        continue;
      }
    }
    return sessions;
  }

  /// Adds [session] at the end of history.json.
  ///
  /// - A damaged history.json is first renamed to `history.json.corrupt-...`
  ///   (kept for the user), then a new history is started.
  /// - Sessions this version cannot read are written back unchanged.
  /// - Throws a [FileSystemException] when history.json exists but cannot be
  ///   read (see [_readBytes]). Writing would then replace a history we never
  ///   saw, so the file is left untouched and only this session is lost (the
  ///   caller logs the error).
  Future<void> appendSession(HistorySession session) {
    return _serialized(() async {
      final entries = await _readHistoryForWriting();
      entries.add(session.toJson());
      await _writeAtomically(_historyFileName, _encoder.convert(entries));
    });
  }

  // ---- Reading ----------------------------------------------------------------

  /// The settings as a map ready to be changed and written back. Empty when
  /// settings.json does not exist yet, or was damaged (and has just been
  /// backed up by [_backUpDamagedFile]).
  Future<Map<String, dynamic>> _readSettingsForWriting() async {
    final bytes = await _readBytes(_settingsFileName);
    if (bytes == null) return <String, dynamic>{}; // Nothing saved yet.

    final decoded = _decodeJson(bytes);
    if (decoded is Map<String, dynamic>) {
      return Map<String, dynamic>.of(decoded);
    }

    // Not valid JSON, or not a JSON object.
    await _backUpDamagedFile(_settingsFileName);
    return <String, dynamic>{};
  }

  /// The entries of history.json exactly as stored (raw JSON), ready to be
  /// added to and written back. Empty when there is no history yet, or the
  /// file was damaged (and has just been backed up by [_backUpDamagedFile]).
  ///
  /// The entries are not turned into [HistorySession]s here, so the ones this
  /// version cannot read (damaged, or written by a newer version) are written
  /// back unchanged instead of being dropped.
  Future<List<Object?>> _readHistoryForWriting() async {
    final bytes = await _readBytes(_historyFileName);
    if (bytes == null) return <Object?>[]; // No history yet.

    final decoded = _decodeJson(bytes);
    if (decoded is List) return List<Object?>.of(decoded);

    // Not valid JSON, or not a list of sessions.
    await _backUpDamagedFile(_historyFileName);
    return <Object?>[];
  }

  /// The decoded JSON of [fileName], or null when the file is missing, cannot
  /// be read or is not valid JSON. Never throws: only for loading, never
  /// before writing.
  Future<Object?> _tryReadJson(String fileName) async {
    try {
      final bytes = await _readBytes(fileName);
      return bytes == null ? null : _decodeJson(bytes);
    } on FileSystemException {
      return null;
    }
  }

  /// The bytes of [fileName], or null when the file does not exist (nothing
  /// was saved yet).
  ///
  /// Any other problem throws a [FileSystemException]: the file is there but
  /// cannot be read right now (locked by an antivirus or a backup tool, no
  /// permission, ...). It may hold good data, so it must not be treated as
  /// missing and written over.
  Future<List<int>?> _readBytes(String fileName) async {
    try {
      return await _file(fileName).readAsBytes();
    } on PathNotFoundException {
      return null;
    }
  }

  /// Decodes [bytes] as UTF-8 JSON. Null when they are not valid UTF-8 or
  /// not valid JSON (a file cut short, edited by hand, ...).
  ///
  /// The file is read as bytes rather than with `readAsString` so that a bad
  /// character counts as a damaged file here (a [FormatException]) and not
  /// as a file that cannot be read (a [FileSystemException]).
  static Object? _decodeJson(List<int> bytes) {
    try {
      return jsonDecode(utf8.decode(bytes));
    } on FormatException {
      return null;
    }
  }

  // ---- Writing ----------------------------------------------------------------

  /// Runs [write] once every write started before it has finished.
  ///
  /// Each write reads a file, changes it and writes it back. If two ran at
  /// the same time, both would read the same old file and the second would
  /// undo the first one's change (and both would use the same `.tmp` file).
  Future<void> _serialized(Future<void> Function() write) {
    final current = _runAfter(_lastWrite, write);
    _lastWrite = current;
    return current;
  }

  /// Waits for [previous] to finish, then runs [write].
  static Future<void> _runAfter(
    Future<void> previous,
    Future<void> Function() write,
  ) async {
    try {
      await previous;
    } catch (_) {
      // Whoever started the previous write already receives its error; it
      // must not stop this write from running.
    }
    await write();
  }

  /// Renames the damaged file [fileName] to
  /// `<fileName>.corrupt-<yyyyMMdd-HHmmss>` (for example
  /// `history.json.corrupt-20261210-203015`), so the user keeps it (it may
  /// be fixable by hand) and a new file can take its place.
  ///
  /// If the rename fails this throws, so nothing is written over the
  /// damaged file.
  Future<void> _backUpDamagedFile(String fileName) async {
    final backupName = '$fileName.corrupt-${_timestamp(DateTime.now())}';
    await _file(fileName).rename(_file(backupName).path);
  }

  /// [time] as `yyyyMMdd-HHmmss`, for example `20261210-203015`.
  static String _timestamp(DateTime time) {
    String twoDigits(int number) => number.toString().padLeft(2, '0');
    return '${time.year}${twoDigits(time.month)}${twoDigits(time.day)}-'
        '${twoDigits(time.hour)}${twoDigits(time.minute)}'
        '${twoDigits(time.second)}';
  }

  /// Writes [text] to `<fileName>.tmp`, then renames it over [fileName].
  /// A rename replaces the old file in one step, so a crash or a power cut
  /// leaves either the old file or the new one, never half of one. This also
  /// works on Windows: there Dart's rename replaces an existing file too.
  Future<void> _writeAtomically(String fileName, String text) async {
    await directory.create(recursive: true);
    final temp = _file('$fileName.tmp');
    await temp.writeAsString(text, flush: true);
    await temp.rename(_file(fileName).path);
  }

  /// The file called [fileName] inside [directory].
  File _file(String fileName) => File(p.join(directory.path, fileName));
}
