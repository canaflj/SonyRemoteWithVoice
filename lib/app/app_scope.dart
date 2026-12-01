import 'package:flutter/widgets.dart';

import '../presentation/settings_controller.dart';
import 'dependencies.dart';

/// Makes dependencies and settings available to the widget tree.
class AppScope extends InheritedWidget {
  const AppScope({
    super.key,
    required this.dependencies,
    required this.settings,
    required super.child,
  });

  final AppDependencies dependencies;
  final SettingsController settings;

  static AppScope of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope missing above $context');
    return scope!;
  }

  @override
  bool updateShouldNotify(AppScope oldWidget) =>
      dependencies != oldWidget.dependencies || settings != oldWidget.settings;
}

extension AppScopeContext on BuildContext {
  AppDependencies get deps => AppScope.of(this).dependencies;
  SettingsController get settings => AppScope.of(this).settings;
}
