import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/persistence/settings_repository.dart';
import '../domain/entities/app_settings.dart';

class SettingsController extends ChangeNotifier {
  SettingsController(this._repository);

  final SettingsRepository _repository;
  AppSettings _value = const AppSettings();

  AppSettings get value => _value;

  Future<void> load() async {
    _value = await _repository.load();
    notifyListeners();
  }

  Future<void> update(AppSettings next) async {
    _value = next;
    notifyListeners();
    await _repository.save(next);
  }

  void tapFeedback() {
    if (_value.hapticFeedback) HapticFeedback.lightImpact();
  }
}
