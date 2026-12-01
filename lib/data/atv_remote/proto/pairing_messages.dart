import 'dart:typed_data';

import 'proto_wire.dart';

/// Messages from the "polo" pairing protocol spoken on TCP 6467.
///
/// Field numbers follow `polo.proto` as published by the open-source
/// androidtvremote2 project (Apache-2.0), which documents the protocol used
/// by Google's Android TV Remote Service.
enum PairingStatus {
  unknown(0),
  ok(200),
  error(400),
  badConfiguration(401),
  badSecret(402);

  const PairingStatus(this.code);

  final int code;

  static PairingStatus fromCode(int? code) =>
      PairingStatus.values.firstWhere((s) => s.code == code, orElse: () => PairingStatus.unknown);
}

enum PairingEncodingType {
  unknown(0),
  alphanumeric(1),
  numeric(2),
  hexadecimal(3),
  qrCode(4);

  const PairingEncodingType(this.code);

  final int code;
}

enum PairingRole {
  unknown(0),
  input(1),
  output(2);

  const PairingRole(this.code);

  final int code;
}

class PairingEncoding extends ProtoMessage {
  const PairingEncoding(this.type, this.symbolLength);

  final PairingEncodingType type;
  final int symbolLength;

  @override
  void writeTo(ProtoWriter writer) {
    writer
      ..writeInt(1, type.code)
      ..writeInt(2, symbolLength);
  }
}

/// Fields of the top-level `PairingMessage` envelope.
abstract final class _Field {
  static const int protocolVersion = 1;
  static const int status = 2;
  static const int pairingRequest = 10;
  static const int pairingRequestAck = 11;
  static const int pairingOption = 20;
  static const int pairingConfiguration = 30;
  static const int pairingConfigurationAck = 31;
  static const int pairingSecret = 40;
  static const int pairingSecretAck = 41;
}

/// Which step of the handshake an inbound message represents.
enum PairingMessageKind { requestAck, option, configurationAck, secretAck, other }

/// Outbound pairing messages. Each wraps one payload in the envelope.
class OutboundPairingMessage extends ProtoMessage {
  OutboundPairingMessage._(this._payloadField, this._payload);

  /// Step 1: announce the client.
  factory OutboundPairingMessage.request({
    required String serviceName,
    required String clientName,
  }) => OutboundPairingMessage._(
    _Field.pairingRequest,
    _Raw(
      (w) => w
        ..writeString(1, serviceName)
        ..writeString(2, clientName),
    ),
  );

  /// Step 2: offer to *input* a 6-symbol hexadecimal code (the TV displays it).
  factory OutboundPairingMessage.option(PairingEncoding encoding) => OutboundPairingMessage._(
    _Field.pairingOption,
    _Raw(
      (w) => w
        ..writeMessage(1, encoding)
        ..writeInt(3, PairingRole.input.code),
    ),
  );

  /// Step 3: commit to the configuration; the TV then shows the code.
  factory OutboundPairingMessage.configuration(PairingEncoding encoding) =>
      OutboundPairingMessage._(
        _Field.pairingConfiguration,
        _Raw(
          (w) => w
            ..writeMessage(1, encoding)
            ..writeInt(2, PairingRole.input.code),
        ),
      );

  /// Step 4: prove knowledge of the displayed code.
  factory OutboundPairingMessage.secret(Uint8List secret) =>
      OutboundPairingMessage._(_Field.pairingSecret, _Raw((w) => w.writeBytes(1, secret)));

  static const int protocolVersion = 2;

  final int _payloadField;
  final ProtoMessage _payload;

  @override
  void writeTo(ProtoWriter writer) {
    writer
      ..writeInt(_Field.protocolVersion, protocolVersion)
      ..writeInt(_Field.status, PairingStatus.ok.code)
      ..writeMessage(_payloadField, _payload);
  }
}

class InboundPairingMessage {
  InboundPairingMessage({required this.status, required this.kind, this.serverName});

  factory InboundPairingMessage.decode(Uint8List data) {
    final f = ProtoFields.decode(data);
    final kind = f.has(_Field.pairingRequestAck)
        ? PairingMessageKind.requestAck
        : f.has(_Field.pairingOption)
        ? PairingMessageKind.option
        : f.has(_Field.pairingConfigurationAck)
        ? PairingMessageKind.configurationAck
        : f.has(_Field.pairingSecretAck)
        ? PairingMessageKind.secretAck
        : PairingMessageKind.other;
    String? serverName;
    final ack = f.bytes(_Field.pairingRequestAck);
    if (ack != null) serverName = ProtoFields.decode(ack).string(1);
    return InboundPairingMessage(
      status: PairingStatus.fromCode(f.int32(_Field.status)),
      kind: kind,
      serverName: serverName,
    );
  }

  final PairingStatus status;
  final PairingMessageKind kind;
  final String? serverName;
}

/// Server-side builder, used only by the mock TV.
class ServerPairingMessage extends ProtoMessage {
  const ServerPairingMessage(this.status, [this.payloadField, this.payload]);

  final PairingStatus status;
  final int? payloadField;
  final ProtoMessage? payload;

  static const int requestAckField = _Field.pairingRequestAck;
  static const int optionField = _Field.pairingOption;
  static const int configurationAckField = _Field.pairingConfigurationAck;
  static const int secretAckField = _Field.pairingSecretAck;

  @override
  void writeTo(ProtoWriter writer) {
    writer
      ..writeInt(_Field.protocolVersion, OutboundPairingMessage.protocolVersion)
      ..writeInt(_Field.status, status.code);
    if (payloadField != null) writer.writeMessage(payloadField!, payload);
  }
}

/// Decoded view of a client message, used only by the mock TV.
class ClientPairingView {
  ClientPairingView.decode(Uint8List data) : _f = ProtoFields.decode(data);

  final ProtoFields _f;

  bool get isRequest => _f.has(_Field.pairingRequest);
  bool get isOption => _f.has(_Field.pairingOption);
  bool get isConfiguration => _f.has(_Field.pairingConfiguration);
  Uint8List? get secret {
    final payload = _f.bytes(_Field.pairingSecret);
    return payload == null ? null : ProtoFields.decode(payload).bytes(1);
  }
}

typedef _Raw = RawProtoMessage;
