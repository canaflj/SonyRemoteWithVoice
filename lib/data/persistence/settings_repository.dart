import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/entities/app_settings.dart';

class SettingsRepository {
  SettingsRepository(this._prefs);

  final SharedPreferencesAsync _prefs;

  static const String _sensitivityKey = 'touchpad_sensitivity';
  static const String _hapticsKey = 'haptic_feedback';
  static const String _voiceLanguageKey = 'voice_language';
  static const String _cloudSpeechKey = 'allow_cloud_speech';

  Future<AppSettings> load() async {
    const defaults = AppSettings();
    final sensitivity = await _prefs.getDouble(_sensitivityKey);
    return AppSettings(
      touchpadSensitivity: (sensitivity ?? defaults.touchpadSensitivity).clamp(
        AppSettings.minSensitivity,
        AppSettings.maxSensitivity,
      ),
      hapticFeedback: await _prefs.getBool(_hapticsKey) ?? defaults.hapticFeedback,
      voiceLanguage: VoiceLanguage.fromTag(await _prefs.getString(_voiceLanguageKey)),
      allowCloudSpeech: await _prefs.getBool(_cloudSpeechKey) ?? defaults.allowCloudSpeech,
    );
  }

  Future<void> save(AppSettings settings) async {
    await _prefs.setDouble(_sensitivityKey, settings.touchpadSensitivity);
    await _prefs.setBool(_hapticsKey, settings.hapticFeedback);
    await _prefs.setString(_voiceLanguageKey, settings.voiceLanguage.tag);
    await _prefs.setBool(_cloudSpeechKey, settings.allowCloudSpeech);
  }
}
