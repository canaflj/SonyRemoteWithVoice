import 'package:shared_preferences/shared_preferences.dart';

import '../data/atv_remote/atv_connection_service.dart';
import '../data/atv_remote/atv_pairing_service.dart';
import '../data/mock/mock_tv.dart';
import '../data/persistence/prefs_device_repository.dart';
import '../data/persistence/settings_repository.dart';
import '../data/platform/platform_channels.dart';
import '../data/platform/platform_speech_recognition.dart';
import '../data/platform/secure_transport.dart';
import '../domain/services.dart';
import '../domain/voice/speech_recognition.dart';

/// Composition root: the only place that knows concrete implementations.
/// The UI receives domain interfaces only.
class AppDependencies {
  AppDependencies._({
    required this.discovery,
    required this.pairing,
    required this.connection,
    required this.commands,
    required this.devices,
    required this.settings,
    required this.speech,
    required this._identity,
    required this.isMockTv,
  });

  /// Builds the real Android TV Remote stack, or an in-memory mock TV when
  /// the app is built with `--dart-define=MOCK_TV=true`.
  factory AppDependencies.create({required bool useMockTv}) {
    final prefs = SharedPreferencesAsync();
    final devices = PrefsDeviceRepository(prefs);
    final SecureTransport transport;
    final ClientIdentity identity;
    final TvDiscoveryService discovery;
    if (useMockTv) {
      // Fixed nonce: the mock TV always shows code 40BEEF.
      final tv = MockTv(fixedNonce: const [0xbe, 0xef]);
      transport = MockSecureTransport([tv]);
      identity = MockClientIdentity();
      discovery = MockDiscoveryService([tv]);
    } else {
      transport = PlatformSecureTransport();
      identity = PlatformClientIdentity();
      discovery = NsdDiscoveryService();
    }
    final connection = AtvConnectionService(
      transport: transport,
      repository: devices,
      discovery: discovery,
    );
    return AppDependencies._(
      discovery: discovery,
      pairing: AtvPairingService(
        transport: transport,
        identity: identity,
        clientName: 'BRAVIA Remote',
      ),
      connection: connection,
      commands: connection,
      devices: devices,
      settings: SettingsRepository(prefs),
      // The phone's real recogniser is used even with the mock TV.
      speech: PlatformSpeechRecognition(),
      identity: identity,
      isMockTv: useMockTv,
    );
  }

  final TvDiscoveryService discovery;
  final TvPairingService pairing;
  final TvConnectionService connection;
  final TvRemoteCommandService commands;
  final TvDeviceRepository devices;
  final SettingsRepository settings;
  final SpeechRecognitionService speech;
  final ClientIdentity _identity;
  final bool isMockTv;

  /// Destroys this phone's key pair and every pairing. TVs keep a record of
  /// the old certificate until reset on the TV side, but it can no longer be
  /// used because the private key is gone.
  Future<void> forgetAllPairings() async {
    await connection.disconnect();
    for (final device in await devices.all()) {
      await devices.remove(device.id);
    }
    await _identity.reset();
  }
}
