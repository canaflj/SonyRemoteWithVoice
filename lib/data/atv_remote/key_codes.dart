import '../../domain/entities/remote_key.dart';

/// Android `KeyEvent` key codes, which the remote protocol uses verbatim.
/// See https://developer.android.com/reference/android/view/KeyEvent.
abstract final class AndroidKeyCode {
  static const int home = 3;
  static const int back = 4;
  static const int dpadUp = 19;
  static const int dpadDown = 20;
  static const int dpadLeft = 21;
  static const int dpadRight = 22;
  static const int dpadCenter = 23;
  static const int volumeUp = 24;
  static const int volumeDown = 25;
  static const int power = 26;
  static const int enter = 66;
  static const int del = 67;
  static const int mediaPlayPause = 85;
  static const int mediaStop = 86;
  static const int mediaNext = 87;
  static const int mediaPrevious = 88;
  static const int mediaRewind = 89;
  static const int mediaFastForward = 90;
  static const int mediaPlay = 126;
  static const int mediaPause = 127;
  static const int volumeMute = 164;
  static const int info = 165;
  static const int channelUp = 166;
  static const int channelDown = 167;
  static const int guide = 172;
  static const int settings = 176;
  static const int tvInput = 178;
}

int androidKeyCodeFor(RemoteKey key) => switch (key) {
  RemoteKey.up => AndroidKeyCode.dpadUp,
  RemoteKey.down => AndroidKeyCode.dpadDown,
  RemoteKey.left => AndroidKeyCode.dpadLeft,
  RemoteKey.right => AndroidKeyCode.dpadRight,
  RemoteKey.select => AndroidKeyCode.dpadCenter,
  RemoteKey.back => AndroidKeyCode.back,
  RemoteKey.home => AndroidKeyCode.home,
  RemoteKey.settings => AndroidKeyCode.settings,
  RemoteKey.volumeUp => AndroidKeyCode.volumeUp,
  RemoteKey.volumeDown => AndroidKeyCode.volumeDown,
  RemoteKey.mute => AndroidKeyCode.volumeMute,
  RemoteKey.channelUp => AndroidKeyCode.channelUp,
  RemoteKey.channelDown => AndroidKeyCode.channelDown,
  RemoteKey.playPause => AndroidKeyCode.mediaPlayPause,
  RemoteKey.play => AndroidKeyCode.mediaPlay,
  RemoteKey.pause => AndroidKeyCode.mediaPause,
  RemoteKey.stop => AndroidKeyCode.mediaStop,
  RemoteKey.rewind => AndroidKeyCode.mediaRewind,
  RemoteKey.fastForward => AndroidKeyCode.mediaFastForward,
  RemoteKey.previous => AndroidKeyCode.mediaPrevious,
  RemoteKey.next => AndroidKeyCode.mediaNext,
  RemoteKey.enter => AndroidKeyCode.enter,
  RemoteKey.deleteBackward => AndroidKeyCode.del,
  RemoteKey.input => AndroidKeyCode.tvInput,
  RemoteKey.info => AndroidKeyCode.info,
  RemoteKey.guide => AndroidKeyCode.guide,
};
