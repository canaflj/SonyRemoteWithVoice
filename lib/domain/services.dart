import 'entities/remote_key.dart';
import 'entities/tv_device.dart';
import 'entities/tv_session_state.dart';

/// Finds TVs on the local network.
abstract interface class TvDiscoveryService {
  /// Emits the current set of TVs whenever it changes. Discovery runs while
  /// the stream has a listener.
  Stream<List<TvEndpoint>> discover();
}

/// An in-progress pairing; the TV is showing a code.
abstract interface class PairingSession {
  /// Name the TV reported for itself, if any.
  String? get tvName;

  /// Verifies [code] and completes pairing. Throws [TvException] with
  /// [TvErrorKind.invalidCode] for a wrong code (the session stays open so the
  /// user can retry), or another kind if the TV ended the session.
  Future<TvDevice> submitCode(String code);

  Future<void> cancel();
}

abstract interface class TvPairingService {
  /// Opens the pairing channel; on success the TV displays a code.
  Future<PairingSession> beginPairing(TvEndpoint endpoint);
}

abstract interface class TvConnectionService {
  TvSessionState get state;
  Stream<TvSessionState> get states;

  /// Connects and keeps the connection alive until [disconnect].
  Future<void> connect(TvDevice device);
  Future<void> disconnect();

  /// Retries after [ConnectionPhase.failed].
  Future<void> retry();
}

enum PowerResult {
  /// The TV reported the requested state after the command.
  confirmed,
  alreadyInState,

  /// Command sent, but the TV did not report the new state in time.
  unconfirmed,

  /// The TV is not reachable over the network (e.g. fully off).
  unreachable,

  /// Power state is unknown, so a toggle could do the opposite of what was
  /// asked; nothing was sent.
  stateUnknown,
}

/// Longest text sent to a TV text field in one update. Search boxes and
/// password fields are far shorter; this bounds each protocol message.
const int maxTvTextLength = 256;

abstract interface class TvRemoteCommandService {
  Future<void> press(RemoteKey key);

  /// Sets the focused TV text field to [text]. Returns the text actually sent
  /// after removing characters the TV cannot accept.
  Future<String> setText(String text);

  /// Asks the TV to open [link] (an app link such as https://www.youtube.com
  /// or `market://launch?id=<package>`). Completion means "sent", not
  /// "opened"; watch [TvSessionState.currentApp] to confirm.
  Future<void> launchApp(String link);

  Future<PowerResult> powerOn();
  Future<PowerResult> powerOff();
}

abstract interface class TvDeviceRepository {
  Future<List<TvDevice>> all();
  Future<void> save(TvDevice device);
  Future<void> remove(String id);
}
