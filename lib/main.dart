// Easy CHD's entry point: creates the controller (the screen's state) and
// the agent server, starts loading the settings, and opens the window.
// How the pieces fit together: docs/architecture.md.

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'agent/agent_server.dart';
import 'conversion_controller.dart';
import 'ui/home_page.dart';

void main() {
  // Plugins (path_provider, used by init()) need the Flutter engine bindings,
  // and init() starts before runApp(), which would otherwise create them.
  WidgetsFlutterBinding.ensureInitialized();

  final controller = ConversionController();
  final agentServer = AgentServer(controller);
  // Not awaited on purpose: the window opens right away and updates itself
  // once the settings are loaded and chdman has been looked for. The agent
  // server starts after that: it keeps its token in the settings.
  unawaited(controller.init().then((_) => agentServer.start()));

  runApp(EasyChdApp(controller: controller, agentServer: agentServer));
}

/// The app: the theme (dark, teal) and the home page.
class EasyChdApp extends StatelessWidget {
  const EasyChdApp({super.key, required this.controller, this.agentServer});

  /// The screen's state, shared by the window and the agents.
  final ConversionController controller;

  /// Lets AI agents control the app (see lib/agent/). Null in tests.
  final AgentServer? agentServer;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Easy CHD',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.teal,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: HomePage(controller: controller, agentServer: agentServer),
    );
  }
}
