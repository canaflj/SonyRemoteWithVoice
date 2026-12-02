import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../domain/entities/remote_key.dart';
import '../../domain/entities/tv_device.dart';
import '../../domain/entities/tv_session_state.dart';
import '../../domain/services.dart';
import '../../domain/tv_exception.dart';
import '../platform/secure_transport.dart';
import 'atv_remote_session.dart';
import 'key_codes.dart';
import 'proto/remote_messages.dart';
import 'text_input.dart';
import 'transport_errors.dart';

/// Keeps one paired TV connected and exposes it as remote commands.
///
/// Reconnects with exponential backoff. If the TV is unreachable at its
/// stored address, discovery is used to find it again by name; the pinned
/// certificate then proves it is the same TV before the new address is
/// saved.
class AtvConnectionService implements TvConnectionService, TvRemoteCommandService {
  AtvConnectionService({
    required this._transport,
    required this._repository,
    required this._discovery,
    this._clock = DateTime.now,
    this.backoff = const [
      Duration(seconds: 1),
      Duration(seconds: 2),
      Duration(seconds: 4),
      Duration(seconds: 8),
      Duration(seconds: 15),
      Duration(seconds: 30),
    ],
    this.maxAttempts = 8,
    this.rediscoveryTimeout = const Duration(seconds: 6),
    this.powerConfirmTimeout = const Duration(seconds: 15),
  });

  final SecureTransport _transport;
  final TvDeviceRepository _repository;
  final TvDiscoveryService _discovery;
  final DateTime Function() _clock;

  /// Delay before each retry; the last value repeats.
  final List<Duration> backoff;

  /// Retries before giving up with [ConnectionPhase.failed].
  final int maxAttempts;
  final Duration rediscoveryTimeout;
  final Duration powerConfirmTimeout;

  final StreamController<TvSessionState> _states = StreamController.broadcast();
  TvSessionState _state = const TvSessionState();
  AtvRemoteSession? _session;
  StreamSubscription<RemoteEvent>? _eventSubscription;
  Timer? _retryTimer;
  int _attempt = 0;

  /// Incremented on connect/disconnect so stale async work can bail out.
  int _generation = 0;
  int _imeCounter = 0;
  int _fieldCounter = 0;

  @override
  TvSessionState get state => _state;

  @override
  Stream<TvSessionState> get states => _states.stream;

  void _emit(TvSessionState next) {
    _state = next;
    _states.add(next);
  }

  @override
  Future<void> connect(TvDevice device) async {
    await _teardown();
    final generation = ++_generation;
    _attempt = 0;
    _emit(TvSessionState(device: device, phase: ConnectionPhase.connecting));
    await _tryConnect(generation);
  }

  @override
  Future<void> retry() async {
    final device = _state.device;
    if (device != null) await connect(device);
  }

  @override
  Future<void> disconnect() async {
    _generation++;
    await _teardown();
    _emit(TvSessionState(device: _state.device));
  }

  /// Releases the current session. Fields are cleared synchronously so a
  /// concurrent [connect] never sees a half-torn-down session.
  Future<void> _teardown() async {
    _retryTimer?.cancel();
    _retryTimer = null;
    // Not awaited: cancel on a broadcast stream that is closing may not
    // complete promptly, and nothing depends on it.
    unawaited(_eventSubscription?.cancel());
    _eventSubscription = null;
    final session = _session;
    _session = null;
    await session?.close();
  }

  Future<void> _tryConnect(int generation) async {
    var device = _state.device!;
    try {
      var session = await _openSession(device);
      if (session == null) {
        // Unreachable at the stored address: the TV may have a new DHCP lease.
        // Try each discovered TV; the certificate pin accepts only this one.
        for (final host in await _rediscoverHosts(device)) {
          if (generation != _generation) return;
          final moved = device.copyWith(host: host);
          session = await _openCandidate(moved);
          if (session != null) {
            device = moved;
            break;
          }
        }
      }
      if (generation != _generation) {
        await session?.close();
        return;
      }
      if (session == null) {
        _scheduleRetry(generation, 'TV not reachable');
        return;
      }
      device = device.copyWith(lastConnectedAt: _clock());
      await _repository.save(device);
      _attach(session, generation);
      _attempt = 0;
      _emit(_state.copyWith(device: device, phase: ConnectionPhase.connected, clearDetail: true));
    } on TvException catch (e) {
      if (generation != _generation) return;
      switch (e.kind) {
        case TvErrorKind.notPaired:
          _emit(_state.copyWith(phase: ConnectionPhase.needsPairing, detail: e.detail));
        case TvErrorKind.identityMismatch:
          _emit(_state.copyWith(phase: ConnectionPhase.identityMismatch, detail: e.detail));
        default:
          _scheduleRetry(generation, e.detail ?? e.kind.name);
      }
    }
  }

  /// Returns null when the address did not answer; throws for failures that
  /// retrying cannot fix (not paired, wrong certificate).
  Future<AtvRemoteSession?> _openSession(TvDevice device) async {
    try {
      final connection = await _transport.connect(
        host: device.host,
        port: device.remotePort,
        pinnedSha256: _hexToBytes(device.certificateSha256),
      );
      return await AtvRemoteSession.open(connection);
    } on TransportException catch (e) {
      final error = tvExceptionFromTransport(e);
      if (error.kind == TvErrorKind.notPaired || error.kind == TvErrorKind.identityMismatch) {
        throw error;
      }
      return null;
    }
  }

  /// Hosts of other discovered TVs, same-named ones first. Stops early once a
  /// TV with the stored name appears at a new address.
  Future<List<String>> _rediscoverHosts(TvDevice device) async {
    final byName = <String>{};
    final others = <String>{};
    final deadline = Stopwatch()..start();
    try {
      await for (final list in _discovery.discover().timeout(rediscoveryTimeout)) {
        for (final e in list.where((e) => e.host != device.host)) {
          (e.name == device.name ? byName : others).add(e.host);
        }
        if (byName.isNotEmpty || deadline.elapsed >= rediscoveryTimeout) break;
      }
    } on Object {
      // Timeout or discovery unavailable: use whatever was found.
    }
    return [...byName, ...others.difference(byName)];
  }

  /// Like [_openSession] for a guessed address: a TV that is not ours (pin
  /// mismatch, or it does not know this phone) is skipped, not an error.
  Future<AtvRemoteSession?> _openCandidate(TvDevice device) async {
    try {
      return await _openSession(device);
    } on TvException {
      return null;
    }
  }

  void _attach(AtvRemoteSession session, int generation) {
    _session = session;
    _imeCounter = 0;
    _fieldCounter = 0;
    _eventSubscription = session.events.listen(_onEvent);
    unawaited(
      session.done.then((error) {
        if (generation != _generation || _session != session) return;
        _session = null;
        _scheduleRetry(generation, 'connection lost');
      }),
    );
  }

  void _onEvent(RemoteEvent event) {
    switch (event) {
      case RemotePowerEvent(:final isOn):
        _emit(_state.copyWith(isPoweredOn: isOn));
      case RemoteVolumeEvent(:final level, :final max, :final muted):
        _emit(
          _state.copyWith(
            volume: VolumeState(level: level, max: max, muted: muted),
          ),
        );
      case RemoteCurrentAppEvent(:final packageName):
        if (kDebugMode) debugPrint('[atv] current app: $packageName');
        _emit(_state.copyWith(currentApp: packageName));
      case RemoteImeCountersEvent(:final imeCounter, :final fieldCounter):
        _imeCounter = imeCounter;
        _fieldCounter = fieldCounter;
        _emit(_state.copyWith(textFieldActive: true));
      case RemoteImeShowEvent(:final fieldCounter, :final value):
        _fieldCounter = fieldCounter;
        _emit(_state.copyWith(textFieldActive: true, textFieldValue: value));
      default:
        break;
    }
  }

  void _scheduleRetry(int generation, String reason) {
    _attempt++;
    if (_attempt > maxAttempts) {
      _emit(_state.copyWith(phase: ConnectionPhase.failed, detail: reason));
      return;
    }
    final delay = backoff[(_attempt - 1).clamp(0, backoff.length - 1)];
    _emit(
      _state.copyWith(phase: ConnectionPhase.reconnecting, detail: reason, textFieldActive: false),
    );
    _retryTimer?.cancel();
    _retryTimer = Timer(delay, () {
      if (generation == _generation) unawaited(_tryConnect(generation));
    });
  }

  AtvRemoteSession _requireSession() {
    final session = _session;
    if (session == null || !session.isOpen) {
      throw const TvException(TvErrorKind.notConnected);
    }
    return session;
  }

  Future<void> _sendKey(int code) async {
    try {
      await _requireSession().sendKey(code);
    } on TransportException catch (e) {
      throw tvExceptionFromTransport(e);
    }
  }

  @override
  Future<void> press(RemoteKey key) => _sendKey(androidKeyCodeFor(key));

  @override
  Future<String> setText(String text) async {
    if (!_state.textFieldActive) throw const TvException(TvErrorKind.noTextField);
    final sendable = sanitizeTvText(text);
    try {
      await _requireSession().sendImeText(
        imeCounter: _imeCounter,
        fieldCounter: _fieldCounter,
        text: sendable,
      );
    } on TransportException catch (e) {
      throw tvExceptionFromTransport(e);
    }
    return sendable;
  }

  /// App links are limited to http(s) and market:// so a crafted link cannot
  /// reach other intent schemes on the TV.
  static final RegExp _allowedLink = RegExp(r'^(https://|market://launch\?id=)[\w.\-/?=&%+:]+$');

  @override
  Future<void> launchApp(String link) async {
    if (!_allowedLink.hasMatch(link)) {
      throw const TvException(TvErrorKind.protocol, 'app link not allowed');
    }
    if (kDebugMode) debugPrint('[atv] launch link: $link');
    try {
      await _requireSession().sendAppLink(link);
    } on TransportException catch (e) {
      throw tvExceptionFromTransport(e);
    }
  }

  @override
  Future<PowerResult> powerOn() => _setPower(on: true);

  @override
  Future<PowerResult> powerOff() => _setPower(on: false);

  /// The protocol only offers a POWER toggle, so it is sent only when the
  /// current state is known; success is reported only after the TV confirms.
  Future<PowerResult> _setPower({required bool on}) async {
    if (_session?.isOpen != true) return PowerResult.unreachable;
    final current = _state.isPoweredOn;
    if (current == null) return PowerResult.stateUnknown;
    if (current == on) return PowerResult.alreadyInState;
    final confirmation = states
        .firstWhere((s) => s.isPoweredOn == on)
        .then((_) => PowerResult.confirmed)
        .timeout(powerConfirmTimeout, onTimeout: () => PowerResult.unconfirmed);
    await _sendKey(AndroidKeyCode.power);
    return confirmation;
  }

  Future<void> dispose() async {
    _generation++;
    await _teardown();
    await _states.close();
  }
}

Uint8List _hexToBytes(String hex) => Uint8List.fromList([
  for (var i = 0; i + 1 < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16),
]);
