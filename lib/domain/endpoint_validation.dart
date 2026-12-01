import 'entities/tv_device.dart';

/// Network-input validation for discovery results and manual entry.
///
/// The app only talks to TVs on the local network, so anything that is not a
/// private or link-local IPv4 address is rejected. This prevents a spoofed
/// mDNS record (or a typo) from steering the app to a public host.
bool isLocalIpv4(String host) {
  final parts = host.split('.');
  if (parts.length != 4) return false;
  final octets = <int>[];
  for (final p in parts) {
    if (p.isEmpty || p.length > 3 || !RegExp(r'^\d+$').hasMatch(p)) return false;
    final v = int.parse(p);
    if (v > 255) return false;
    octets.add(v);
  }
  final [a, b, _, d] = octets;
  if (d == 0 || d == 255) return false;
  return a == 10 ||
      (a == 172 && b >= 16 && b <= 31) ||
      (a == 192 && b == 168) ||
      (a == 169 && b == 254);
}

bool isValidPort(Object? port) => port is int && port > 0 && port <= 65535;

/// mDNS instance names are at most 63 bytes; longer values are truncated and
/// control characters stripped before display.
const int _maxNameLength = 63;

String sanitizeTvName(String raw) {
  final cleaned = raw.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '').trim();
  return cleaned.length > _maxNameLength ? cleaned.substring(0, _maxNameLength) : cleaned;
}

/// Builds an endpoint from an untrusted discovery record, or null if invalid.
TvEndpoint? endpointFromDiscovery({Object? name, Object? host, Object? port}) {
  if (name is! String || host is! String || !isLocalIpv4(host) || !isValidPort(port)) {
    return null;
  }
  final remotePort = port! as int;
  // The pairing port (remote + 1) must also be a valid port.
  if (remotePort >= 65535) return null;
  final displayName = sanitizeTvName(name);
  return TvEndpoint(
    name: displayName.isEmpty ? host : displayName,
    host: host,
    remotePort: remotePort,
    // The pairing service listens one port above the remote service.
    pairingPort: remotePort + 1,
  );
}
