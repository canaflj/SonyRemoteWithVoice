import 'tv_app.dart';

/// The complete allowlist of operations voice control can perform.
///
/// Speech can only ever become one of these values; there is no path from
/// recognised text to arbitrary keys, links or commands.
sealed class VoiceIntent {
  const VoiceIntent();

  /// Short description shown to the user before/after execution.
  String get description;

  /// Disruptive operations must be confirmed on screen first.
  bool get needsConfirmation => false;
}

/// Volume presses per spoken command when no number is said. One press is
/// barely audible on the X75H, so a spoken "louder" moves a few steps.
const int defaultVolumeSteps = 3;

/// Upper bound for "volume up 50"-style requests.
const int maxVolumeSteps = 10;

class VolumeUpIntent extends VoiceIntent {
  const VolumeUpIntent([this.steps = defaultVolumeSteps]);

  final int steps;

  @override
  String get description => 'Volume up ×$steps';
}

class VolumeDownIntent extends VoiceIntent {
  const VolumeDownIntent([this.steps = defaultVolumeSteps]);

  final int steps;

  @override
  String get description => 'Volume down ×$steps';
}

class MuteIntent extends VoiceIntent {
  const MuteIntent();

  @override
  String get description => 'Mute';
}

class UnmuteIntent extends VoiceIntent {
  const UnmuteIntent();

  @override
  String get description => 'Unmute';
}

class HomeIntent extends VoiceIntent {
  const HomeIntent();

  @override
  String get description => 'Home screen';
}

class BackIntent extends VoiceIntent {
  const BackIntent();

  @override
  String get description => 'Back';
}

class PlayIntent extends VoiceIntent {
  const PlayIntent();

  @override
  String get description => 'Play';
}

class PauseIntent extends VoiceIntent {
  const PauseIntent();

  @override
  String get description => 'Pause';
}

class StopIntent extends VoiceIntent {
  const StopIntent();

  @override
  String get description => 'Stop';
}

class OpenAppIntent extends VoiceIntent {
  const OpenAppIntent(this.app);

  final TvApp app;

  @override
  String get description => 'Open ${app.displayName}';
}

class SearchIntent extends VoiceIntent {
  const SearchIntent(this.query, {this.app});

  final String query;

  /// App to search in, if the user named one.
  final TvApp? app;

  @override
  String get description =>
      app == null ? 'Search for "$query"' : 'Search ${app!.displayName} for "$query"';
}

class PowerOffIntent extends VoiceIntent {
  const PowerOffIntent();

  @override
  String get description => 'Turn off the TV';

  @override
  bool get needsConfirmation => true;
}

/// Result of interpreting one utterance.
sealed class Interpretation {
  const Interpretation();
}

class Recognized extends Interpretation {
  const Recognized(this.intent);

  final VoiceIntent intent;
}

/// Nothing in the allowlist matched.
class NotUnderstood extends Interpretation {
  const NotUnderstood();
}

/// More than one command matched (e.g. "pause and turn it down"); nothing
/// is executed.
class Ambiguous extends Interpretation {
  const Ambiguous(this.candidates);

  final List<VoiceIntent> candidates;
}

/// "Open X" where X is not a known app.
class UnknownApp extends Interpretation {
  const UnknownApp(this.spokenName);

  final String spokenName;
}
