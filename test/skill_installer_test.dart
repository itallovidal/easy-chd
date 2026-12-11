// Tests for the skills for Claude Code: the bundled SKILL.md files are well
// formed, and SkillInstaller installs, updates and never replaces a skill
// someone else made. Also claudeSkillsFolder (platform_utils.dart).

import 'dart:io';

import 'package:easy_chd/agent/skill_installer.dart';
import 'package:easy_chd/core/platform_utils.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// The frontmatter of a SKILL.md: `key: value` lines between the first two
/// `---` lines.
Map<String, String> frontmatterOf(String text) {
  final lines = text.split('\n');
  expect(lines.first.trim(), '---', reason: 'SKILL.md starts with ---');
  final end = lines.indexWhere((line) => line.trim() == '---', 1);
  expect(end, greaterThan(0), reason: 'the frontmatter is closed by ---');
  return {
    for (final line in lines.sublist(1, end))
      if (line.contains(':'))
        line.substring(0, line.indexOf(':')).trim():
            line.substring(line.indexOf(':') + 1).trim(),
  };
}

/// What `allowed-tools` lists in the SKILL.md of [name] (on disk).
List<String> allowedToolsOf(String name) {
  final text = File(p.join('assets', 'skills', name, 'SKILL.md'))
      .readAsStringSync();
  final value = frontmatterOf(text)['allowed-tools'] ?? '';
  return [
    for (final tool in value.split(','))
      if (tool.trim().isNotEmpty) tool.trim(),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('bundled skills', () {
    test('every folder in assets/skills is listed, and the other way round',
        () {
      final folders = Directory(p.join('assets', 'skills'))
          .listSync()
          .whereType<Directory>()
          .map((folder) => p.basename(folder.path))
          .toSet();
      expect(folders, bundledSkillNames.toSet());
    });

    test('are bundled with the app (pubspec.yaml lists every folder)',
        () async {
      final skills = await loadBundledSkills(rootBundle);
      expect(skills.map((skill) => skill.name), bundledSkillNames);
      for (final skill in skills) {
        expect(skill.text, isNotEmpty);
      }
    });

    for (final name in bundledSkillNames) {
      test('$name is a well-formed SKILL.md', () {
        final text = File(p.join('assets', 'skills', name, 'SKILL.md'))
            .readAsStringSync();
        final front = frontmatterOf(text);

        expect(front['name'], name, reason: 'name matches the folder');
        expect(RegExp(r'^[a-z0-9-]+$').hasMatch(name), isTrue);
        final description = front['description'] ?? '';
        expect(description, isNotEmpty);
        // Claude Code shortens long descriptions in its list of skills.
        expect(description.length, lessThanOrEqualTo(1024));
        // How the installer recognizes the files it may replace.
        expect(text, contains(SkillInstaller.marker));
        // Only Easy CHD's own MCP tools are allowed without asking (that
        // they exist is checked in agent_server_test.dart).
        for (final tool in allowedToolsOf(name)) {
          expect(tool, startsWith('mcp__easy-chd__'));
        }
      });
    }
  });

  group('SkillInstaller', () {
    late Directory tempDir;
    late String skillsFolder;
    var version = 1;

    /// Two skills whose text changes with [version].
    Future<List<BundledSkill>> fakeSkills() async => [
          for (final name in ['easy-chd-one', 'easy-chd-two'])
            BundledSkill(
              name,
              '---\nname: $name\n---\n<!-- ${SkillInstaller.marker} -->\n'
              'version $version\n',
            ),
        ];

    SkillInstaller installer() =>
        SkillInstaller(folder: skillsFolder, loadSkills: fakeSkills);

    String readSkill(String name) =>
        File(p.join(skillsFolder, name, 'SKILL.md')).readAsStringSync();

    setUp(() async {
      version = 1;
      tempDir = await Directory.systemTemp.createTemp('easy_chd_skills_');
      // The skills folder does not exist yet: the installer creates it.
      skillsFolder = p.join(tempDir.path, '.claude', 'skills');
    });

    tearDown(() => tempDir.delete(recursive: true));

    test('nothing is installed at first', () async {
      final check = await installer().check();

      expect(check.folder, skillsFolder);
      expect(check.states.values, everyElement(SkillState.missing));
      expect(check.canInstall, isTrue);
      expect(check.anyInstalled, isFalse);
      expect(check.allUpToDate, isFalse);
    });

    test('installs every skill, and then they are up to date', () async {
      final check = await installer().install();

      expect(check.states.values, everyElement(SkillState.upToDate));
      expect(check.allUpToDate, isTrue);
      expect(check.canInstall, isFalse);
      expect(readSkill('easy-chd-one'), contains('version 1'));
      expect(readSkill('easy-chd-two'), contains('version 1'));
      // No temporary file is left behind.
      final leftovers = Directory(skillsFolder)
          .listSync(recursive: true)
          .where((entry) => entry.path.endsWith('.easychd-part'));
      expect(leftovers, isEmpty);
    });

    test('a newer app updates the skills it installed', () async {
      await installer().install();
      version = 2;

      final before = await installer().check();
      expect(before.states.values, everyElement(SkillState.outdated));
      expect(before.anyInstalled, isTrue);
      expect(before.canInstall, isTrue);

      final after = await installer().install();
      expect(after.allUpToDate, isTrue);
      expect(readSkill('easy-chd-one'), contains('version 2'));
    });

    test('never replaces a skill with the same name made by someone else',
        () async {
      final theirs = File(p.join(skillsFolder, 'easy-chd-one', 'SKILL.md'));
      await theirs.parent.create(recursive: true);
      await theirs.writeAsString('my own skill');
      // Another skill of the user's, and an extra file next to theirs.
      final other = File(p.join(skillsFolder, 'my-skill', 'SKILL.md'));
      await other.parent.create(recursive: true);
      await other.writeAsString('mine too');
      final extra = File(p.join(skillsFolder, 'easy-chd-one', 'notes.md'));
      await extra.writeAsString('notes');

      final check = await installer().install();

      expect(check.states['easy-chd-one'], SkillState.notOurs);
      expect(check.states['easy-chd-two'], SkillState.upToDate);
      expect(check.notOurs, ['easy-chd-one']);
      expect(check.canInstall, isFalse);
      expect(await theirs.readAsString(), 'my own skill');
      expect(await other.readAsString(), 'mine too');
      expect(await extra.readAsString(), 'notes');
    });
  });

  group('claudeSkillsFolder', () {
    final homeKey = Platform.isWindows ? 'USERPROFILE' : 'HOME';
    final home = p.join(p.separator, 'home', 'someone');

    test('is .claude/skills in the home folder', () {
      expect(
        claudeSkillsFolder(environment: {homeKey: home}),
        p.join(home, '.claude', 'skills'),
      );
    });

    test('follows CLAUDE_CONFIG_DIR when it is set', () {
      final config = p.join(p.separator, 'elsewhere', 'claude');
      expect(
        claudeSkillsFolder(
          environment: {homeKey: home, 'CLAUDE_CONFIG_DIR': config},
        ),
        p.join(config, 'skills'),
      );
      // An empty variable is ignored.
      expect(
        claudeSkillsFolder(environment: {homeKey: home, 'CLAUDE_CONFIG_DIR': ''}),
        p.join(home, '.claude', 'skills'),
      );
    });

    test('is null without a home folder', () {
      expect(claudeSkillsFolder(environment: const {}), isNull);
    });
  });
}
