import 'dart:async';

import 'package:bravia_remote/data/atv_remote/atv_connection_service.dart';
import 'package:bravia_remote/data/atv_remote/atv_pairing_service.dart';
import 'package:bravia_remote/data/atv_remote/atv_remote_session.dart';
import 'package:bravia_remote/data/atv_remote/key_codes.dart';
import 'package:bravia_remote/data/mock/mock_tv.dart';
import 'package:bravia_remote/domain/entities/remote_key.dart';
import 'package:bravia_remote/domain/entities/tv_device.dart';
import 'package:bravia_remote/domain/entities/tv_session_state.dart';
import 'package:bravia_remote/domain/services.dart';
import 'package:bravia_remote/domain/tv_exception.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/in_memory_repository.dart';

const shortBackoff = [Duration(milliseconds: 10)];

Future<TvSessionState> waitFor(
  AtvConnectionService service,
  bool Function(TvSessionState) predicate,
) async {
  if (predicate(service.state)) return service.state;
  return service.states.firstWhere(predicate).timeout(const Duration(seconds: 5));
}

void main() {
  late MockTv tv;
  late MockSecureTransport transport;
  late InMemoryDeviceRepository repository;
  late AtvPairingService pairing;
  late AtvConnectionService connection;

  setUp(() {
    tv = MockTv(pingInterval: const Duration(milliseconds: 50));
    transport = MockSecureTransport([tv]);
    repository = InMemoryDeviceRepository();
    pairing = AtvPairingService(
      transport: transport,
      identity: MockClientIdentity(),
      clientName: 'Test phone',
    );
    connection = AtvConnectionService(
      transport: transport,
      repository: repository,
      discovery: MockDiscoveryService([tv]),
      backoff: shortBackoff,
      maxAttempts: 3,
      rediscoveryTimeout: const Duration(milliseconds: 200),
      powerConfirmTimeout: const Duration(milliseconds: 500),
    );
  });

  tearDown(() => connection.dispose());

  Future<TvDevice> pair() async {
    final session = await pairing.beginPairing(tv.endpoint);
    return session.submitCode(tv.displayedCode!);
  }

  group('pairing handshake', () {
    test('pairs with the code shown on the TV and pins its certificate', () async {
      final session = await pairing.beginPairing(tv.endpoint);
      expect(session.tvName, 'Mock BRAVIA X75H');
      expect(tv.displayedCode, matches(RegExp(r'^[0-9A-F]{6}$')));

      final device = await session.submitCode(tv.displayedCode!);
      expect(device.certificateSha256, tv.certificateSha256);
      expect(device.host, tv.host);
      expect(tv.trusts(transport.clientCertificate), isTrue);
    });

    test('a mistyped code is rejected locally and the user can retry', () async {
      final session = await pairing.beginPairing(tv.endpoint);
      final code = tv.displayedCode!;
      final wrongCheckByte = ((int.parse(code.substring(0, 2), radix: 16) + 1) % 256)
          .toRadixString(16)
          .padLeft(2, '0');
      await expectLater(
        session.submitCode('$wrongCheckByte${code.substring(2)}'),
        throwsA(isA<TvException>().having((e) => e.kind, 'kind', TvErrorKind.invalidCode)),
      );
      expect(tv.trusts(transport.clientCertificate), isFalse);
      await session.submitCode(code);
      expect(tv.trusts(transport.clientCertificate), isTrue);
    });

    test('an unreachable TV reports unreachable', () async {
      tv.reachable = false;
      await expectLater(
        pairing.beginPairing(tv.endpoint),
        throwsA(isA<TvException>().having((e) => e.kind, 'kind', TvErrorKind.unreachable)),
      );
    });
  });

  group('remote connection', () {
    test('connects, tracks TV state and sends keys', () async {
      final device = await pair();
      await connection.connect(device);
      final state = await waitFor(connection, (s) => s.isConnected && s.isPoweredOn != null);
      expect(state.isPoweredOn, isTrue);

      await connection.press(RemoteKey.volumeUp);
      await connection.press(RemoteKey.select);
      final updated = await waitFor(connection, (s) => s.volume?.level == 11);
      expect(updated.volume!.max, MockTv.maxVolume);
      expect(tv.receivedKeys, [AndroidKeyCode.volumeUp, AndroidKeyCode.dpadCenter]);
      expect(repository.devices[device.id]!.lastConnectedAt, isNotNull);
    });

    test('an unpaired phone is told to pair again', () async {
      final device = await pair();
      tv.forgetClients();
      await connection.connect(device);
      expect(connection.state.phase, ConnectionPhase.needsPairing);
    });

    test('a different certificate at the same address is refused', () async {
      final device = await pair();
      final impostor = MockTv(host: tv.host, certificate: transport.clientCertificate);
      final service = AtvConnectionService(
        transport: MockSecureTransport([impostor]),
        repository: repository,
        discovery: MockDiscoveryService([]),
      );
      await service.connect(device);
      expect(service.state.phase, ConnectionPhase.identityMismatch);
      await service.dispose();
    });

    test('reconnects after the connection drops', () async {
      await connection.connect(await pair());
      await waitFor(connection, (s) => s.isConnected);
      tv.dropConnections();
      await waitFor(connection, (s) => s.phase == ConnectionPhase.reconnecting);
      await waitFor(connection, (s) => s.isConnected);
      await connection.press(RemoteKey.home);
      await pumpEventQueue();
      expect(tv.receivedKeys, [AndroidKeyCode.home]);
    });

    test('finds a renamed TV at a new address via its certificate', () async {
      final device = await pair();
      final other = MockTv(
        name: 'Other TV',
        host: '192.168.0.60',
        certificate: transport.clientCertificate,
      );
      transport.tvs.add(other);
      final service = AtvConnectionService(
        transport: transport,
        repository: repository,
        discovery: MockDiscoveryService([other, tv]),
        backoff: shortBackoff,
      );
      tv.host = '192.168.0.88';
      await service.connect(device.copyWith(name: 'Name from pairing ack'));
      final state = await waitFor(service, (s) => s.isConnected);
      expect(state.device!.host, '192.168.0.88');
      await service.dispose();
    });

    test('finds the TV again after its IP address changes', () async {
      final device = await pair();
      tv.host = '192.168.0.77';
      await connection.connect(device);
      final state = await waitFor(connection, (s) => s.isConnected);
      expect(state.device!.host, '192.168.0.77');
      expect(repository.devices[device.id]!.host, '192.168.0.77');
    });

    test('gives up after the retry budget and can be retried manually', () async {
      final device = await pair();
      tv.reachable = false;
      await connection.connect(device);
      await waitFor(connection, (s) => s.phase == ConnectionPhase.failed);
      tv.reachable = true;
      await connection.retry();
      await waitFor(connection, (s) => s.isConnected);
    });

    test('commands fail clearly when not connected', () async {
      await expectLater(
        connection.press(RemoteKey.home),
        throwsA(isA<TvException>().having((e) => e.kind, 'kind', TvErrorKind.notConnected)),
      );
    });
  });

  group('power', () {
    test('power off is confirmed by the TV, and repeated requests do nothing', () async {
      await connection.connect(await pair());
      await waitFor(connection, (s) => s.isPoweredOn == true);
      expect(await connection.powerOff(), PowerResult.confirmed);
      expect(tv.isOn, isFalse);
      expect(await connection.powerOff(), PowerResult.alreadyInState);
      expect(await connection.powerOn(), PowerResult.confirmed);
      expect(tv.receivedKeys.where((k) => k == AndroidKeyCode.power).length, 2);
    });

    test('power on without a network connection is reported as unreachable', () async {
      expect(await connection.powerOn(), PowerResult.unreachable);
    });
  });

  group('keyboard', () {
    test('text is only sent while a TV text field is focused', () async {
      await connection.connect(await pair());
      await waitFor(connection, (s) => s.isConnected);
      await expectLater(
        connection.setText('abc'),
        throwsA(isA<TvException>().having((e) => e.kind, 'kind', TvErrorKind.noTextField)),
      );
      tv.focusTextField();
      await waitFor(connection, (s) => s.textFieldActive);
      final sent = await connection.setText('Sony\nX75H\u0007');
      expect(sent, 'SonyX75H');
      await pumpEventQueue();
      expect(tv.lastImeText, 'SonyX75H');
    });
  });

  test('the session ends when the TV stops pinging', () async {
    final silentTv = MockTv(pingInterval: const Duration(hours: 1));
    final silentTransport = MockSecureTransport([silentTv]);
    final session = await AtvPairingService(
      transport: silentTransport,
      identity: MockClientIdentity(),
      clientName: 'x',
    ).beginPairing(silentTv.endpoint);
    await session.submitCode(silentTv.displayedCode!);
    final connection = await silentTransport.connect(
      host: silentTv.host,
      port: silentTv.endpoint.remotePort,
    );
    final remote = await AtvRemoteSession.open(
      connection,
      silenceTimeout: const Duration(milliseconds: 200),
    );
    final error = await remote.done.timeout(const Duration(seconds: 2));
    expect(error, isNotNull);
    unawaited(remote.close());
  });
}
