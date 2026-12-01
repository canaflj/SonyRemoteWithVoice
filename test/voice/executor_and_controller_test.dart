import 'dart:async';

import 'package:bravia_remote/data/atv_remote/atv_connection_service.dart';
import 'package:bravia_remote/data/atv_remote/atv_pairing_service.dart';
import 'package:bravia_remote/data/atv_remote/key_codes.dart';
import 'package:bravia_remote/data/mock/mock_tv.dart';
import 'package:bravia_remote/domain/entities/app_settings.dart';
import 'package:bravia_remote/domain/entities/tv_session_state.dart';
import 'package:bravia_remote/domain/voice/rule_interpreter.dart';
import 'package:bravia_remote/domain/voice/speech_recognition.dart';
import 'package:bravia_remote/domain/voice/tv_app.dart';
import 'package:bravia_remote/domain/voice/voice_command_executor.dart';
import 'package:bravia_remote/domain/voice/voice_intent.dart';
import 'package:bravia_remote/presentation/voice/voice_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/in_memory_repository.dart';

/// Scripted recogniser: emits the given events for each listen().
class FakeSpeech implements SpeechRecognitionService {
  FakeSpeech(this.script, {this.permission = true, this.onDevice = true});

  final List<SpeechEvent> script;
  final bool permission;
  final bool onDevice;
  int listens = 0;
  bool cancelled = false;
  bool? lastAllowCloud;

  @override
  Future<bool> ensurePermission() async => permission;

  @override
  Future<SpeechAvailability> availability(String languageTag) async => SpeechAvailability(
    onDevice: onDevice,
    onDeviceLanguage: onDevice ? OnDeviceLanguage.installed : OnDeviceLanguage.unsupported,
    cloud: true,
  );

  @override
  Future<bool> downloadLanguage(String languageTag) async => true;

  @override
  Stream<SpeechEvent> listen({required String languageTag, required bool allowCloud}) {
    listens++;
    lastAllowCloud = allowCloud;
    return Stream.fromIterable(script);
  }

  @override
  Future<void> cancel() async => cancelled = true;
}

TvApp app(String id) => tvAppRegistry.firstWhere((a) => a.id == id);

void main() {
  late MockTv tv;
  late AtvConnectionService connection;
  late VoiceCommandExecutor executor;

  setUp(() async {
    tv = MockTv(pingInterval: const Duration(milliseconds: 50));
    final transport = MockSecureTransport([tv]);
    final session = await AtvPairingService(
      transport: transport,
      identity: MockClientIdentity(),
      clientName: 'test',
    ).beginPairing(tv.endpoint);
    final device = await session.submitCode(tv.displayedCode!);
    connection = AtvConnectionService(
      transport: transport,
      repository: InMemoryDeviceRepository(),
      discovery: MockDiscoveryService([tv]),
      powerConfirmTimeout: const Duration(milliseconds: 500),
    );
    await connection.connect(device);
    await connection.states
        .firstWhere((s) => s.isConnected && s.volume != null && s.isPoweredOn != null)
        .timeout(const Duration(seconds: 5));
    executor = VoiceCommandExecutor(
      commands: connection,
      connection: connection,
      appLaunchTimeout: const Duration(milliseconds: 500),
      keyRepeatDelay: Duration.zero,
    );
  });

  tearDown(() => connection.dispose());

  group('executor', () {
    test('volume steps press the key that many times', () async {
      final outcome = await executor.execute(const VolumeUpIntent(4));
      await pumpEventQueue();
      expect(outcome.success, isTrue);
      expect(tv.receivedKeys, List.filled(4, AndroidKeyCode.volumeUp));
    });

    test('play and pause use discrete keys', () async {
      await executor.execute(const PlayIntent());
      await executor.execute(const PauseIntent());
      await pumpEventQueue();
      expect(tv.receivedKeys, [AndroidKeyCode.mediaPlay, AndroidKeyCode.mediaPause]);
    });

    test('mute and unmute only toggle when the TV state requires it', () async {
      expect((await executor.execute(const UnmuteIntent())).message, 'Sound is already on.');
      expect(tv.receivedKeys, isEmpty);
      expect((await executor.execute(const MuteIntent())).success, isTrue);
      await connection.states.firstWhere((s) => s.volume?.muted == true);
      expect((await executor.execute(const MuteIntent())).message, 'Already muted.');
      expect(tv.receivedKeys, [AndroidKeyCode.volumeMute]);
    });

    test('opening an app is confirmed by the TV reporting it in front', () async {
      final outcome = await executor.execute(OpenAppIntent(app('youtube')));
      expect(outcome.success, isTrue);
      expect(outcome.message, 'Opened YouTube');
      expect(tv.launchedLinks, ['https://www.youtube.com']);
      final again = await executor.execute(OpenAppIntent(app('youtube')));
      expect(again.message, 'YouTube is already open.');
    });

    test('an app the TV does not open is reported, not claimed', () async {
      final outcome = await executor.execute(OpenAppIntent(app('kodi')));
      expect(outcome.success, isFalse);
      expect(outcome.message, contains('may not be installed'));
    });

    test('search types into a focused TV field and presses Enter', () async {
      expect((await executor.execute(const SearchIntent('cats'))).success, isFalse);
      tv.focusTextField();
      await connection.states.firstWhere((s) => s.textFieldActive);
      final outcome = await executor.execute(const SearchIntent('cats'));
      await pumpEventQueue();
      expect(outcome.success, isTrue);
      expect(tv.lastImeText, 'cats');
      expect(tv.receivedKeys.last, AndroidKeyCode.enter);
    });

    test(
      'search while YouTube is in front uses its search link without a detected field',
      () async {
        tv.showApp('com.google.android.youtube.tv');
        await connection.states.firstWhere((s) => s.currentApp == 'com.google.android.youtube.tv');
        final outcome = await executor.execute(const SearchIntent('IBM'));
        expect(outcome.success, isTrue);
        expect(outcome.message, 'Asked YouTube to search for "IBM"');
        await pumpEventQueue();
        expect(tv.launchedLinks.single, 'https://www.youtube.com/results?search_query=IBM');
      },
    );

    test('search in YouTube opens its results link', () async {
      final outcome = await executor.execute(SearchIntent('adobo recipe', app: app('youtube')));
      expect(outcome.success, isTrue);
      expect(tv.launchedLinks.single, 'https://www.youtube.com/results?search_query=adobo+recipe');
    });

    test('power off goes through the confirmed power path', () async {
      final outcome = await executor.execute(const PowerOffIntent());
      expect(outcome.message, 'TV turned off.');
      expect(tv.isOn, isFalse);
    });

    test('nothing is sent when disconnected', () async {
      await connection.disconnect();
      final outcome = await executor.execute(const HomeIntent());
      expect(outcome.success, isFalse);
      expect(tv.receivedKeys, isEmpty);
    });

    test('app links outside the allowlisted schemes are refused', () async {
      await expectLater(connection.launchApp('intent://evil#Intent;end'), throwsA(anything));
      await expectLater(connection.launchApp('http://example.com'), throwsA(anything));
      expect(tv.launchedLinks, isEmpty);
    });
  });

  group('voice controller', () {
    VoiceController controller(FakeSpeech speech, {AppSettings settings = const AppSettings()}) =>
        VoiceController(
          speech: speech,
          interpreter: const RuleBasedInterpreter(),
          executor: executor,
          settings: () => settings,
        );

    Future<void> settle(VoiceController c) async {
      for (
        var i = 0;
        i < 50 && c.phase != VoicePhase.done && c.phase != VoicePhase.confirming;
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }

    test('hears, shows the transcript and executes', () async {
      final c = controller(
        FakeSpeech([
          const SpeechListening(),
          const SpeechPartial('make it'),
          const SpeechFinal('make it louder'),
        ]),
      );
      await c.start();
      await settle(c);
      expect(c.transcript, 'make it louder');
      expect(c.phase, VoicePhase.done);
      expect(c.success, isTrue);
      expect(c.message, 'Volume up ×$defaultVolumeSteps');
    });

    test('power off waits for confirmation and can be declined', () async {
      final c = controller(FakeSpeech([const SpeechFinal('turn off the tv')]));
      await c.start();
      await settle(c);
      expect(c.phase, VoicePhase.confirming);
      c.decline();
      expect(tv.isOn, isTrue);
      expect(tv.receivedKeys, isEmpty);
    });

    test('confirmed power off is executed', () async {
      final c = controller(FakeSpeech([const SpeechFinal('turn off the tv')]));
      await c.start();
      await settle(c);
      await c.confirm();
      expect(tv.isOn, isFalse);
    });

    test('unknown speech is not executed', () async {
      final c = controller(FakeSpeech([const SpeechFinal('the tv is too loud')]));
      await c.start();
      await settle(c);
      expect(c.success, isFalse);
      expect(tv.receivedKeys, isEmpty);
    });

    test('denied microphone permission never starts listening', () async {
      final speech = FakeSpeech([], permission: false);
      final c = controller(speech);
      await c.start();
      expect(speech.listens, 0);
      expect(c.message, contains('Microphone permission'));
    });

    test('without on-device recognition, cloud is not used unless allowed', () async {
      final speech = FakeSpeech([], onDevice: false);
      await controller(speech).start();
      expect(speech.listens, 0);

      final allowed = FakeSpeech([const SpeechFinal('home')], onDevice: false);
      await controller(allowed, settings: const AppSettings(allowCloudSpeech: true)).start();
      expect(allowed.listens, 1);
      expect(allowed.lastAllowCloud, isTrue);
    });

    test('a missing language model offers a download', () async {
      final c = controller(FakeSpeech([const SpeechError(SpeechErrorKind.languageUnavailable)]));
      await c.start();
      await settle(c);
      expect(c.canDownloadLanguage, isTrue);
    });
  });

  test('connection state is unaffected by a voice session', () {
    expect(connection.state.phase, ConnectionPhase.connected);
  });
}
