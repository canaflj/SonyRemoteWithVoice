import 'dart:convert';

import 'package:bravia_remote/data/atv_remote/text_input.dart';
import 'package:bravia_remote/data/persistence/prefs_device_repository.dart';
import 'package:bravia_remote/data/persistence/settings_repository.dart';
import 'package:bravia_remote/domain/endpoint_validation.dart';
import 'package:bravia_remote/domain/entities/app_settings.dart';
import 'package:bravia_remote/domain/entities/tv_device.dart';
import 'package:bravia_remote/domain/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

TvDevice device({String host = '192.168.1.20', String cert = 'ab'}) => TvDevice(
  name: 'BRAVIA',
  host: host,
  pairingPort: 6467,
  remotePort: 6466,
  certificateSha256: cert * 32,
  pairedAt: DateTime.utc(2026, 1, 1),
);

void main() {
  late SharedPreferencesAsync prefs;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    prefs = SharedPreferencesAsync();
  });

  group('device repository', () {
    test('persists, updates and removes paired TVs', () async {
      final repo = PrefsDeviceRepository(prefs);
      await repo.save(device());
      await repo.save(device(host: '192.168.1.30'));
      final reloaded = await PrefsDeviceRepository(prefs).all();
      expect(reloaded.single.host, '192.168.1.30');

      await repo.remove(reloaded.single.id);
      expect(await repo.all(), isEmpty);
    });

    test('drops corrupt or tampered entries instead of crashing', () async {
      await prefs.setString(
        'paired_devices_v1',
        jsonEncode([
          {
            'name': 'evil',
            'host': '8.8.8.8',
            'pairingPort': 6467,
            'remotePort': 6466,
            'certSha256': 'ab' * 32,
            'pairedAt': '2026-01-01T00:00:00Z',
          },
          {
            'name': 'bad cert',
            'host': '192.168.1.5',
            'pairingPort': 6467,
            'remotePort': 6466,
            'certSha256': 'xyz',
            'pairedAt': '2026-01-01T00:00:00Z',
          },
          'garbage',
        ]),
      );
      expect(await PrefsDeviceRepository(prefs).all(), isEmpty);

      await prefs.setString('paired_devices_v1', '{not json');
      expect(await PrefsDeviceRepository(prefs).all(), isEmpty);
    });
  });

  test('settings are clamped to the supported range', () async {
    final repo = SettingsRepository(prefs);
    await repo.save(const AppSettings(touchpadSensitivity: 9, hapticFeedback: false));
    final loaded = await repo.load();
    expect(loaded.touchpadSensitivity, AppSettings.maxSensitivity);
    expect(loaded.hapticFeedback, isFalse);
  });

  group('network input validation', () {
    test('accepts only private and link-local IPv4 hosts', () {
      for (final ok in [
        '10.0.0.5',
        '172.16.4.1',
        '172.31.255.254',
        '192.168.18.10',
        '169.254.3.3',
      ]) {
        expect(isLocalIpv4(ok), isTrue, reason: ok);
      }
      for (final bad in [
        '8.8.8.8',
        '172.32.0.1',
        '192.168.1.0',
        '192.168.1.255',
        '256.1.1.1',
        '192.168.1',
        'tv.local',
        '192.168.01.1x',
        '',
      ]) {
        expect(isLocalIpv4(bad), isFalse, reason: bad);
      }
    });

    test('discovery records are validated and sanitised', () {
      final e = endpointFromDiscovery(
        name: 'Living\u0000 Room TV',
        host: '192.168.1.9',
        port: 6466,
      )!;
      expect(e.name, 'Living Room TV');
      expect(e.pairingPort, 6467);
      expect(endpointFromDiscovery(name: 'x', host: '1.2.3.4', port: 6466), isNull);
      expect(endpointFromDiscovery(name: 'x', host: '192.168.1.9', port: 70000), isNull);
      expect(endpointFromDiscovery(name: 'x', host: '192.168.1.9', port: 65535), isNull);
      expect(endpointFromDiscovery(name: 42, host: '192.168.1.9', port: 6466), isNull);
      expect(sanitizeTvName('a' * 100).length, 63);
    });
  });

  group('keyboard text sanitising', () {
    test('strips control characters but keeps non-Latin text', () {
      expect(sanitizeTvText('héllo\tworld\n'), 'hélloworld');
      expect(sanitizeTvText('Café 東京 😀'), 'Café 東京 😀');
    });

    test('limits length without splitting surrogate pairs', () {
      final text = '${'a' * (maxTvTextLength - 1)}😀';
      final out = sanitizeTvText(text);
      expect(out.length, maxTvTextLength - 1);
    });
  });
}
