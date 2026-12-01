import 'dart:async';
import 'dart:typed_data';

import 'package:bravia_remote/data/atv_remote/framing.dart';
import 'package:bravia_remote/data/atv_remote/proto/pairing_messages.dart';
import 'package:bravia_remote/data/atv_remote/proto/proto_wire.dart';
import 'package:bravia_remote/data/atv_remote/proto/remote_messages.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List bytes(List<int> b) => Uint8List.fromList(b);

void main() {
  group('protobuf wire codec', () {
    test('encodes varints per the protobuf spec', () {
      final w = ProtoWriter()..writeInt(1, 300);
      expect(w.takeBytes(), [0x08, 0xac, 0x02]);
    });

    test('encodes negative int32 as 10-byte two\'s complement', () {
      final w = ProtoWriter()..writeInt(1, -1);
      final out = w.takeBytes();
      expect(out.length, 11);
      expect(ProtoFields.decode(out).int32(1), -1);
    });

    test('round-trips nested messages and strings', () {
      final msg = RawProtoMessage(
        (w) => w
          ..writeString(2, 'héllo')
          ..writeMessage(3, RawProtoMessage((n) => n.writeInt(1, 42))),
      );
      final f = ProtoFields.decode(msg.toBytes());
      expect(f.string(2), 'héllo');
      expect(ProtoFields.decode(f.bytes(3)!).int32(1), 42);
    });

    test('skips fixed32/fixed64 fields instead of failing', () {
      final data = bytes([0x0d, 1, 2, 3, 4, 0x11, 1, 2, 3, 4, 5, 6, 7, 8, 0x18, 7]);
      expect(ProtoFields.decode(data).int32(3), 7);
    });

    test('rejects truncated length-delimited fields', () {
      expect(
        () => ProtoFields.decode(bytes([0x0a, 0x05, 1])),
        throwsA(isA<ProtoFormatException>()),
      );
    });

    test('rejects runaway varints', () {
      expect(
        () => ProtoFields.decode(bytes([0x08, ...List.filled(11, 0xff)])),
        throwsA(isA<ProtoFormatException>()),
      );
    });
  });

  group('pairing messages', () {
    test('pairing request matches the polo wire layout', () {
      final out = OutboundPairingMessage.request(
        serviceName: 'atvremote',
        clientName: 'Phone',
      ).toBytes();
      final f = ProtoFields.decode(out);
      expect(f.int32(1), 2, reason: 'protocol_version');
      expect(f.int32(2), 200, reason: 'status OK');
      final req = ProtoFields.decode(f.bytes(10)!);
      expect(req.string(1), 'atvremote');
      expect(req.string(2), 'Phone');
    });

    test('configuration declares 6-symbol hexadecimal input', () {
      const enc = PairingEncoding(PairingEncodingType.hexadecimal, 6);
      final f = ProtoFields.decode(OutboundPairingMessage.configuration(enc).toBytes());
      final config = ProtoFields.decode(f.bytes(30)!);
      final encoding = ProtoFields.decode(config.bytes(1)!);
      expect(encoding.int32(1), 3);
      expect(encoding.int32(2), 6);
      expect(config.int32(2), 1, reason: 'ROLE_TYPE_INPUT');
    });

    test('decodes empty acknowledgement payloads', () {
      final ack = const ServerPairingMessage(
        PairingStatus.ok,
        ServerPairingMessage.configurationAckField,
        RawProtoMessage(_noop),
      ).toBytes();
      final msg = InboundPairingMessage.decode(ack);
      expect(msg.kind, PairingMessageKind.configurationAck);
      expect(msg.status, PairingStatus.ok);
    });
  });

  group('remote messages', () {
    test('key inject carries Android key code and SHORT direction', () {
      final f = ProtoFields.decode(OutboundRemoteMessage.key(24, KeyDirection.short).toBytes());
      final key = ProtoFields.decode(f.bytes(10)!);
      expect(key.int32(1), 24);
      expect(key.int32(2), 3);
    });

    test('an empty remote_start means the TV is in standby (proto3 default)', () {
      final data = RawProtoMessage((w) => w.writeMessage(40, const RawProtoMessage(_noop)))
          .toBytes();
      final event = RemoteEvent.decode(data);
      expect(event, isA<RemotePowerEvent>().having((e) => e.isOn, 'isOn', false));
    });

    test('decodes volume and ping', () {
      final volume = RawProtoMessage(
        (w) => w.writeMessage(
          50,
          RawProtoMessage(
            (v) => v
              ..writeInt(6, 100)
              ..writeInt(7, 12),
          ),
        ),
      ).toBytes();
      expect(
        RemoteEvent.decode(volume),
        isA<RemoteVolumeEvent>()
            .having((e) => e.level, 'level', 12)
            .having((e) => e.muted, 'muted', false),
      );
      final ping = RawProtoMessage(
        (w) => w.writeMessage(8, RawProtoMessage((p) => p.writeInt(1, 9))),
      ).toBytes();
      expect(RemoteEvent.decode(ping), isA<RemotePingEvent>().having((e) => e.value, 'value', 9));
    });
  });

  group('length-prefixed framing', () {
    test('reassembles frames split across and merged within chunks', () async {
      final a = encodeFrame(bytes(List.filled(200, 1)));
      final b = encodeFrame(bytes([7, 8]));
      final all = bytes([...a, ...b]);
      final chunks = [all.sublist(0, 1), all.sublist(1, 150), all.sublist(150)];
      final frames = await Stream.fromIterable(chunks).transform(const FrameDecoder()).toList();
      expect(frames.length, 2);
      expect(frames[0].length, 200);
      expect(frames[1], [7, 8]);
    });

    test('rejects frames above the size limit', () async {
      final w = BytesBuilder();
      ProtoWriter.writeVarint(w, maxFrameBytes + 1);
      final stream = Stream.value(w.takeBytes()).transform(const FrameDecoder());
      await expectLater(stream.toList(), throwsA(isA<FrameFormatException>()));
    });
  });
}

void _noop(ProtoWriter _) {}
