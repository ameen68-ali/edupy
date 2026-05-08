import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'screens/home_screen.dart';
import 'services/platform_channel.dart';
import 'services/settings_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SettingsService.load();
  final baseDir = await getApplicationDocumentsDirectory();
  await PlatformChannel.setBaseDir(baseDir.path);
  runApp(const EduPyApp());
}

class EduPyApp extends StatelessWidget {
  const EduPyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: SettingsService.instance,
      builder: (context, _) {
        final themeMode = SettingsService.instance.themeMode;
        return MaterialApp(
          title: 'EduPy',
          themeMode: themeMode,
          theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.teal),
          darkTheme: ThemeData(
            useMaterial3: true,
            brightness: Brightness.dark,
            colorSchemeSeed: Colors.teal,
          ),
          home: const HomeScreen(),
        );
      },
    );
  }
}
