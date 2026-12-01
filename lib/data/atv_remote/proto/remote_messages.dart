import 'dart:typed_data';

import 'proto_wire.dart';

/// Messages from `remotemessage.proto`, spoken on TCP 6466 after pairing.
///
/// Field numbers follow the schema published by the open-source
/// androidtvremote2 project (Apache-2.0). The schema is proto3, so a missing
/// scalar means its default (0 / false / "").
abstract final class RemoteField {
  static const int configure = 1;
  static const int setActive = 2;
  static const int error = 3;
  static const int pingRequest = 8;
  static const int pingResponse = 9;
  static const int keyInject = 10;
  static const int imeKeyInject = 20;
  static const int imeBatchEdit = 21;
  static const int imeShowRequest = 22;
  static const int start = 40;
  static const int setVolumeLevel = 50;
  static const int appLinkLaunchRequest = 90;
}

/// Key press phase. A normal tap is [short].
enum KeyDirection {
  startLong(1),
  endLong(2),
  short(3);

  const KeyDirection(this.code);

  final int code;
}

/// Client identity sent in reply to the TV's `remote_configure`.
class RemoteDeviceInfo {
  const RemoteDeviceInfo({
    required this.model,
    required this.vendor,
    required this.packageName,
    required this.appVersion,
  });

  final String model;
  final String vendor;
  final String packageName;
  final String appVersion;
}

/// Everything the client sends on the remote channel.
class OutboundRemoteMessage extends ProtoMessage {
  OutboundRemoteMessage._(this._field, this._payload);

  factory OutboundRemoteMessage.configure(int featureMask, RemoteDeviceInfo info) =>
      OutboundRemoteMessage._(
        RemoteField.configure,
        RawProtoMessage(
          (w) => w
            ..writeInt(1, featureMask)
            ..writeMessage(
              2,
              RawProtoMessage(
                (d) => d
                  ..writeString(1, info.model)
                  ..writeString(2, info.vendor)
                  // Fields 3/4 are undocumented; observed clients send 1 / "1".
                  ..writeInt(3, 1)
                  ..writeString(4, '1')
                  ..writeString(5, info.packageName)
                  ..writeString(6, info.appVersion),
              ),
            ),
        ),
      );

  factory OutboundRemoteMessage.setActive(int featureMask) => OutboundRemoteMessage._(
    RemoteField.setActive,
    RawProtoMessage((w) => w.writeInt(1, featureMask)),
  );

  factory OutboundRemoteMessage.pingResponse(int value) => OutboundRemoteMessage._(
    RemoteField.pingResponse,
    RawProtoMessage((w) => w.writeInt(1, value)),
  );

  factory OutboundRemoteMessage.key(int androidKeyCode, KeyDirection direction) =>
      OutboundRemoteMessage._(
        RemoteField.keyInject,
        RawProtoMessage(
          (w) => w
            ..writeInt(1, androidKeyCode)
            ..writeInt(2, direction.code),
        ),
      );

  /// Replaces the focused text field's content with [text].
  factory OutboundRemoteMessage.imeText({
    required int imeCounter,
    required int fieldCounter,
    required String text,
  }) {
    // The cursor is placed after the last character; the TV treats the
    // edit as "set the field to [text]".
    final cursor = text.length - 1; // UTF-16 index, as Android uses.
    return OutboundRemoteMessage._(
      RemoteField.imeBatchEdit,
      RawProtoMessage(
        (w) => w
          ..writeInt(1, imeCounter)
          ..writeInt(2, fieldCounter)
          ..writeMessage(
            3,
            RawProtoMessage(
              (e) => e
                ..writeInt(1, 1)
                ..writeMessage(
                  2,
                  RawProtoMessage(
                    (s) => s
                      ..writeInt(1, cursor)
                      ..writeInt(2, cursor)
                      ..writeString(3, text),
                  ),
                ),
            ),
          ),
      ),
    );
  }

  factory OutboundRemoteMessage.launchAppLink(String link) => OutboundRemoteMessage._(
    RemoteField.appLinkLaunchRequest,
    RawProtoMessage((w) => w.writeString(1, link)),
  );

  final int _field;
  final ProtoMessage _payload;

  @override
  void writeTo(ProtoWriter writer) => writer.writeMessage(_field, _payload);
}

/// Everything the TV may send on the remote channel that the app acts on.
sealed class RemoteEvent {
  const RemoteEvent();

  static RemoteEvent decode(Uint8List data) {
    final f = ProtoFields.decode(data);
    final configure = f.bytes(RemoteField.configure);
    if (configure != null) {
      final c = ProtoFields.decode(configure);
      final info = c.bytes(2);
      final d = info == null ? null : ProtoFields.decode(info);
      return RemoteConfigureEvent(
        featureMask: c.int32(1) ?? 0,
        model: d?.string(1),
        vendor: d?.string(2),
      );
    }
    final active = f.bytes(RemoteField.setActive);
    if (active != null) return const RemoteSetActiveEvent();
    final ping = f.bytes(RemoteField.pingRequest);
    if (ping != null) {
      return RemotePingEvent(ProtoFields.decode(ping).int32(1) ?? 0);
    }
    final start = f.bytes(RemoteField.start);
    if (start != null) {
      return RemotePowerEvent(isOn: ProtoFields.decode(start).boolean(1) ?? false);
    }
    final volume = f.bytes(RemoteField.setVolumeLevel);
    if (volume != null) {
      final v = ProtoFields.decode(volume);
      return RemoteVolumeEvent(
        level: v.int32(7) ?? 0,
        max: v.int32(6) ?? 0,
        muted: v.boolean(8) ?? false,
      );
    }
    final imeKey = f.bytes(RemoteField.imeKeyInject);
    if (imeKey != null) {
      final appInfo = ProtoFields.decode(imeKey).bytes(1);
      return RemoteCurrentAppEvent(appInfo == null ? null : ProtoFields.decode(appInfo).string(12));
    }
    final batch = f.bytes(RemoteField.imeBatchEdit);
    if (batch != null) {
      final b = ProtoFields.decode(batch);
      return RemoteImeCountersEvent(imeCounter: b.int32(1) ?? 0, fieldCounter: b.int32(2) ?? 0);
    }
    final show = f.bytes(RemoteField.imeShowRequest);
    if (show != null) {
      final status = ProtoFields.decode(show).bytes(2);
      final s = status == null ? null : ProtoFields.decode(status);
      return RemoteImeShowEvent(
        fieldCounter: s?.int32(1) ?? 0,
        value: s?.string(2) ?? '',
        label: s?.string(6),
      );
    }
    if (f.has(RemoteField.error)) return const RemoteErrorEvent();
    return const RemoteUnhandledEvent();
  }
}

class RemoteConfigureEvent extends RemoteEvent {
  const RemoteConfigureEvent({required this.featureMask, this.model, this.vendor});

  final int featureMask;
  final String? model;
  final String? vendor;
}

class RemoteSetActiveEvent extends RemoteEvent {
  const RemoteSetActiveEvent();
}

class RemotePingEvent extends RemoteEvent {
  const RemotePingEvent(this.value);

  final int value;
}

/// The TV reports whether its screen is on (true) or in standby (false).
class RemotePowerEvent extends RemoteEvent {
  const RemotePowerEvent({required this.isOn});

  final bool isOn;
}

class RemoteVolumeEvent extends RemoteEvent {
  const RemoteVolumeEvent({required this.level, required this.max, required this.muted});

  final int level;
  final int max;
  final bool muted;
}

class RemoteCurrentAppEvent extends RemoteEvent {
  const RemoteCurrentAppEvent(this.packageName);

  final String? packageName;
}

class RemoteImeCountersEvent extends RemoteEvent {
  const RemoteImeCountersEvent({required this.imeCounter, required this.fieldCounter});

  final int imeCounter;
  final int fieldCounter;
}

/// A text field on the TV gained focus.
class RemoteImeShowEvent extends RemoteEvent {
  const RemoteImeShowEvent({required this.fieldCounter, required this.value, this.label});

  final int fieldCounter;
  final String value;
  final String? label;
}

class RemoteErrorEvent extends RemoteEvent {
  const RemoteErrorEvent();
}

class RemoteUnhandledEvent extends RemoteEvent {
  const RemoteUnhandledEvent();
}
