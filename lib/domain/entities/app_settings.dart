/// Speech-recognition languages offered for voice control.
enum VoiceLanguage {
  english('en-US', 'English'),
  filipino('fil-PH', 'Filipino');

  const VoiceLanguage(this.tag, this.label);

  /// BCP-47 tag passed to the recogniser.
  final String tag;
  final String label;

  static VoiceLanguage fromTag(String? tag) =>
      values.firstWhere((l) => l.tag == tag, orElse: () => english);
}

/// User preferences. Plain values only; nothing sensitive.
class AppSettings {
  const AppSettings({
    this.touchpadSensitivity = 1.0,
    this.hapticFeedback = true,
    this.voiceLanguage = VoiceLanguage.english,
    this.allowCloudSpeech = false,
  });

  static const double minSensitivity = 0.5;
  static const double maxSensitivity = 2.0;

  final double touchpadSensitivity;
  final bool hapticFeedback;
  final VoiceLanguage voiceLanguage;

  /// Off by default: when on, a cloud recogniser (e.g. Google) may receive
  /// microphone audio if no on-device model exists for the language.
  final bool allowCloudSpeech;

  AppSettings copyWith({
    double? touchpadSensitivity,
    bool? hapticFeedback,
    VoiceLanguage? voiceLanguage,
    bool? allowCloudSpeech,
  }) => AppSettings(
    touchpadSensitivity: touchpadSensitivity ?? this.touchpadSensitivity,
    hapticFeedback: hapticFeedback ?? this.hapticFeedback,
    voiceLanguage: voiceLanguage ?? this.voiceLanguage,
    allowCloudSpeech: allowCloudSpeech ?? this.allowCloudSpeech,
  );
}
