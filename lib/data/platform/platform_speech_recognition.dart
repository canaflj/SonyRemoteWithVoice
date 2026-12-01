import 'dart:async';

import 'package:flutter/services.dart';

import '../../domain/voice/speech_recognition.dart';

/// Android SpeechRecognizer via SpeechBridge.kt.
class PlatformSpeechRecognition implements SpeechRecognitionService {
  static const MethodChannel _methods = MethodChannel('bravia_remote/speech');
  static const EventChannel _events = EventChannel('bravia_remote/speech_events');

  @override
  Future<bool> ensurePermission() async =>
      await _methods.invokeMethod<bool>('ensurePermission') ?? false;

  @override
  Future<SpeechAvailability> availability(String languageTag) async {
    final reply = await _methods.invokeMapMethod<String, Object?>('availability', {
      'language': languageTag,
    });
    return SpeechAvailability(
      onDevice: reply?['onDevice'] == true,
      onDeviceLanguage: switch (reply?['language']) {
        'installed' => OnDeviceLanguage.installed,
        'downloadable' => OnDeviceLanguage.downloadable,
        'unsupported' => OnDeviceLanguage.unsupported,
        _ => OnDeviceLanguage.unknown,
      },
      cloud: reply?['cloud'] == true,
    );
  }

  @override
  Future<bool> downloadLanguage(String languageTag) async =>
      await _methods.invokeMethod<bool>('downloadLanguage', {'language': languageTag}) ?? false;

  @override
  Stream<SpeechEvent> listen({required String languageTag, required bool allowCloud}) {
    late final StreamController<SpeechEvent> controller;
    StreamSubscription<dynamic>? native;
    controller = StreamController<SpeechEvent>(
      onListen: () async {
        native = _events.receiveBroadcastStream().listen((raw) {
          // "end": the native session was cancelled.
          if (raw is Map && raw['type'] == 'end') {
            unawaited(controller.close());
            return;
          }
          final event = _decode(raw);
          if (event == null) return;
          controller.add(event);
          if (event is SpeechFinal || event is SpeechError) unawaited(controller.close());
        });
        final availability = await this.availability(languageTag);
        // On-device whenever its model is present; cloud only with consent.
        final onDevice =
            availability.onDevice &&
            (availability.onDeviceLanguage == OnDeviceLanguage.installed ||
                availability.onDeviceLanguage == OnDeviceLanguage.unknown ||
                !allowCloud);
        if (!onDevice && !allowCloud) {
          controller.add(const SpeechError(SpeechErrorKind.unavailable));
          unawaited(controller.close());
          return;
        }
        await _methods.invokeMethod<void>('listen', {
          'language': languageTag,
          'onDevice': onDevice,
        });
      },
      onCancel: () async {
        await native?.cancel();
      },
    );
    return controller.stream;
  }

  @override
  Future<void> cancel() => _methods.invokeMethod<void>('cancel');

  static SpeechEvent? _decode(Object? raw) {
    if (raw is! Map) return null;
    return switch (raw['type']) {
      'listening' => const SpeechListening(),
      'processing' => const SpeechProcessing(),
      'partial' => SpeechPartial(raw['text'] as String? ?? ''),
      'final' => SpeechFinal(raw['text'] as String? ?? ''),
      'error' => SpeechError(switch (raw['kind']) {
        'noMatch' => SpeechErrorKind.noMatch,
        'noSpeech' => SpeechErrorKind.noSpeech,
        'permissionDenied' => SpeechErrorKind.permissionDenied,
        'unavailable' => SpeechErrorKind.unavailable,
        'languageUnavailable' => SpeechErrorKind.languageUnavailable,
        'network' => SpeechErrorKind.network,
        'busy' => SpeechErrorKind.busy,
        _ => SpeechErrorKind.other,
      }),
      _ => null,
    };
  }
}
