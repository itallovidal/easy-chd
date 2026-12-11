// The "Agents (MCP)" dialog: says whether AI agents can connect, gives the
// command that adds Easy CHD to Claude Code, ready to copy, and installs the
// skills that teach Claude Code how to use Easy CHD.

import 'dart:async';
import 'dart:io' show FileSystemException;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';

import '../agent/agent_server.dart';
import '../agent/skill_installer.dart';

/// Shows the dialog for [server] until the user closes it. [skills] installs
/// the skills (by default into this computer's Claude Code skills folder).
Future<void> showAgentDialog(
  BuildContext context,
  AgentServer server, {
  SkillInstaller? skills,
}) {
  return showDialog<void>(
    context: context,
    builder: (context) => AgentDialog(
      status: server.status,
      onNewToken: () => unawaited(server.regenerateToken()),
      skills: skills ?? SkillInstaller.forThisComputer(),
    ),
  );
}

class AgentDialog extends StatefulWidget {
  const AgentDialog({
    super.key,
    required this.status,
    required this.onNewToken,
    this.skills,
  });

  /// What the agent server is doing (see AgentServer.status).
  final ValueListenable<AgentServerStatus> status;

  /// Makes a new token (see AgentServer.regenerateToken).
  final VoidCallback onNewToken;

  /// Installs the skills for Claude Code. Null hides that part (no home
  /// folder to install them in).
  final SkillInstaller? skills;

  @override
  State<AgentDialog> createState() => _AgentDialogState();
}

class _AgentDialogState extends State<AgentDialog> {
  /// True for a moment after "Copy", so the button can say "Copied".
  bool _copied = false;
  Timer? _copiedTimer;

  /// Where the skills stand; null while it is being checked.
  SkillsCheck? _skillsCheck;

  /// Why the skills could not be checked or installed, for the user.
  String? _skillsError;

  bool _installing = false;

  /// True once "Install skills" has worked in this dialog.
  bool _justInstalled = false;

  @override
  void initState() {
    super.initState();
    if (widget.skills != null) unawaited(_checkSkills());
  }

  @override
  void dispose() {
    _copiedTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Agents (MCP)'),
      content: SizedBox(
        width: 560,
        child: ValueListenableBuilder<AgentServerStatus>(
          valueListenable: widget.status,
          builder: (context, status, _) => SingleChildScrollView(
            child: _buildContent(context, status),
          ),
        ),
      ),
      actions: [
        ValueListenableBuilder<AgentServerStatus>(
          valueListenable: widget.status,
          builder: (context, status, _) => TextButton(
            onPressed: status.token == null ? null : widget.onNewToken,
            child: const Text('New token'),
          ),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }

  Widget _buildContent(BuildContext context, AgentServerStatus status) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final smallStyle = theme.textTheme.bodySmall
        ?.copyWith(color: scheme.onSurfaceVariant);
    final command = status.claudeCommand;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'AI agents such as Claude Code can control Easy CHD while it is '
          'open: open a folder or a game, convert, pause, cancel and read '
          'the results. Everything they do shows up in this window.',
        ),
        const SizedBox(height: 16),
        _StatusLine(status: status),
        if (command != null) ...[
          const SizedBox(height: 16),
          const Text('To connect Claude Code, run this once in a terminal:'),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
            ),
            child: SelectableText(
              command,
              style: theme.textTheme.bodySmall
                  ?.copyWith(fontFamily: 'monospace'),
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(
              onPressed: () => unawaited(_copy(command)),
              icon: Icon(_copied ? Icons.check : Icons.copy),
              label: Text(_copied ? 'Copied' : 'Copy command'),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'The command contains a secret token: whoever has it can control '
            'Easy CHD on this computer, so do not share it. "New token" '
            'makes another one (then run the new command). Agents can never '
            'delete your original files without your "yes" in this window.',
            style: smallStyle,
          ),
        ],
        if (widget.skills != null) ..._buildSkills(context, smallStyle),
      ],
    );
  }

  /// "Skills for Claude Code": what they are, where they stand, and the
  /// button that installs (or updates) them.
  List<Widget> _buildSkills(BuildContext context, TextStyle? smallStyle) {
    final theme = Theme.of(context);
    final check = _skillsCheck;
    final error = _skillsError;

    final String state;
    if (error != null) {
      state = error;
    } else if (check == null) {
      state = 'Checking…';
    } else if (_justInstalled && check.allUpToDate) {
      state = 'Installed in ${check.folder}. Claude Code uses them in new '
          'sessions (and usually in open ones too).';
    } else if (check.allUpToDate) {
      state = 'Installed in ${check.folder}.';
    } else if (check.canInstall && check.anyInstalled) {
      state = 'This version of Easy CHD has newer skills.';
    } else if (check.canInstall) {
      state = 'Not installed yet. They go in ${check.folder}.';
    } else {
      state = '';
    }
    final notOurs = check?.notOurs ?? const [];

    final (IconData icon, String label) = switch (check) {
      _ when _installing => (Icons.hourglass_empty, 'Installing…'),
      SkillsCheck(allUpToDate: true) => (Icons.check, 'Skills installed'),
      SkillsCheck(anyInstalled: true) => (Icons.download, 'Update skills'),
      _ => (Icons.download, 'Install skills'),
    };
    final canPress = !_installing && check != null && check.canInstall;

    return [
      const SizedBox(height: 24),
      Text('Skills for Claude Code', style: theme.textTheme.titleSmall),
      const SizedBox(height: 8),
      const Text(
        'Skills teach Claude Code how to use Easy CHD. Once they are '
        'installed, just ask (for example "convert the games in my Games '
        'folder"), or type /easy-chd-convert, /easy-chd-monitor, '
        '/easy-chd-history or /easy-chd-troubleshoot.',
      ),
      if (state.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(
          state,
          style: error == null
              ? smallStyle
              : smallStyle?.copyWith(color: theme.colorScheme.error),
        ),
      ],
      if (notOurs.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(
          'Left alone, because a skill with the same name was not made by '
          'Easy CHD: ${notOurs.join(', ')}.',
          style: smallStyle,
        ),
      ],
      const SizedBox(height: 8),
      Align(
        alignment: Alignment.centerLeft,
        child: FilledButton.tonalIcon(
          onPressed: canPress ? () => unawaited(_installSkills()) : null,
          icon: Icon(icon),
          label: Text(label),
        ),
      ),
    ];
  }

  Future<void> _checkSkills() async {
    final skills = widget.skills;
    if (skills == null) return;
    try {
      final check = await skills.check();
      if (!mounted) return;
      setState(() {
        _skillsCheck = check;
        _skillsError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _skillsError = 'Could not read the skills folder: ${_describe(error)}';
      });
    }
  }

  Future<void> _installSkills() async {
    final skills = widget.skills;
    if (skills == null) return;
    setState(() {
      _installing = true;
      _skillsError = null;
    });
    try {
      final check = await skills.install();
      if (!mounted) return;
      setState(() {
        _skillsCheck = check;
        _justInstalled = true;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _skillsError = 'Could not install the skills: ${_describe(error)}';
      });
    } finally {
      if (mounted) setState(() => _installing = false);
    }
  }

  /// A short, readable reason for [error].
  static String _describe(Object error) {
    if (error is FileSystemException) {
      final reason = error.osError?.message ?? error.message;
      return error.path == null ? reason : '$reason (${error.path})';
    }
    return '$error';
  }

  Future<void> _copy(String command) async {
    await Clipboard.setData(ClipboardData(text: command));
    if (!mounted) return;
    setState(() => _copied = true);
    _copiedTimer?.cancel();
    _copiedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }
}

/// One line saying whether agents can connect, and where.
class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.status});

  final AgentServerStatus status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (IconData icon, Color color, String text) = switch (status.state) {
      AgentServerState.running => (
          Icons.check_circle_outline,
          scheme.primary,
          'Ready for agents at ${status.url}',
        ),
      AgentServerState.starting => (
          Icons.hourglass_empty,
          scheme.onSurfaceVariant,
          'Starting…',
        ),
      AgentServerState.failed => (
          Icons.error_outline,
          scheme.error,
          'Agents cannot connect. ${status.error ?? ''}',
        ),
      AgentServerState.stopped => (
          Icons.pause_circle_outline,
          scheme.onSurfaceVariant,
          'Not running.',
        ),
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color),
        const SizedBox(width: 12),
        Expanded(child: Text(text, style: TextStyle(color: color))),
      ],
    );
  }
}
