import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../domain/entities/remote_key.dart';
import '../../domain/entities/tv_session_state.dart';
import '../../domain/voice/tv_app.dart';
import '../../domain/voice/voice_command_executor.dart';
import '../../domain/voice/voice_intent.dart';
import '../voice/voice_sheet.dart';
import '../widgets/common.dart';
import '../widgets/dpad.dart';
import 'devices_screen.dart';
import 'keyboard_screen.dart';
import 'pairing_screen.dart';
import 'settings_screen.dart';
import 'touchpad_screen.dart';

class RemoteScreen extends StatelessWidget {
  const RemoteScreen({super.key});

  void _open(BuildContext context, Widget screen) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final connection = context.deps.connection;
    return StreamBuilder<TvSessionState>(
      stream: connection.states,
      initialData: connection.state,
      builder: (context, snapshot) {
        final state = snapshot.data!;
        final device = state.device;
        return Scaffold(
          appBar: AppBar(
            title: Text(device?.name ?? 'BRAVIA Remote', overflow: TextOverflow.ellipsis),
            actions: [
              IconButton(
                tooltip: 'Touchpad',
                icon: const Icon(Icons.touch_app_outlined),
                onPressed: () => _open(context, const TouchpadScreen()),
              ),
              IconButton(
                tooltip: 'Keyboard',
                icon: const Icon(Icons.keyboard_outlined),
                onPressed: () => _open(context, const KeyboardScreen()),
              ),
              PopupMenuButton<Widget>(
                tooltip: 'More',
                onSelected: (screen) => _open(context, screen),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: DevicesScreen(), child: Text('Paired TVs')),
                  PopupMenuItem(value: SettingsScreen(), child: Text('Settings')),
                ],
              ),
            ],
          ),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                ConnectionBanner(
                  state: state,
                  onPair: device == null
                      ? () => _open(context, const DevicesScreen())
                      : () => _open(context, PairingScreen(endpoint: device.endpoint)),
                ),
                const SizedBox(height: 16),
                const _PowerRow(),
                const SizedBox(height: 16),
                const _AppShortcuts(),
                const SizedBox(height: 24),
                const Center(child: DPad()),
                const SizedBox(height: 24),
                const Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    KeyButton(remoteKey: RemoteKey.back, icon: Icons.arrow_back, label: 'Back'),
                    _MicButton(),
                    KeyButton(
                      remoteKey: RemoteKey.settings,
                      icon: Icons.settings_outlined,
                      label: 'TV settings',
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                _VolumeAndChannel(volume: state.volume),
                const SizedBox(height: 24),
                const _MediaRow(),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _PowerRow extends StatelessWidget {
  const _PowerRow();

  Future<void> _power(BuildContext context, {required bool on}) async {
    context.settings.tapFeedback();
    final commands = context.deps.commands;
    showMessage(context, on ? 'Turning TV on…' : 'Turning TV off…');
    final result = on ? await commands.powerOn() : await commands.powerOff();
    if (context.mounted) showMessage(context, describePower(result, on: on));
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: () => _power(context, on: false),
          icon: const Icon(Icons.power_settings_new),
          label: const Text('Off'),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: () => _power(context, on: true),
          icon: const Icon(Icons.power),
          label: const Text('On'),
        ),
      ),
      const SizedBox(width: 12),
      const KeyButton(remoteKey: RemoteKey.input, icon: Icons.input, label: 'Input', size: 52),
    ],
  );
}

/// Voice control, right under the D-pad where the thumb already is. Larger
/// than the keys around it and in the accent colour so it is easy to find.
class _MicButton extends StatelessWidget {
  const _MicButton();

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Voice control',
    child: SizedBox.square(
      dimension: 76,
      child: IconButton.filled(
        onPressed: () {
          context.settings.tapFeedback();
          showVoiceSheet(context);
        },
        icon: const Icon(Icons.mic, size: 36, semanticLabel: 'Voice control'),
      ),
    ),
  );
}

class _VolumeAndChannel extends StatelessWidget {
  const _VolumeAndChannel({required this.volume});

  final VolumeState? volume;

  @override
  Widget build(BuildContext context) {
    final v = volume;
    final label = v == null ? 'Volume' : (v.muted ? 'Muted' : 'Volume ${v.level}');
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _Rocker(
          label: label,
          up: const KeyButton(remoteKey: RemoteKey.volumeUp, icon: Icons.add, label: 'Volume up'),
          down: const KeyButton(
            remoteKey: RemoteKey.volumeDown,
            icon: Icons.remove,
            label: 'Volume down',
          ),
        ),
        // Home sits above Mute in the gap between the two rockers.
        const _Rocker(
          up: KeyButton(remoteKey: RemoteKey.home, icon: Icons.home_outlined, label: 'Home'),
          down: KeyButton(
            remoteKey: RemoteKey.mute,
            icon: Icons.volume_off_outlined,
            label: 'Mute',
          ),
        ),
        const _Rocker(
          label: 'Channel',
          up: KeyButton(
            remoteKey: RemoteKey.channelUp,
            icon: Icons.keyboard_arrow_up,
            label: 'Channel up',
          ),
          down: KeyButton(
            remoteKey: RemoteKey.channelDown,
            icon: Icons.keyboard_arrow_down,
            label: 'Channel down',
          ),
        ),
      ],
    );
  }
}

class _Rocker extends StatelessWidget {
  const _Rocker({this.label, required this.up, required this.down});

  /// Shown between the buttons. Without one, the same space is kept empty so
  /// the buttons line up with the labelled rockers beside it.
  final String? label;
  final Widget up;
  final Widget down;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      up,
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: ExcludeSemantics(
          excluding: label == null,
          child: Text(label ?? '', style: Theme.of(context).textTheme.labelMedium),
        ),
      ),
      down,
    ],
  );
}

class _MediaRow extends StatelessWidget {
  const _MediaRow();

  @override
  Widget build(BuildContext context) => const Row(
    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
    children: [
      KeyButton(remoteKey: RemoteKey.rewind, icon: Icons.fast_rewind, label: 'Rewind', size: 56),
      KeyButton(
        remoteKey: RemoteKey.playPause,
        icon: Icons.play_arrow,
        label: 'Play / pause',
        size: 56,
      ),
      KeyButton(remoteKey: RemoteKey.stop, icon: Icons.stop, label: 'Stop', size: 56),
      KeyButton(
        remoteKey: RemoteKey.fastForward,
        icon: Icons.fast_forward,
        label: 'Fast forward',
        size: 56,
      ),
    ],
  );
}

/// One-tap buttons for the most-used streaming apps, shown with each brand's
/// own logo. They go through the same path as "open Netflix" by voice, so the
/// result is confirmed by the TV's current-app report rather than assumed.
class _AppShortcuts extends StatelessWidget {
  const _AppShortcuts();

  /// Each logo sits on the tile its brand uses it on, painted top to bottom
  /// (one colour is a plain tile; Disney+ uses its app icon's blue gradient).
  static const _shortcuts = [
    (id: 'netflix', logo: 'assets/brands/netflix.png', tile: [Colors.black, Colors.black]),
    (id: 'youtube', logo: 'assets/brands/youtube.png', tile: [Colors.white, Colors.white]),
    (
      id: 'disney_plus',
      logo: 'assets/brands/disney_plus.png',
      tile: [Color(0xFF0B0C2A), Color(0xFF1F3F96)],
    ),
    (id: 'prime_video', logo: 'assets/brands/prime_video.png', tile: [Colors.white, Colors.white]),
  ];

  Future<void> _open(BuildContext context, TvApp app) async {
    context.settings.tapFeedback();
    final deps = context.deps;
    showMessage(context, 'Opening ${app.displayName}…');
    final outcome = await VoiceCommandExecutor(
      commands: deps.commands,
      connection: deps.connection,
    ).execute(OpenAppIntent(app));
    if (context.mounted) showMessage(context, outcome.message);
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final (i, s) in _shortcuts.indexed) ...[
        if (i > 0) const SizedBox(width: 8),
        Expanded(child: _logoTile(context, tvAppRegistry.firstWhere((a) => a.id == s.id), s)),
      ],
    ],
  );

  Widget _logoTile(
    BuildContext context,
    TvApp app,
    ({String id, String logo, List<Color> tile}) s,
  ) => Tooltip(
    message: 'Open ${app.displayName}',
    child: Material(
      type: MaterialType.transparency,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: s.tile,
          ),
        ),
        child: InkWell(
          onTap: () => _open(context, app),
          child: SizedBox(
            height: 56,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              child: Image.asset(s.logo, fit: BoxFit.contain, semanticLabel: app.displayName),
            ),
          ),
        ),
      ),
    ),
  );
}
