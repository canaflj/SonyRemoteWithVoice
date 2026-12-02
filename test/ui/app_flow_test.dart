import 'dart:async';

import 'package:bravia_remote/app/app_scope.dart';
import 'package:bravia_remote/app/dependencies.dart';
import 'package:bravia_remote/app/theme.dart';
import 'package:bravia_remote/domain/entities/tv_session_state.dart';
import 'package:bravia_remote/presentation/screens/startup_screen.dart';
import 'package:bravia_remote/presentation/settings_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// Pumps in small steps so chains of async protocol messages complete.
Future<void> pumpFor(WidgetTester tester, Duration total) async {
  const step = Duration(milliseconds: 50);
  for (var t = Duration.zero; t < total; t += step) {
    await tester.pump(step);
  }
}

void main() {
  testWidgets('first run: discover, pair with code, use the remote', (tester) async {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    // A typical phone screen (393 x 873 logical pixels), so the whole remote fits.
    tester.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final deps = AppDependencies.create(useMockTv: true);
    await tester.pumpWidget(
      AppScope(
        dependencies: deps,
        settings: SettingsController(deps.settings),
        child: MaterialApp(theme: buildDarkTheme(), home: const StartupScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Find my TV'), findsOneWidget);
    await tester.tap(find.text('Find my TV'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Mock BRAVIA X75H'));
    await tester.pumpAndSettle();
    expect(find.text('Enter the code shown on your TV'), findsOneWidget);

    // A wrong code is rejected without leaving the screen.
    await tester.enterText(find.byType(TextField), '41beef');
    await tester.pumpAndSettle();
    expect(find.text('That code does not match the one on the TV.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '40beef');
    // The remote screen keeps live timers (TV ping watchdog), so pump for a
    // fixed time instead of waiting for the tree to settle.
    await pumpFor(tester, const Duration(seconds: 1));

    expect(find.byTooltip('Volume up'), findsOneWidget);
    expect(deps.connection.state.phase, ConnectionPhase.connected);
    expect(find.text('Connected'), findsOneWidget);

    await tester.tap(find.byTooltip('Volume up'));
    await pumpFor(tester, const Duration(seconds: 1));
    expect(find.text('Volume 11'), findsOneWidget);

    // App shortcut: opens Netflix and confirms it from the TV's report.
    await tester.tap(find.byTooltip('Open Netflix'));
    await pumpFor(tester, const Duration(seconds: 1));
    expect(find.text('Opened Netflix'), findsOneWidget);

    // Futures only complete while the fake clock is pumped.
    final saved = deps.devices.all();
    await tester.pump();
    expect((await saved).single.name, 'Mock BRAVIA X75H');

    // Stop timers (ping/watchdog) before the test ends.
    unawaited(deps.connection.disconnect());
    await pumpFor(tester, const Duration(seconds: 1));
    expect(deps.connection.state.phase, ConnectionPhase.idle);
  });
}
