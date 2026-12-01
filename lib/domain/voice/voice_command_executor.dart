import 'dart:async';

import '../entities/remote_key.dart';
import '../services.dart';
import '../tv_exception.dart';
import 'tv_app.dart';
import 'voice_intent.dart';

class VoiceOutcome {
  const VoiceOutcome(this.message, {required this.success});

  final String message;
  final bool success;
}

/// Executes allowlisted intents through the protocol-independent command
/// service. This `switch` is the only path from speech to the TV.
class VoiceCommandExecutor {
  VoiceCommandExecutor({
    required this._commands,
    required this._connection,
    this.appLaunchTimeout = const Duration(seconds: 8),
    this.keyRepeatDelay = const Duration(milliseconds: 120),
  });

  final TvRemoteCommandService _commands;
  final TvConnectionService _connection;

  /// How long to wait for the TV to report the launched app in front.
  final Duration appLaunchTimeout;

  /// Gap between repeated volume presses so the TV registers each one.
  final Duration keyRepeatDelay;

  Future<VoiceOutcome> execute(VoiceIntent intent) async {
    if (!_connection.state.isConnected) {
      return const VoiceOutcome('Not connected to the TV.', success: false);
    }
    try {
      return await switch (intent) {
        VolumeUpIntent(:final steps) => _repeat(RemoteKey.volumeUp, steps, 'Volume up'),
        VolumeDownIntent(:final steps) => _repeat(RemoteKey.volumeDown, steps, 'Volume down'),
        MuteIntent() => _setMuted(true),
        UnmuteIntent() => _setMuted(false),
        HomeIntent() => _press(RemoteKey.home, 'Home screen'),
        BackIntent() => _press(RemoteKey.back, 'Back'),
        PlayIntent() => _press(RemoteKey.play, 'Play'),
        PauseIntent() => _press(RemoteKey.pause, 'Paused'),
        StopIntent() => _press(RemoteKey.stop, 'Stopped'),
        OpenAppIntent(:final app) => _openApp(app),
        SearchIntent(:final query, :final app) => _search(query, app),
        PowerOffIntent() => _powerOff(),
      };
    } on TvException catch (e) {
      return VoiceOutcome(_failure(e.kind), success: false);
    }
  }

  Future<VoiceOutcome> _press(RemoteKey key, String done) async {
    await _commands.press(key);
    return VoiceOutcome(done, success: true);
  }

  Future<VoiceOutcome> _repeat(RemoteKey key, int steps, String done) async {
    for (var i = 0; i < steps; i++) {
      if (i > 0) await Future<void>.delayed(keyRepeatDelay);
      await _commands.press(key);
    }
    return VoiceOutcome('$done ×$steps', success: true);
  }

  /// Mute is a toggle on the TV, so it is only sent when the TV-reported
  /// state shows it is needed.
  Future<VoiceOutcome> _setMuted(bool muted) async {
    final current = _connection.state.volume?.muted;
    if (current == null) {
      return const VoiceOutcome(
        'The TV has not reported its sound state yet. Try again in a moment.',
        success: false,
      );
    }
    if (current == muted) {
      return VoiceOutcome(muted ? 'Already muted.' : 'Sound is already on.', success: true);
    }
    await _commands.press(RemoteKey.mute);
    return VoiceOutcome(muted ? 'Muted' : 'Unmuted', success: true);
  }

  /// Launches via app link, then waits for the TV to report the app in
  /// front. The protocol cannot list installed apps, so this is how
  /// availability is validated.
  Future<VoiceOutcome> _openApp(TvApp app) async {
    if (app.packages.contains(_connection.state.currentApp)) {
      return VoiceOutcome('${app.displayName} is already open.', success: true);
    }
    final opened = _waitForApp(app);
    await _commands.launchApp(app.launchLink);
    if (await opened) return VoiceOutcome('Opened ${app.displayName}', success: true);
    return VoiceOutcome(
      'The TV did not open ${app.displayName}. It may not be installed on this TV.',
      success: false,
    );
  }

  Future<bool> _waitForApp(TvApp app) => _connection.states
      .firstWhere((s) => app.packages.contains(s.currentApp))
      .then((_) => true)
      .timeout(appLaunchTimeout, onTimeout: () => false);

  /// Search strategy, most specific first:
  /// 1. a named app with a search link ("search cats on YouTube");
  /// 2. a TV text field known to be focused: type the query and press Enter;
  /// 3. the app currently in front has a search link (e.g. already in YouTube).
  ///
  /// The TV announces a focused field only once, so after a reconnect a field
  /// that is open may be unknown to the app; step 3 covers the common case.
  Future<VoiceOutcome> _search(String query, TvApp? named) async {
    if (named != null && named.searchLinkPrefix != null) {
      return _searchInApp(named, query);
    }
    if (_connection.state.textFieldActive && named == null) {
      await _commands.setText(query);
      await _commands.press(RemoteKey.enter);
      return VoiceOutcome('Searched for "$query"', success: true);
    }
    final current = _appInFront();
    if (named == null && current != null && current.searchLinkPrefix != null) {
      return _searchInApp(current, query);
    }
    if (named != null) {
      return VoiceOutcome(
        "${named.displayName} can't be searched by voice yet. Open its search box, select it, "
        'then say "search for …".',
        success: false,
      );
    }
    return const VoiceOutcome(
      'No search box detected. Select the search box on the TV (press OK on it), then try again.',
      success: false,
    );
  }

  TvApp? _appInFront() {
    final package = _connection.state.currentApp;
    if (package == null) return null;
    for (final app in tvAppRegistry) {
      if (app.packages.contains(package)) return app;
    }
    return null;
  }

  Future<VoiceOutcome> _searchInApp(TvApp app, String query) async {
    final link = app.searchLink(query)!;
    if (app.packages.contains(_connection.state.currentApp)) {
      // Already in front, so the TV will not report an app change; the
      // request is sent but its result cannot be confirmed.
      await _commands.launchApp(link);
      return VoiceOutcome('Asked ${app.displayName} to search for "$query"', success: true);
    }
    final opened = _waitForApp(app);
    await _commands.launchApp(link);
    if (await opened) {
      return VoiceOutcome('Searching ${app.displayName} for "$query"', success: true);
    }
    return VoiceOutcome('The TV did not open ${app.displayName}.', success: false);
  }

  Future<VoiceOutcome> _powerOff() async => switch (await _commands.powerOff()) {
    PowerResult.confirmed => const VoiceOutcome('TV turned off.', success: true),
    PowerResult.alreadyInState => const VoiceOutcome('The TV is already off.', success: true),
    PowerResult.unconfirmed => const VoiceOutcome(
      'Command sent, but the TV did not confirm.',
      success: false,
    ),
    PowerResult.unreachable => const VoiceOutcome('TV not reachable.', success: false),
    PowerResult.stateUnknown => const VoiceOutcome(
      'The TV has not reported its power state yet.',
      success: false,
    ),
  };

  static String _failure(TvErrorKind kind) => switch (kind) {
    TvErrorKind.noTextField => 'Open a search box on the TV first.',
    TvErrorKind.notConnected => 'Not connected to the TV.',
    _ => 'The TV did not accept the command.',
  };
}
