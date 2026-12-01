import 'package:flutter/material.dart';

/// Dark-first theme with large touch targets and no decorative motion.
ThemeData buildDarkTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: const Color(0xFF3D7BFF),
    brightness: Brightness.dark,
  );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: const Color(0xFF0E0F12),
    useMaterial3: true,
    // Remote screens should appear instantly; no page-transition motion.
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: _NoTransitionsBuilder()},
    ),
    splashFactory: InkRipple.splashFactory,
    visualDensity: VisualDensity.standard,
  );
}

/// Minimum size for remote buttons, above the 48dp accessibility minimum.
const double remoteButtonSize = 64;

class _NoTransitionsBuilder extends PageTransitionsBuilder {
  const _NoTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}
