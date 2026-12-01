import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../domain/entities/app_settings.dart';
import '../../domain/voice/rule_interpreter.dart';
import '../../domain/voice/speech_recognition.dart';
import '../../domain/voice/tv_app.dart';
import '../../domain/voice/voice_command_executor.dart';
import '../../domain/voice/voice_intent.dart';

enum VoicePhase {
  idle,
  preparing,
  listening,
  processing,

  /// A disruptive intent is waiting for the user to confirm.
  confirming,
  executing,
  done,
}

/// One voice interaction: listen → interpret → (confirm) → execute.
class VoiceController extends ChangeNotifier {
  VoiceController({
    required this._speech,
    required this._interpreter,
    required this._executor,
    required this._settings,
  });

  final SpeechRecognitionService _speech;
  final IntentInterpreter _interpreter;
  final VoiceCommandExecutor _executor;
  final AppSettings Function() _settings;

  VoicePhase phase = VoicePhase.idle;

  /// What the recogniser heard (partial while listening, then final).
  String transcript = '';

  /// Result or error shown to the user.
  String? message;
  bool success = false;
  VoiceIntent? pending;

  /// Offer to download the on-device language model.
  bool canDownloadLanguage = false;

  StreamSubscription<SpeechEvent>? _listening;

  void _set(VoicePhase next) {
    phase = next;
    notifyListeners();
  }

  void _finish(String text, {required bool ok, bool offerDownload = false}) {
    message = text;
    success = ok;
    canDownloadLanguage = offerDownload;
    _set(VoicePhase.done);
  }

  Future<void> start() async {
    await _listening?.cancel();
    transcript = '';
    message = null;
    pending = null;
    canDownloadLanguage = false;
    _set(VoicePhase.preparing);
    if (!await _speech.ensurePermission()) {
      return _finish('Microphone permission is needed for voice control.', ok: false);
    }
    final settings = _settings();
    final language = settings.voiceLanguage;
    final availability = await _speech.availability(language.tag);
    if (!availability.onDevice && !(settings.allowCloudSpeech && availability.cloud)) {
      return _finish(
        'Offline speech recognition is not available on this phone. You can allow cloud '
        'recognition in Settings.',
        ok: false,
      );
    }
    _listening = _speech
        .listen(languageTag: language.tag, allowCloud: settings.allowCloudSpeech)
        .listen(_onSpeech, onDone: _onSpeechDone);
  }

  void _onSpeech(SpeechEvent event) {
    switch (event) {
      case SpeechListening():
        _set(VoicePhase.listening);
      case SpeechProcessing():
        _set(VoicePhase.processing);
      case SpeechPartial(:final text):
        transcript = text;
        notifyListeners();
      case SpeechFinal(:final text):
        transcript = text;
        unawaited(_interpret(text));
      case SpeechError(:final kind):
        final language = _settings().voiceLanguage;
        _finish(
          _speechError(kind, language),
          ok: false,
          offerDownload: kind == SpeechErrorKind.languageUnavailable,
        );
    }
  }

  void _onSpeechDone() {
    // Stream closed without a result (cancelled on the native side).
    if (phase == VoicePhase.listening || phase == VoicePhase.preparing) {
      _set(VoicePhase.idle);
    }
  }

  Future<void> _interpret(String text) async {
    switch (_interpreter.interpret(text)) {
      case Recognized(:final intent) when intent.needsConfirmation:
        pending = intent;
        _set(VoicePhase.confirming);
      case Recognized(:final intent):
        await _execute(intent);
      case Ambiguous(:final candidates):
        _finish(
          'That sounded like more than one command '
          '(${candidates.map((c) => c.description).join(', ')}). Please say one at a time.',
          ok: false,
        );
      case UnknownApp(:final spokenName):
        _finish(
          'I don\'t know an app called "$spokenName". I can open: '
          '${tvAppRegistry.map((a) => a.displayName).join(', ')}.',
          ok: false,
        );
      case NotUnderstood():
        _finish(
          'Sorry, I didn\'t understand. Try "volume up", "pause", "open YouTube" or '
          '"search for …".',
          ok: false,
        );
    }
  }

  Future<void> _execute(VoiceIntent intent) async {
    message = intent.description;
    _set(VoicePhase.executing);
    final outcome = await _executor.execute(intent);
    _finish(outcome.message, ok: outcome.success);
  }

  Future<void> confirm() async {
    final intent = pending;
    pending = null;
    if (intent != null) await _execute(intent);
  }

  void decline() {
    pending = null;
    _finish('Cancelled.', ok: true);
  }

  Future<void> cancel() async {
    await _listening?.cancel();
    _listening = null;
    if (phase == VoicePhase.listening ||
        phase == VoicePhase.processing ||
        phase == VoicePhase.preparing) {
      await _speech.cancel();
    }
    pending = null;
    _set(VoicePhase.idle);
  }

  Future<void> downloadLanguage() async {
    final language = _settings().voiceLanguage;
    final started = await _speech.downloadLanguage(language.tag);
    _finish(
      started
          ? 'Downloading the ${language.label} speech model. Try again when it finishes.'
          : 'This phone cannot download an offline ${language.label} model. '
                'You can allow cloud recognition in Settings.',
      ok: started,
    );
  }

  static String _speechError(SpeechErrorKind kind, VoiceLanguage language) => switch (kind) {
    SpeechErrorKind.noMatch => 'I didn\'t catch that. Please try again.',
    SpeechErrorKind.noSpeech => 'I didn\'t hear anything.',
    SpeechErrorKind.permissionDenied => 'Microphone permission is needed for voice control.',
    SpeechErrorKind.unavailable =>
      'Speech recognition is not available. You can allow cloud recognition in Settings.',
    SpeechErrorKind.languageUnavailable =>
      'The offline ${language.label} speech model is not installed.',
    SpeechErrorKind.network => 'Cloud speech recognition needs an internet connection.',
    SpeechErrorKind.busy => 'The speech recogniser is busy. Try again.',
    SpeechErrorKind.other => 'Speech recognition failed. Try again.',
  };

  @override
  void dispose() {
    unawaited(_listening?.cancel());
    super.dispose();
  }
}
