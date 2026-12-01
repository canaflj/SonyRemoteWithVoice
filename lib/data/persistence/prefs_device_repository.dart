import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/endpoint_validation.dart';
import '../../domain/entities/tv_device.dart';
import '../../domain/services.dart';

/// Stores the paired-device list as JSON in SharedPreferences.
///
/// Nothing stored here is secret: the TV certificate fingerprint is public
/// information. The credential that matters (this phone's private key) lives
/// only in the Android Keystore.
class PrefsDeviceRepository implements TvDeviceRepository {
  PrefsDeviceRepository(this._prefs);

  final SharedPreferencesAsync _prefs;

  static const String _key = 'paired_devices_v1';

  @override
  Future<List<TvDevice>> all() async {
    final raw = await _prefs.getString(_key);
    if (raw == null) return [];
    try {
      final list = jsonDecode(raw);
      if (list is! List) return [];
      return [
        for (final item in list)
          if (_decode(item) case final TvDevice device) device,
      ]..sort(
        (a, b) => (b.lastConnectedAt ?? b.pairedAt).compareTo(a.lastConnectedAt ?? a.pairedAt),
      );
    } on FormatException {
      return [];
    }
  }

  @override
  Future<void> save(TvDevice device) async {
    final devices = await all();
    devices
      ..removeWhere((d) => d.id == device.id)
      ..add(device);
    await _write(devices);
  }

  @override
  Future<void> remove(String id) async {
    final devices = await all();
    devices.removeWhere((d) => d.id == id);
    await _write(devices);
  }

  Future<void> _write(List<TvDevice> devices) =>
      _prefs.setString(_key, jsonEncode([for (final d in devices) _encode(d)]));

  static Map<String, Object?> _encode(TvDevice d) => {
    'name': d.name,
    'host': d.host,
    'pairingPort': d.pairingPort,
    'remotePort': d.remotePort,
    'certSha256': d.certificateSha256,
    'pairedAt': d.pairedAt.toIso8601String(),
    'lastConnectedAt': d.lastConnectedAt?.toIso8601String(),
  };

  static final RegExp _sha256Hex = RegExp(r'^[0-9a-f]{64}$');

  /// Validates stored data as strictly as network input; a corrupt entry is
  /// dropped rather than crashing the app.
  static TvDevice? _decode(Object? item) {
    if (item is! Map) return null;
    final name = item['name'];
    final host = item['host'];
    final pairingPort = item['pairingPort'];
    final remotePort = item['remotePort'];
    final cert = item['certSha256'];
    final pairedAt = DateTime.tryParse(item['pairedAt'] as String? ?? '');
    final lastConnected = item['lastConnectedAt'];
    if (name is! String ||
        host is! String ||
        !isLocalIpv4(host) ||
        !isValidPort(pairingPort) ||
        !isValidPort(remotePort) ||
        cert is! String ||
        !_sha256Hex.hasMatch(cert) ||
        pairedAt == null) {
      return null;
    }
    return TvDevice(
      name: sanitizeTvName(name),
      host: host,
      pairingPort: pairingPort! as int,
      remotePort: remotePort! as int,
      certificateSha256: cert,
      pairedAt: pairedAt,
      lastConnectedAt: lastConnected is String ? DateTime.tryParse(lastConnected) : null,
    );
  }
}
