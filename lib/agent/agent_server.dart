// The agent server: lets an AI agent (Claude Code, for example) control the
// running app through MCP (the Model Context Protocol).
//
// It is an HTTP server inside the app, using MCP's "Streamable HTTP"
// transport from package:mcp_dart, and it publishes the methods of
// AgentTools as MCP tools. Because those work on the app's own
// ConversionController, the window shows whatever the agent does.
//
// Safety:
// - it only listens on 127.0.0.1, so other computers cannot reach it;
// - requests from web pages (DNS rebinding) are refused by mcp_dart, which
//   checks the Host and Origin headers;
// - every request must carry `Authorization: Bearer <token>`. The token is
//   made once, kept in settings.json and shown (with the whole command to
//   add the server to Claude Code) in the "Agents (MCP)" dialog;
// - an agent can never delete originals without the user's "yes" on screen
//   (see ConversionController.requestStart).

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:mcp_dart/mcp_dart.dart';

import '../conversion_controller.dart';
import 'agent_tools.dart';

/// What the agent server is doing.
enum AgentServerState {
  /// Not started yet, or stopped.
  stopped,

  /// Loading its settings and opening the port.
  starting,

  /// Listening: agents can connect.
  running,

  /// Could not start (for example, the port is already used by another
  /// copy of Easy CHD). See [AgentServerStatus.error].
  failed,
}

@immutable
class AgentServerStatus {
  const AgentServerStatus({
    required this.state,
    this.url,
    this.token,
    this.error,
  });

  static const AgentServerStatus stopped =
      AgentServerStatus(state: AgentServerState.stopped);

  final AgentServerState state;

  /// Where agents connect, e.g. `http://127.0.0.1:47823/mcp`. Null unless
  /// [state] is [AgentServerState.running].
  final String? url;

  /// The secret agents must send. Null until the server has started.
  final String? token;

  /// Why the server could not start, for the user. Null unless [state] is
  /// [AgentServerState.failed].
  final String? error;

  /// The command that adds Easy CHD to Claude Code, or null when the server
  /// is not running.
  String? get claudeCommand {
    final url = this.url;
    final token = this.token;
    if (url == null || token == null) return null;
    return 'claude mcp add --transport http easy-chd $url '
        '--header "Authorization: Bearer $token"';
  }
}

class AgentServer {
  /// [port] overrides the port saved in settings.json (`mcpPort`) and
  /// [defaultPort]; tests pass 0 to get any free port.
  AgentServer(this.controller, {this.port});

  final ConversionController controller;
  final int? port;

  /// The port used when settings.json has no `mcpPort`. Fixed, so the
  /// command added to Claude Code keeps working from one start to the next.
  static const int defaultPort = 47823;

  /// The app's version, which Flutter passes to every build. `dev` in tests.
  static const String _version =
      String.fromEnvironment('FLUTTER_BUILD_NAME', defaultValue: 'dev');

  /// Explains the tools to the agent. Sent when it connects.
  static const String _instructions =
      'Easy CHD converts PS2/PS1 disc images (.iso, .cue/.bin) to .chd with '
      "MAME's chdman. It is a desktop app the user is looking at: what you "
      'do shows up in its window. Typical flow: open_folder (or open_game) '
      'with an absolute path, check the list, start_conversion, then '
      'wait_for_run (call it again until the run has ended) and '
      'get_results. Conversions take minutes per game. Deleting the '
      'original files (set_options delete_originals) always needs the '
      "user's confirmation on screen.";

  late final AgentTools _tools = AgentTools(controller);

  final ValueNotifier<AgentServerStatus> _status =
      ValueNotifier(AgentServerStatus.stopped);

  StreamableMcpServer? _server;
  String? _token;

  /// What the server is doing; the "Agents (MCP)" dialog listens to it.
  ValueListenable<AgentServerStatus> get status => _status;

  /// Loads (or makes) the token and starts listening. Never throws: a
  /// failure only shows in [status]. Call after ConversionController.init,
  /// which opens the settings storage.
  Future<void> start() async {
    if (_server != null) return;
    _status.value = const AgentServerStatus(state: AgentServerState.starting);

    final saved = await _loadSettings();
    final token = saved.token ?? await _newToken();
    _token = token;
    final port = this.port ?? saved.port ?? defaultPort;

    final server = StreamableMcpServer(
      serverFactory: (_) => _buildMcpServer(),
      host: '127.0.0.1',
      port: port,
      path: '/mcp',
      // The analyzer only sees mcp_dart's web stubs, where `request` has no
      // type; in the app it is a dart:io HttpRequest.
      authenticator: (request) => _isAuthorized(request as HttpRequest),
    );
    try {
      await server.start();
    } catch (error) {
      _status.value = AgentServerStatus(
        state: AgentServerState.failed,
        token: token,
        error: error is SocketException
            ? 'Port $port is already in use (is Easy CHD already open in '
                'another window?).'
            : 'Could not start: $error',
      );
      return;
    }
    _server = server;
    _status.value = AgentServerStatus(
      state: AgentServerState.running,
      url: 'http://127.0.0.1:${server.boundPort}/mcp',
      token: token,
    );
  }

  /// Stops listening and disconnects every agent. Never throws.
  Future<void> stop() async {
    final server = _server;
    _server = null;
    if (server != null) {
      try {
        await server.stop();
      } catch (error) {
        debugPrint('Easy CHD: error while stopping the agent server: $error');
      }
    }
    _status.value = AgentServerStatus.stopped;
  }

  /// Makes a new token and saves it: agents that used the old one must be
  /// added again with the new command. The server keeps running.
  Future<void> regenerateToken() async {
    final token = await _newToken();
    _token = token;
    final current = _status.value;
    _status.value = AgentServerStatus(
      state: current.state,
      url: current.url,
      token: token,
      error: current.error,
    );
  }

  void dispose() {
    unawaited(stop());
    _status.dispose();
  }

  // ---- Settings ---------------------------------------------------------------

  Future<({int? port, String? token})> _loadSettings() async {
    final storage = controller.storage;
    if (storage == null) return (port: null, token: null);
    try {
      return await storage.loadAgentSettings();
    } catch (error) {
      debugPrint('Easy CHD: could not read the agent settings: $error');
      return (port: null, token: null);
    }
  }

  /// A new random token (32 bytes, base64url), saved in settings.json when
  /// possible. When it cannot be saved it still works until the app closes.
  Future<String> _newToken() async {
    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    final token = base64Url.encode(bytes).replaceAll('=', '');
    try {
      await controller.storage?.saveAgentToken(token);
    } catch (error) {
      debugPrint('Easy CHD: could not save the agent token: $error');
    }
    return token;
  }

  /// True when [request] carries the right `Authorization: Bearer` token.
  bool _isAuthorized(HttpRequest request) {
    final token = _token;
    final header = request.headers.value(HttpHeaders.authorizationHeader);
    if (token == null || header == null) return false;
    const prefix = 'Bearer ';
    if (!header.startsWith(prefix)) return false;
    return _sameText(header.substring(prefix.length).trim(), token);
  }

  /// Compares in a time that does not depend on where the texts differ, so
  /// the token cannot be guessed one character at a time.
  static bool _sameText(String a, String b) {
    if (a.length != b.length) return false;
    var difference = 0;
    for (var i = 0; i < a.length; i++) {
      difference |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return difference == 0;
  }

  // ---- Tools ------------------------------------------------------------------

  /// One MCP server per agent session (mcp_dart's rule), all sharing the
  /// same [AgentTools] and so the same controller.
  McpServer _buildMcpServer() {
    final server = McpServer(
      const Implementation(
        name: 'easy-chd',
        title: 'Easy CHD',
        version: _version,
      ),
      options: const McpServerOptions(instructions: _instructions),
    );

    void tool(
      String name, {
      required String description,
      Map<String, JsonSchema> properties = const {},
      List<String> required = const [],
      bool readOnly = false,
      bool destructive = false,
      required FutureOr<Map<String, Object?>> Function(Map<String, dynamic>)
          run,
    }) {
      server.registerTool(
        name,
        description: description,
        inputSchema: JsonSchema.object(
          properties: properties,
          required: required,
        ),
        annotations: ToolAnnotations(
          readOnlyHint: readOnly,
          destructiveHint: destructive,
          openWorldHint: false,
        ),
        callback: (args, extra) => _call(() => run(args)),
      );
    }

    tool(
      'get_status',
      description: 'What Easy CHD is doing now: what is open, chdman, the '
          'options, the games and the progress of the run.',
      readOnly: true,
      run: (_) => _tools.getStatus(),
    );
    tool(
      'list_games',
      description: 'The games that are open, with what will happen to each '
          '(will_convert, already_converted, cannot_convert).',
      readOnly: true,
      run: (_) => _tools.listGames(),
    );
    tool(
      'open_folder',
      description: 'Open a folder (absolute path) and list every .iso and '
          '.cue game in it and in its subfolders.',
      properties: {
        'path': JsonSchema.string(description: 'Absolute folder path.'),
      },
      required: ['path'],
      run: (args) => _tools.openFolder(_string(args, 'path')),
    );
    tool(
      'open_game',
      description: 'Open a single game file (absolute path to an .iso or a '
          '.cue) instead of a whole folder.',
      properties: {
        'path': JsonSchema.string(description: 'Absolute .iso or .cue path.'),
      },
      required: ['path'],
      run: (args) => _tools.openGame(_string(args, 'path')),
    );
    tool(
      'set_options',
      description: 'Change the options before a run. concurrency: games '
          'converted at the same time (1 or 2). delete_originals: delete '
          'the .iso / .cue+.bin after the .chd is verified; the user must '
          'confirm it on screen when the run starts.',
      properties: {
        'concurrency': JsonSchema.integer(minimum: 1, maximum: 2),
        'delete_originals': JsonSchema.boolean(),
      },
      run: (args) => _tools.setOptions(
        concurrency: _optionalInt(args, 'concurrency'),
        deleteOriginals: _optionalBool(args, 'delete_originals'),
      ),
    );
    tool(
      'start_conversion',
      description: 'Start converting the open games. Returns right away '
          '(started, or awaiting_confirmation when the user must confirm '
          'deleting originals). Follow it with wait_for_run or get_status.',
      run: (_) => _tools.startConversion(),
    );
    tool(
      'wait_for_run',
      description: 'Wait until the run ends or pauses (or the user answers '
          'a question), at most timeout_seconds (default 60, max 120). '
          'Call it again while timedOut is true.',
      properties: {
        'timeout_seconds': JsonSchema.integer(minimum: 0, maximum: 120),
      },
      readOnly: true,
      run: (args) => _tools.waitForRun(
        timeout: Duration(seconds: _optionalInt(args, 'timeout_seconds') ?? 60),
      ),
    );
    tool(
      'pause',
      description: 'Pause the run: the games being converted finish, no new '
          'game starts until resume.',
      run: (_) => _tools.pause(),
    );
    tool(
      'resume',
      description: 'Resume a paused run.',
      run: (_) => _tools.resume(),
    );
    tool(
      'cancel',
      description: 'Cancel the run now: stops chdman and deletes its '
          'unfinished files. Games already converted are kept.',
      destructive: true,
      run: (_) => _tools.cancel(),
    );
    tool(
      'get_results',
      description: 'Results of the current or last run: status, sizes, '
          'space saved and time per game, plus totals.',
      readOnly: true,
      run: (_) => _tools.getResults(),
    );
    tool(
      'get_history',
      description: 'Past runs, newest first, with their results.',
      properties: {
        'limit': JsonSchema.integer(minimum: 1, maximum: AgentTools.maxHistory),
      },
      readOnly: true,
      run: (args) =>
          _tools.getHistory(limit: _optionalInt(args, 'limit') ?? 10),
    );
    return server;
  }

  /// Runs a tool and turns its answer (or its error) into an MCP result.
  /// The answer is JSON text, which every MCP client can read.
  static Future<CallToolResult> _call(
    FutureOr<Map<String, Object?>> Function() run,
  ) async {
    try {
      final result = await run();
      return CallToolResult(
        content: [TextContent(text: jsonEncode(result))],
      );
    } on AgentToolError catch (error) {
      return CallToolResult(
        content: [TextContent(text: error.message)],
        isError: true,
      );
    } catch (error) {
      debugPrint('Easy CHD: agent tool failed: $error');
      return CallToolResult(
        content: [TextContent(text: 'Unexpected error: $error')],
        isError: true,
      );
    }
  }

  static String _string(Map<String, dynamic> args, String name) {
    final value = args[name];
    if (value is! String || value.trim().isEmpty) {
      throw AgentToolError('"$name" must be a non-empty text.');
    }
    return value;
  }

  static int? _optionalInt(Map<String, dynamic> args, String name) {
    final value = args[name];
    if (value == null) return null;
    if (value is num && value == value.roundToDouble()) return value.toInt();
    throw AgentToolError('"$name" must be a whole number.');
  }

  static bool? _optionalBool(Map<String, dynamic> args, String name) {
    final value = args[name];
    if (value == null || value is bool) return value as bool?;
    throw AgentToolError('"$name" must be true or false.');
  }
}
