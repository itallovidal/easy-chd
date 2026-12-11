// Installs Easy CHD's skills for Claude Code: short instructions that teach
// Claude how to use the easy-chd MCP tools (convert, follow a run, report
// on the history, find out why it cannot connect).
//
// The skills are Markdown files in assets/skills/<name>/SKILL.md, bundled
// with the app. Installing copies each one to Claude Code's skills folder
// (~/.claude/skills/<name>/SKILL.md, see claudeSkillsFolder), where Claude
// Code finds it, also in a session that is already open.
//
// Every installed file carries [SkillInstaller.marker]. A SKILL.md without
// it was written by someone else and is never replaced.

import 'dart:io';

import 'package:flutter/services.dart' show AssetBundle, rootBundle;
import 'package:path/path.dart' as p;

import '../core/platform_utils.dart';

/// The skills that come with the app, in the order they are shown. Each
/// one is the folder `assets/skills/<name>/` (listed in pubspec.yaml).
const List<String> bundledSkillNames = [
  'easy-chd-convert',
  'easy-chd-monitor',
  'easy-chd-history',
  'easy-chd-troubleshoot',
];

/// One skill: its name (the folder, and the `/name` command in Claude Code)
/// and the full text of its SKILL.md.
class BundledSkill {
  const BundledSkill(this.name, this.text);

  final String name;
  final String text;
}

/// Reads the SKILL.md of every skill in [bundledSkillNames] from [bundle].
Future<List<BundledSkill>> loadBundledSkills(AssetBundle bundle) async => [
      for (final name in bundledSkillNames)
        BundledSkill(
          name,
          await bundle.loadString(
            'assets/skills/$name/SKILL.md',
            cache: false,
          ),
        ),
    ];

/// Where one skill stands in Claude Code's skills folder.
enum SkillState {
  /// Not there yet.
  missing,

  /// Installed by Easy CHD, but this version of the app has another text.
  outdated,

  /// Installed by Easy CHD, same text as this version of the app.
  upToDate,

  /// A SKILL.md with the same name that Easy CHD did not write. Left alone.
  notOurs,
}

/// The state of every bundled skill in [folder].
class SkillsCheck {
  const SkillsCheck(this.folder, this.states);

  /// Claude Code's skills folder.
  final String folder;

  /// Skill name → state, in the order of [bundledSkillNames].
  final Map<String, SkillState> states;

  bool get allUpToDate =>
      states.values.every((state) => state == SkillState.upToDate);

  /// True when "Install skills" would write something.
  bool get canInstall => states.values.any(
        (state) => state == SkillState.missing || state == SkillState.outdated,
      );

  /// True when at least one skill was installed before (by Easy CHD).
  bool get anyInstalled => states.values.any(
        (state) =>
            state == SkillState.upToDate || state == SkillState.outdated,
      );

  /// Skills left alone because someone else made a skill with that name.
  List<String> get notOurs => [
        for (final entry in states.entries)
          if (entry.value == SkillState.notOurs) entry.key,
      ];
}

class SkillInstaller {
  /// Installs the skills that [loadSkills] gives into [folder].
  SkillInstaller({required this.folder, required this.loadSkills});

  /// The installer for this computer: the skills bundled with the app, into
  /// Claude Code's skills folder. Null when that folder cannot be found (no
  /// home folder).
  static SkillInstaller? forThisComputer() {
    final folder = claudeSkillsFolder();
    if (folder == null) return null;
    return SkillInstaller(
      folder: folder,
      loadSkills: () => loadBundledSkills(rootBundle),
    );
  }

  /// Text in every SKILL.md that Easy CHD installs (in an HTML comment, so
  /// it does not show anywhere). How the installer recognizes its files.
  static const String marker = 'Installed by Easy CHD';

  /// Claude Code's skills folder.
  final String folder;

  final Future<List<BundledSkill>> Function() loadSkills;

  /// Where every skill stands. Throws a [FileSystemException] only when a
  /// SKILL.md exists but cannot be read.
  Future<SkillsCheck> check() async {
    final skills = await loadSkills();
    return SkillsCheck(folder, {
      for (final skill in skills) skill.name: await _stateOf(skill),
    });
  }

  /// Writes every skill that is missing or outdated, then checks again.
  /// Skills someone else made with the same name are left alone. Throws a
  /// [FileSystemException] when a file cannot be written (the skills
  /// written before it stay).
  Future<SkillsCheck> install() async {
    final skills = await loadSkills();
    for (final skill in skills) {
      final state = await _stateOf(skill);
      if (state == SkillState.missing || state == SkillState.outdated) {
        await _write(skill);
      }
    }
    return check();
  }

  File _fileOf(String name) => File(p.join(folder, name, 'SKILL.md'));

  Future<SkillState> _stateOf(BundledSkill skill) async {
    final file = _fileOf(skill.name);
    if (!await file.exists()) return SkillState.missing;
    final text = await file.readAsString();
    if (!text.contains(marker)) return SkillState.notOurs;
    return text == skill.text ? SkillState.upToDate : SkillState.outdated;
  }

  /// Writes to a temporary file first and then renames it, so Claude Code
  /// never reads half a SKILL.md.
  Future<void> _write(BundledSkill skill) async {
    final file = _fileOf(skill.name);
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.easychd-part');
    await temp.writeAsString(skill.text, flush: true);
    await temp.rename(file.path);
  }
}
