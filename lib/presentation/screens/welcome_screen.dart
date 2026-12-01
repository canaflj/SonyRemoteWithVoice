import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import 'discovery_screen.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              const Icon(Icons.settings_remote, size: 72),
              const SizedBox(height: 24),
              Text('BRAVIA Remote', style: text.headlineMedium, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              Text(
                'Control your Sony BRAVIA over your home Wi-Fi.\n'
                'No account, no ads, no internet connection needed.',
                style: text.bodyLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              Text(
                'Before you start: turn the TV on and connect this phone to the same '
                'Wi-Fi network as the TV.',
                style: text.bodyMedium,
                textAlign: TextAlign.center,
              ),
              if (context.deps.isMockTv) ...[
                const SizedBox(height: 16),
                Text(
                  'Development build: using a simulated TV (pairing code 40BEEF).',
                  style: text.bodySmall,
                  textAlign: TextAlign.center,
                ),
              ],
              const Spacer(),
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                onPressed: () =>
                    Navigator.of(context)
                        .push(MaterialPageRoute<void>(builder: (_) => const DiscoveryScreen())),
                icon: const Icon(Icons.search),
                label: const Text('Find my TV'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
