// The "Agents (MCP)" dialog: says whether AI agents can connect, and gives
// the command that adds Easy CHD to Claude Code, ready to copy.

import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';

import '../agent/agent_server.dart';

/// Shows the dialog for [server] until the user closes it.
Future<void> showAgentDialog(BuildContext context, AgentServer server) {
  return showDialog<void>(
    context: context,
    builder: (context) => AgentDialog(
      status: server.status,
      onNewToken: () => unawaited(server.regenerateToken()),
    ),
  );
}

class AgentDialog extends StatefulWidget {
  const AgentDialog({
    super.key,
    required this.status,
    required this.onNewToken,
  });

  /// What the agent server is doing (see AgentServer.status).
  final ValueListenable<AgentServerStatus> status;

  /// Makes a new token (see AgentServer.regenerateToken).
  final VoidCallback onNewToken;

  @override
  State<AgentDialog> createState() => _AgentDialogState();
}

class _AgentDialogState extends State<AgentDialog> {
  /// True for a moment after "Copy", so the button can say "Copied".
  bool _copied = false;
  Timer? _copiedTimer;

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
      ],
    );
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
