import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import 'remote_screen.dart';
import 'welcome_screen.dart';

/// Loads settings and the last-used TV, then routes to Remote or Welcome.
class StartupScreen extends StatefulWidget {
  const StartupScreen({super.key});

  @override
  State<StartupScreen> createState() => _StartupScreenState();
}

class _StartupScreenState extends State<StartupScreen> {
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    unawaited(_start());
  }

  Future<void> _start() async {
    final deps = context.deps;
    await context.settings.load();
    final devices = await deps.devices.all();
    if (!mounted) return;
    if (devices.isEmpty) {
      await Navigator.of(context)
          .pushReplacement(MaterialPageRoute<void>(builder: (_) => const WelcomeScreen()));
      return;
    }
    // Most recently used first; connection proceeds in the background.
    unawaited(deps.connection.connect(devices.first));
    await Navigator.of(context)
        .pushReplacement(MaterialPageRoute<void>(builder: (_) => const RemoteScreen()));
  }

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: CircularProgressIndicator()));
}
