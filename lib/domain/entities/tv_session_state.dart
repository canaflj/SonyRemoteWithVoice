import 'tv_device.dart';

enum ConnectionPhase {
  /// No device selected or the user disconnected.
  idle,
  connecting,
  connected,

  /// Connection dropped; retrying with backoff.
  reconnecting,

  /// The TV no longer accepts this phone's certificate; pair again.
  needsPairing,

  /// The device at the stored address presented a different certificate.
  /// This is either a different TV or an impersonation attempt; never
  /// retried automatically.
  identityMismatch,

  /// Retries exhausted; the user can retry manually.
  failed,
}

class VolumeState {
  const VolumeState({required this.level, required this.max, required this.muted});

  final int level;
  final int max;
  final bool muted;
}

/// Snapshot of the active connection and what the TV last reported.
class TvSessionState {
  const TvSessionState({
    this.device,
    this.phase = ConnectionPhase.idle,
    this.isPoweredOn,
    this.volume,
    this.currentApp,
    this.textFieldActive = false,
    this.textFieldValue = '',
    this.detail,
  });

  final TvDevice? device;
  final ConnectionPhase phase;

  /// Null until the TV reports its power state.
  final bool? isPoweredOn;
  final VolumeState? volume;
  final String? currentApp;

  /// True while a text field on the TV has keyboard focus.
  final bool textFieldActive;
  final String textFieldValue;

  /// Human-readable reason for [ConnectionPhase.failed] / reconnecting.
  final String? detail;

  bool get isConnected => phase == ConnectionPhase.connected;

  TvSessionState copyWith({
    TvDevice? device,
    ConnectionPhase? phase,
    bool? isPoweredOn,
    VolumeState? volume,
    String? currentApp,
    bool? textFieldActive,
    String? textFieldValue,
    String? detail,
    bool clearDetail = false,
  }) => TvSessionState(
    device: device ?? this.device,
    phase: phase ?? this.phase,
    isPoweredOn: isPoweredOn ?? this.isPoweredOn,
    volume: volume ?? this.volume,
    currentApp: currentApp ?? this.currentApp,
    textFieldActive: textFieldActive ?? this.textFieldActive,
    textFieldValue: textFieldValue ?? this.textFieldValue,
    detail: clearDetail ? null : (detail ?? this.detail),
  );
}
