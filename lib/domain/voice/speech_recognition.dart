/// Speech-to-text on the phone. Implementations must only record while a
/// [listen] stream is active, and must not store audio.
abstract interface class SpeechRecognitionService {
  /// Asks for microphone permission if not yet granted. Returns whether
  /// recording is allowed.
  Future<bool> ensurePermission();

  /// What is available for [languageTag] (BCP-47, e.g. "en-US", "fil-PH").
  Future<SpeechAvailability> availability(String languageTag);

  /// Asks the system to download the on-device model for [languageTag].
  /// Returns false if the device cannot do this.
  Future<bool> downloadLanguage(String languageTag);

  /// Listens for one utterance. The stream ends after a final result, an
  /// error, or [cancel]. When [allowCloud] is false only on-device
  /// recognition is used, so audio never leaves the phone.
  Stream<SpeechEvent> listen({required String languageTag, required bool allowCloud});

  Future<void> cancel();
}

enum OnDeviceLanguage {
  /// Model installed: recognition works offline.
  installed,

  /// Supported, but the model must be downloaded first.
  downloadable,
  unsupported,

  /// The device cannot report (Android 11 and older).
  unknown,
}

class SpeechAvailability {
  const SpeechAvailability({
    required this.onDevice,
    required this.onDeviceLanguage,
    required this.cloud,
  });

  /// An on-device recogniser exists (Android 12+ with a provider).
  final bool onDevice;
  final OnDeviceLanguage onDeviceLanguage;

  /// A (typically cloud-backed) system recogniser exists.
  final bool cloud;
}

sealed class SpeechEvent {
  const SpeechEvent();
}

/// The microphone is open.
class SpeechListening extends SpeechEvent {
  const SpeechListening();
}

/// Recording stopped; recognition in progress.
class SpeechProcessing extends SpeechEvent {
  const SpeechProcessing();
}

class SpeechPartial extends SpeechEvent {
  const SpeechPartial(this.text);

  final String text;
}

class SpeechFinal extends SpeechEvent {
  const SpeechFinal(this.text);

  final String text;
}

enum SpeechErrorKind {
  noMatch,
  noSpeech,
  permissionDenied,

  /// Neither on-device nor (permitted) cloud recognition is available.
  unavailable,
  languageUnavailable,
  network,
  busy,
  other,
}

class SpeechError extends SpeechEvent {
  const SpeechError(this.kind);

  final SpeechErrorKind kind;
}
