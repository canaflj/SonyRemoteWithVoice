import 'package:flutter/material.dart';

import 'app/app_scope.dart';
import 'app/dependencies.dart';
import 'app/theme.dart';
import 'presentation/screens/startup_screen.dart';
import 'presentation/settings_controller.dart';

/// Build with `--dart-define=MOCK_TV=true` to run against an in-memory TV.
const bool _useMockTv = bool.fromEnvironment('MOCK_TV');

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final dependencies = AppDependencies.create(useMockTv: _useMockTv);
  final settings = SettingsController(dependencies.settings);
  runApp(
    AppScope(
      dependencies: dependencies,
      settings: settings,
      child: MaterialApp(
        title: 'BRAVIA Remote',
        debugShowCheckedModeBanner: false,
        theme: buildDarkTheme(),
        darkTheme: buildDarkTheme(),
        themeMode: ThemeMode.dark,
        home: const StartupScreen(),
      ),
    ),
  );
}
