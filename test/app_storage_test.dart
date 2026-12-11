// Tests for AppStorage: settings.json and history.json, including damaged
// files, files that cannot be read and writes started at the same time.

import 'dart:convert';
import 'dart:io';

import 'package:easy_chd/core/app_storage.dart';
import 'package:easy_chd/core/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// A new temporary folder, deleted when the test ends. Its name has spaces,
/// accents and a quote, like real user folders can.
Future<Directory> createTempFolder() async {
  final folder = await Directory.systemTemp.createTemp("Easy CHD ação l'été ");
  addTearDown(() => folder.delete(recursive: true));
  return folder;
}

Future<bool> exists(String path) => File(path).exists();

/// The backups of [fileName] in [folder]: files named
/// `<fileName>.corrupt-...`.
Future<List<File>> backupsOf(Directory folder, String fileName) async {
  final entities = await folder.list().toList();
  return entities
      .whereType<File>()
      .where((file) => p.basename(file.path).startsWith('$fileName.corrupt-'))
      .toList();
}

/// A history entry with one successful and one failed game.
HistorySession sampleSession(String folder) => HistorySession(
      startedAt: DateTime(2026, 12, 10, 20, 30, 15),
      folder: folder,
      elapsed: const Duration(minutes: 5, seconds: 3),
      results: [
        ConversionResult(
          gamePath: p.join(folder, "Jogo d'Ação.iso"),
          name: "Jogo d'Ação.iso",
          status: ResultStatus.ok,
          originalBytes: 4000,
          chdBytes: 2500,
          elapsed: const Duration(seconds: 90),
          notes: const ['Originals deleted'],
        ),
        ConversionResult(
          gamePath: p.join(folder, 'Broken.cue'),
          name: 'Broken.cue',
          status: ResultStatus.failed,
          originalBytes: 700,
          elapsed: const Duration(seconds: 2),
          reason: 'Verify failed: Error: bad hunk',
        ),
      ],
    );

void main() {
  group('settings', () {
    test('chdman path: null at first, then the saved value', () async {
      final folder = await createTempFolder();
      final storage = AppStorage(folder);

      expect(await storage.loadChdmanPath(), isNull);

      final chdmanPath = p.join(folder.path, "Ferramentas d'Ação", 'chdman');
      await storage.saveChdmanPath(chdmanPath);

      expect(await storage.loadChdmanPath(), chdmanPath);
      // The temporary file was renamed, not left behind.
      expect(await exists(p.join(folder.path, 'settings.json.tmp')), isFalse);
    });

    test('saving the chdman path keeps settings it does not know', () async {
      final folder = await createTempFolder();
      final settingsFile = File(p.join(folder.path, 'settings.json'));
      await settingsFile.writeAsString(
        '{"theme": "dark", "window": {"width": 900}, "chdmanPath": "old"}',
      );

      await AppStorage(folder).saveChdmanPath('chdman');

      final saved =
          jsonDecode(await settingsFile.readAsString()) as Map<String, dynamic>;
      expect(saved, {
        'theme': 'dark',
        'window': {'width': 900},
        'chdmanPath': 'chdman',
      });
    });

    test('corrupt settings.json: no chdman path, no crash', () async {
      final folder = await createTempFolder();
      await File(p.join(folder.path, 'settings.json'))
          .writeAsString('{"chdmanPath": ');

      expect(await AppStorage(folder).loadChdmanPath(), isNull);
    });

    test('corrupt settings.json is backed up before saving', () async {
      final folder = await createTempFolder();
      const corrupt = '{"chdmanPath": ';
      await File(p.join(folder.path, 'settings.json')).writeAsString(corrupt);
      final storage = AppStorage(folder);

      await storage.saveChdmanPath('chdman');

      // The damaged file was renamed and kept, not deleted.
      final backups = await backupsOf(folder, 'settings.json');
      expect(backups, hasLength(1));
      expect(await backups.single.readAsString(), corrupt);

      // A new, valid settings.json was written.
      expect(await storage.loadChdmanPath(), 'chdman');
    });

    test('agent settings: nothing at first, then the saved token', () async {
      final folder = await createTempFolder();
      final storage = AppStorage(folder);

      final empty = await storage.loadAgentSettings();
      expect(empty.port, isNull);
      expect(empty.token, isNull);

      await storage.saveChdmanPath('chdman');
      await storage.saveAgentToken('secret');

      final saved = await storage.loadAgentSettings();
      expect(saved.token, 'secret');
      // The other settings are kept.
      expect(await storage.loadChdmanPath(), 'chdman');
    });

    test('agent settings: a valid mcpPort is read, a bad one ignored',
        () async {
      final folder = await createTempFolder();
      final settingsFile = File(p.join(folder.path, 'settings.json'));
      final storage = AppStorage(folder);

      await settingsFile.writeAsString('{"mcpPort": 50000, "mcpToken": "t"}');
      expect((await storage.loadAgentSettings()).port, 50000);

      await settingsFile.writeAsString('{"mcpPort": 70000, "mcpToken": ""}');
      final bad = await storage.loadAgentSettings();
      expect(bad.port, isNull);
      expect(bad.token, isNull);
    });
  });

  group('history', () {
    test('sessions are appended and loaded back in order', () async {
      final folder = await createTempFolder();
      final storage = AppStorage(folder);
      final first = sampleSession(p.join(folder.path, 'Games 1'));
      final second = sampleSession(p.join(folder.path, "Jogos d'Ação 2"));

      expect(await storage.loadHistory(), isEmpty);
      await storage.appendSession(first);
      await storage.appendSession(second);

      final history = await storage.loadHistory();
      expect(history.map((s) => s.folder).toList(), [
        first.folder,
        second.folder,
      ]);

      final loaded = history.first;
      expect(loaded.startedAt, first.startedAt);
      expect(loaded.elapsed, first.elapsed);
      expect(loaded.results, hasLength(2));

      final ok = loaded.results[0];
      expect(ok.name, "Jogo d'Ação.iso");
      expect(ok.status, ResultStatus.ok);
      expect(ok.chdBytes, 2500);
      expect(ok.notes, ['Originals deleted']);

      final failed = loaded.results[1];
      expect(failed.status, ResultStatus.failed);
      expect(failed.chdBytes, isNull);
      expect(failed.reason, 'Verify failed: Error: bad hunk');

      // The temporary file was renamed, not left behind.
      expect(await exists(p.join(folder.path, 'history.json.tmp')), isFalse);
    });

    test('corrupt history.json: empty list, no crash', () async {
      final folder = await createTempFolder();
      final historyFile = File(p.join(folder.path, 'history.json'));
      final storage = AppStorage(folder);

      await historyFile.writeAsString('[{"startedAt": "2026-');
      expect(await storage.loadHistory(), isEmpty);

      // Valid JSON, but not a list of sessions.
      await historyFile.writeAsString('{"sessions": 3}');
      expect(await storage.loadHistory(), isEmpty);
    });

    // Not valid JSON, then valid JSON that is not a list of sessions.
    for (final corrupt in ['[{"startedAt": "2026-', '{"sessions": 3}']) {
      test('corrupt history.json $corrupt is backed up before writing',
          () async {
        final folder = await createTempFolder();
        await File(p.join(folder.path, 'history.json')).writeAsString(corrupt);
        final storage = AppStorage(folder);
        final session = sampleSession(p.join(folder.path, 'Games'));

        await storage.appendSession(session);

        // The damaged file was renamed and kept, not deleted.
        final backups = await backupsOf(folder, 'history.json');
        expect(backups, hasLength(1));
        expect(
          p.basename(backups.single.path),
          matches(RegExp(r'^history\.json\.corrupt-\d{8}-\d{6}$')),
        );
        expect(await backups.single.readAsString(), corrupt);

        // A new, valid history.json holds only the new session.
        final history = await storage.loadHistory();
        expect(history.map((s) => s.folder).toList(), [session.folder]);
      });
    }

    test('a damaged entry is kept unchanged when a session is appended',
        () async {
      final folder = await createTempFolder();
      final historyFile = File(p.join(folder.path, 'history.json'));
      final good = sampleSession(p.join(folder.path, 'Games 1'));
      final damaged = {'startedAt': 'not a date', 'folder': 42};
      await historyFile.writeAsString(jsonEncode([good.toJson(), damaged]));
      final storage = AppStorage(folder);
      final added = sampleSession(p.join(folder.path, 'Games 2'));

      await storage.appendSession(added);

      // The damaged entry is still in the file, exactly as it was.
      final saved =
          jsonDecode(await historyFile.readAsString()) as List<dynamic>;
      expect(saved, hasLength(3));
      expect(saved[1], damaged);

      // Loading skips it and still returns the valid sessions.
      final history = await storage.loadHistory();
      expect(history.map((s) => s.folder).toList(), [
        good.folder,
        added.folder,
      ]);

      // A list with a damaged entry is not a damaged file: no backup.
      expect(await backupsOf(folder, 'history.json'), isEmpty);
    });

    test('two appends started together are both saved, in order', () async {
      final folder = await createTempFolder();
      final storage = AppStorage(folder);
      final first = sampleSession(p.join(folder.path, 'Games 1'));
      final second = sampleSession(p.join(folder.path, 'Games 2'));

      // Start the second write without waiting for the first one.
      final firstWrite = storage.appendSession(first);
      final secondWrite = storage.appendSession(second);
      await Future.wait([firstWrite, secondWrite]);

      final history = await storage.loadHistory();
      expect(history.map((s) => s.folder).toList(), [
        first.folder,
        second.folder,
      ]);
    });
  });

  group('files that cannot be read', () {
    // A folder where the file should be: reading it fails with an error
    // other than "not found", like a file locked by an antivirus would.
    Future<void> blockFile(Directory folder, String fileName) =>
        Directory(p.join(folder.path, fileName)).create();

    test('loading returns nothing, writing throws and changes nothing',
        () async {
      final folder = await createTempFolder();
      await blockFile(folder, 'history.json');
      await blockFile(folder, 'settings.json');
      final storage = AppStorage(folder);

      expect(await storage.loadHistory(), isEmpty);
      expect(await storage.loadChdmanPath(), isNull);

      await expectLater(
        storage.appendSession(sampleSession('Games')),
        throwsA(isA<FileSystemException>()),
      );
      await expectLater(
        storage.saveChdmanPath('chdman'),
        throwsA(isA<FileSystemException>()),
      );

      // Nothing was written, renamed or backed up.
      final history = Directory(p.join(folder.path, 'history.json'));
      final settings = Directory(p.join(folder.path, 'settings.json'));
      expect(await history.exists(), isTrue);
      expect(await settings.exists(), isTrue);
      expect(await exists(p.join(folder.path, 'history.json.tmp')), isFalse);
      expect(await exists(p.join(folder.path, 'settings.json.tmp')), isFalse);
      expect(await backupsOf(folder, 'history.json'), isEmpty);
      expect(await backupsOf(folder, 'settings.json'), isEmpty);
    });

    test('a failed write does not stop the next one', () async {
      final folder = await createTempFolder();
      await blockFile(folder, 'settings.json');
      final storage = AppStorage(folder);
      final session = sampleSession(p.join(folder.path, 'Games'));

      // Both writes are queued; the first one fails.
      final failingWrite = storage.saveChdmanPath('chdman');
      final nextWrite = storage.appendSession(session);

      await expectLater(failingWrite, throwsA(isA<FileSystemException>()));
      await nextWrite;
      final history = await storage.loadHistory();
      expect(history.map((s) => s.folder).toList(), [session.folder]);
    });
  });
}
