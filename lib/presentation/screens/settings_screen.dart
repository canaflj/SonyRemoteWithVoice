import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../domain/entities/app_settings.dart';
import 'welcome_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> _forgetAll(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset this phone\'s identity?'),
        content: const Text(
          'This deletes the phone\'s security key and forgets every paired TV. '
          'You will need to pair each TV again.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Reset')),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await context.deps.forgetAllPairings();
    if (!context.mounted) return;
    await Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const WelcomeScreen()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.settings;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final s = controller.value;
          return ListView(
            children: [
              ListTile(
                title: const Text('Touchpad sensitivity'),
                subtitle: Slider(
                  value: s.touchpadSensitivity,
                  min: AppSettings.minSensitivity,
                  max: AppSettings.maxSensitivity,
                  divisions: 6,
                  label: '${s.touchpadSensitivity.toStringAsFixed(2)}×',
                  onChanged: (v) => controller.update(s.copyWith(touchpadSensitivity: v)),
                ),
              ),
              SwitchListTile(
                title: const Text('Vibrate on button press'),
                value: s.hapticFeedback,
                onChanged: (v) => controller.update(s.copyWith(hapticFeedback: v)),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.mic_none),
                title: const Text('Voice language'),
                trailing: DropdownButton<VoiceLanguage>(
                  value: s.voiceLanguage,
                  onChanged: (v) => controller.update(s.copyWith(voiceLanguage: v)),
                  items: [
                    for (final l in VoiceLanguage.values)
                      DropdownMenuItem(value: l, child: Text(l.label)),
                  ],
                ),
              ),
              SwitchListTile(
                title: const Text('Allow cloud speech recognition'),
                subtitle: const Text(
                  'Off: speech is recognised on this phone only. '
                  'On: if no offline voice model is installed, your voice may be sent to '
                  'Google for recognition.',
                ),
                value: s.allowCloudSpeech,
                onChanged: (v) => controller.update(s.copyWith(allowCloudSpeech: v)),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.key_off_outlined),
                title: const Text('Reset phone identity'),
                subtitle: const Text('Delete the security key and forget all TVs'),
                onTap: () => _forgetAll(context),
              ),
              const Divider(),
              const ListTile(
                leading: Icon(Icons.lock_outline),
                title: Text('Privacy'),
                subtitle: Text(
                  'Works only on your local network. No account, no cloud, no analytics. '
                  'The connection to the TV is encrypted (TLS) and the phone\'s key is '
                  'stored in the Android Keystore.',
                ),
              ),
              if (context.deps.isMockTv)
                const ListTile(
                  leading: Icon(Icons.science_outlined),
                  title: Text('Simulated TV'),
                  subtitle: Text(
                    'This development build talks to a simulated TV, not real hardware.',
                  ),
                ),
              const AboutListTile(
                icon: Icon(Icons.info_outline),
                applicationName: 'BRAVIA Remote',
                applicationVersion: '0.1.0',
                applicationLegalese: '© 2026 canaflj · MIT License',
                aboutBoxChildren: [
                  Text(
                    'Unofficial app, not affiliated with or endorsed by Sony or Google. '
                    'Sony and BRAVIA are trademarks of Sony Group Corporation; Android TV '
                    'and YouTube are trademarks of Google LLC. Provided as-is, without warranty.',
                  ),
                  SizedBox(height: 12),
                  Text(
                    'Uses the Android TV Remote protocol v2. Protocol message definitions '
                    'follow the open-source androidtvremote2 project (Apache-2.0).',
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
