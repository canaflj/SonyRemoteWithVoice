import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../app/theme.dart';
import '../../domain/entities/remote_key.dart';
import '../../domain/entities/tv_session_state.dart';
import '../../domain/services.dart';
import '../../domain/tv_exception.dart';

/// Plain-language explanation for each failure the user can see.
String describeError(TvErrorKind kind) => switch (kind) {
  TvErrorKind.unreachable =>
    'TV not reachable. Check that it is on and on the same Wi-Fi network as this phone.',
  TvErrorKind.timeout => 'The TV did not answer in time.',
  TvErrorKind.notPaired => 'The TV no longer recognises this phone. Pair again.',
  TvErrorKind.identityMismatch =>
    'A different device answered at this TV\'s address. Connection refused for safety.',
  TvErrorKind.invalidCode => 'That code does not match the one on the TV.',
  TvErrorKind.pairingRejected => 'The TV cancelled pairing.',
  TvErrorKind.secureConnectionFailed =>
    'Could not set up a secure connection with the TV. Try again; if it keeps failing, '
        'restart the TV.',
  TvErrorKind.protocol => 'The TV sent an unexpected response.',
  TvErrorKind.notConnected => 'Not connected to the TV.',
  TvErrorKind.noTextField => 'Select a text field on the TV first.',
  TvErrorKind.cancelled => 'Pairing was cancelled.',
};

String describePower(PowerResult result, {required bool on}) => switch (result) {
  PowerResult.confirmed => on ? 'TV turned on.' : 'TV turned off.',
  PowerResult.alreadyInState => on ? 'The TV is already on.' : 'The TV is already off.',
  PowerResult.unconfirmed => 'Command sent, but the TV did not confirm the change. Check the TV.',
  PowerResult.unreachable =>
    on
        ? 'TV not reachable. To turn it on over Wi-Fi, enable "Remote start" on the TV.'
        : 'TV not reachable.',
  PowerResult.stateUnknown => 'The TV has not reported its power state yet. Try again in a moment.',
};

void showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 3)));
}

/// Runs a TV command with haptic feedback, reporting failures inline.
Future<void> runCommand(BuildContext context, Future<void> Function() command) async {
  context.settings.tapFeedback();
  try {
    await command();
  } on TvException catch (e) {
    if (context.mounted) showMessage(context, describeError(e.kind));
  }
}

/// A large, labelled remote button that sends one key.
class KeyButton extends StatelessWidget {
  const KeyButton({
    super.key,
    required this.remoteKey,
    required this.icon,
    required this.label,
    this.size = remoteButtonSize,
  });

  final RemoteKey remoteKey;
  final IconData icon;
  final String label;
  final double size;

  @override
  Widget build(BuildContext context) => RemoteIconButton(
    icon: icon,
    label: label,
    size: size,
    onPressed: () => runCommand(context, () => context.deps.commands.press(remoteKey)),
  );
}

class RemoteIconButton extends StatelessWidget {
  const RemoteIconButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.size = remoteButtonSize,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final double size;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    child: SizedBox.square(
      dimension: size,
      child: IconButton.filledTonal(
        onPressed: onPressed,
        icon: Icon(icon, size: size * 0.45, semanticLabel: label),
      ),
    ),
  );
}

/// Shows connection status with the action that fixes it.
class ConnectionBanner extends StatelessWidget {
  const ConnectionBanner({super.key, required this.state, required this.onPair});

  final TvSessionState state;
  final VoidCallback onPair;

  @override
  Widget build(BuildContext context) {
    final connection = context.deps.connection;
    final (String text, Widget? action) = switch (state.phase) {
      ConnectionPhase.connected => (
        state.isPoweredOn == false ? 'Connected · TV in standby' : 'Connected',
        null,
      ),
      ConnectionPhase.idle => (
        'Not connected',
        state.device == null ? null : _action('Connect', connection.retry),
      ),
      ConnectionPhase.connecting => ('Connecting…', null),
      ConnectionPhase.reconnecting => (
        'Reconnecting… (${state.detail ?? 'connection lost'})',
        null,
      ),
      ConnectionPhase.needsPairing => (
        'This phone is not paired with the TV',
        _action('Pair', onPair),
      ),
      ConnectionPhase.identityMismatch => (describeError(TvErrorKind.identityMismatch), null),
      ConnectionPhase.failed => (
        'TV not reachable. Is it on and on this Wi-Fi network?',
        _action('Retry', connection.retry),
      ),
    };
    final colors = Theme.of(context).colorScheme;
    final ok = state.phase == ConnectionPhase.connected;
    return Semantics(
      liveRegion: true,
      child: Material(
        color: ok ? colors.surfaceContainerHigh : colors.errorContainer,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Icon(ok ? Icons.wifi : Icons.wifi_off, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text(text)),
              ?action,
            ],
          ),
        ),
      ),
    );
  }

  static Widget _action(String label, VoidCallback onTap) =>
      TextButton(onPressed: onTap, child: Text(label));
}
