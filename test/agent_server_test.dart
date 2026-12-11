// Tests for AgentServer over real HTTP on 127.0.0.1 (any free port), with
// mcp_dart's own MCP client: the token, the Host/Origin checks, and that
// both protocol generations (2025-11-25 sessions and 2026-07-28 stateless
// requests) can list and call the tools.

import 'dart:convert';
import 'dart:io';

import 'package:easy_chd/agent/agent_server.dart';
import 'package:easy_chd/conversion_controller.dart';
import 'package:easy_chd/core/app_storage.dart';
import 'package:easy_chd/core/chdman.dart';
import 'package:easy_chd/core/converter.dart';
import 'package:easy_chd/core/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcp_dart/mcp_dart.dart';
import 'package:path/path.dart' as p;

/// A converter that is never asked to convert anything in these tests.
class _UnusedConverter implements Converter {
  @override
  final Chdman chdman = Chdman('fake');

  @override
  Future<ConversionResult> convert(
    Game game,
    ConversionOptions options, {
    void Function(ChdmanProgress progress)? onProgress,
    CancelToken? cancel,
  }) =>
      throw UnimplementedError();
}

/// POSTs a JSON-RPC ping to [url] with [headers] and returns the HTTP
/// status code.
Future<int> postPing(String url, Map<String, String> headers) async {
  final client = HttpClient();
  try {
    final request = await client.postUrl(Uri.parse(url));
    headers.forEach(request.headers.set);
    request.headers.contentType = ContentType.json;
    request.headers
        .set(HttpHeaders.acceptHeader, 'application/json, text/event-stream');
    request.write(jsonEncode({'jsonrpc': '2.0', 'id': 1, 'method': 'ping'}));
    final response = await request.close();
    await response.drain<void>();
    return response.statusCode;
  } finally {
    client.close(force: true);
  }
}

/// Connects an MCP client speaking [protocol] to [url] with [token].
Future<McpClient> connect(
  String url,
  String token,
  McpProtocol protocol,
) async {
  final client = McpClient(
    const Implementation(name: 'easy-chd-test', version: '1.0.0'),
    options: McpClientOptions(protocol: protocol),
  );
  await client.connect(
    StreamableHttpClientTransport(
      Uri.parse(url),
      opts: StreamableHttpClientTransportOptions(
        requestInit: {
          'headers': {'Authorization': 'Bearer $token'},
        },
      ),
    ),
  );
  return client;
}

/// The text of the first content of [result].
String textOf(CallToolResult result) =>
    (result.content.first as TextContent).text;

void main() {
  late Directory tempDir;
  late Directory gamesDir;
  late Directory storageDir;
  late ConversionController controller;
  late AgentServer server;
  late String url;
  late String token;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('easy_chd_agent_server_');
    gamesDir = await Directory(p.join(tempDir.path, 'games')).create();
    storageDir = await Directory(p.join(tempDir.path, 'storage')).create();
    await File(p.join(gamesDir.path, 'Game.iso'))
        .writeAsBytes(List<int>.filled(2048, 0));

    controller = ConversionController(
      converterFactory: (_) => _UnusedConverter(),
      probe: (_) async => const ChdmanInfo(version: '0.264'),
      finder: ({savedPath}) async => '/fake/chdman',
      openStorage: () async => AppStorage(storageDir),
    );
    await controller.init();
    server = AgentServer(controller, port: 0);
    await server.start();

    final status = server.status.value;
    expect(status.state, AgentServerState.running);
    url = status.url!;
    token = status.token!;
  });

  tearDown(() async {
    await server.stop();
    controller.dispose();
    await tempDir.delete(recursive: true);
  });

  test('listens on 127.0.0.1 and gives the Claude Code command', () {
    expect(url, startsWith('http://127.0.0.1:'));
    expect(url, endsWith('/mcp'));
    expect(
      server.status.value.claudeCommand,
      'claude mcp add --transport http easy-chd $url '
      '--header "Authorization: Bearer $token"',
    );
  });

  test('keeps its token in settings.json between starts', () async {
    final saved = await AppStorage(storageDir).loadAgentSettings();
    expect(saved.token, token);

    await server.stop();
    final again = AgentServer(controller, port: 0);
    await again.start();
    addTearDown(again.stop);

    expect(again.status.value.token, token);
  });

  test('refuses requests without the right token', () async {
    expect(await postPing(url, {}), HttpStatus.forbidden);
    expect(
      await postPing(url, {'Authorization': 'Bearer wrong'}),
      HttpStatus.forbidden,
    );
    // The right token is accepted (ping is answered).
    expect(
      await postPing(url, {'Authorization': 'Bearer $token'}),
      isNot(HttpStatus.forbidden),
    );
  });

  test('refuses requests from web pages (Origin check)', () async {
    expect(
      await postPing(url, {
        'Authorization': 'Bearer $token',
        'Origin': 'https://evil.example',
      }),
      HttpStatus.forbidden,
    );
  });

  test('a new token replaces the old one', () async {
    final old = token;

    await server.regenerateToken();

    final fresh = server.status.value.token!;
    expect(fresh, isNot(old));
    expect(
      await postPing(url, {'Authorization': 'Bearer $old'}),
      HttpStatus.forbidden,
    );
    expect((await AppStorage(storageDir).loadAgentSettings()).token, fresh);
  });

  test('reports a port that is already in use', () async {
    final port = Uri.parse(url).port;
    final second = AgentServer(controller, port: port);

    await second.start();

    expect(second.status.value.state, AgentServerState.failed);
    expect(second.status.value.error, contains('$port'));
  });

  test('the skills for Claude Code only name tools that exist', () async {
    final client = await connect(url, token, McpProtocol.legacy);
    addTearDown(client.close);
    final tools = {
      for (final tool in (await client.listTools()).tools)
        'mcp__easy-chd__${tool.name}',
    };

    final skills = Directory(p.join('assets', 'skills'))
        .listSync()
        .whereType<Directory>()
        .toList();
    expect(skills, isNotEmpty);
    for (final skill in skills) {
      final text = File(p.join(skill.path, 'SKILL.md')).readAsStringSync();
      final named = RegExp(r'mcp__easy-chd__\w+')
          .allMatches(text)
          .map((match) => match.group(0)!)
          .toSet();
      expect(named, isNotEmpty, reason: skill.path);
      expect(tools, containsAll(named), reason: skill.path);
    }
  });

  for (final protocol in [McpProtocol.legacy, McpProtocol.require2026]) {
    test('an MCP client (${protocol.name}) lists and calls the tools',
        () async {
      final client = await connect(url, token, protocol);
      addTearDown(client.close);

      final tools = await client.listTools();
      expect(
        tools.tools.map((tool) => tool.name),
        containsAll([
          'get_status',
          'list_games',
          'open_folder',
          'open_game',
          'set_options',
          'start_conversion',
          'wait_for_run',
          'pause',
          'resume',
          'cancel',
          'get_results',
          'get_history',
        ]),
      );

      final opened = await client.callTool(
        CallToolRequest(
          name: 'open_folder',
          arguments: {'path': gamesDir.path},
        ),
      );
      expect(opened.isError, isFalse);
      final games = jsonDecode(textOf(opened)) as Map<String, dynamic>;
      expect((games['games'] as List).single['name'], 'Game.iso');
      // The window's controller really opened it.
      expect(controller.folder, gamesDir.path);

      final status = await client.callTool(
        const CallToolRequest(name: 'get_status'),
      );
      final decoded = jsonDecode(textOf(status)) as Map<String, dynamic>;
      expect(decoded['phase'], 'ready');
      expect(decoded['canStart'], isTrue);

      final wrong = await client.callTool(
        CallToolRequest(
          name: 'open_folder',
          arguments: {'path': p.join(tempDir.path, 'missing')},
        ),
      );
      expect(wrong.isError, isTrue);
      expect(textOf(wrong), contains('does not exist'));
    });
  }
}
