import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'conversion_controller.dart';
import 'ui/home_page.dart';

void main() {
  // Plugins (path_provider, used by init()) need the Flutter engine bindings,
  // and init() starts before runApp(), which would otherwise create them.
  WidgetsFlutterBinding.ensureInitialized();

  final controller = ConversionController();
  // Not awaited on purpose: the window opens right away and updates itself
  // once the settings are loaded and chdman has been looked for.
  unawaited(controller.init());

  runApp(EasyChdApp(controller: controller));
}

class EasyChdApp extends StatelessWidget {
  const EasyChdApp({super.key, required this.controller});

  final ConversionController controller;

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
      home: HomePage(controller: controller),
    );
  }
}
