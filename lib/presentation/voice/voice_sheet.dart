import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../domain/voice/rule_interpreter.dart';
import '../../domain/voice/voice_command_executor.dart';
import 'voice_controller.dart';

/// Opens the voice sheet and starts listening immediately (the tap on the
/// mic button is the user activation for recording).
Future<void> showVoiceSheet(BuildContext context) {
  final deps = context.deps;
  final settings = context.settings;
  final controller = VoiceController(
    speech: deps.speech,
    interpreter: const RuleBasedInterpreter(),
    executor: VoiceCommandExecutor(commands: deps.commands, connection: deps.connection),
    settings: () => settings.value,
  );
  unawaited(controller.start());
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => VoicePanel(controller: controller),
  ).whenComplete(() async {
    await controller.cancel();
    controller.dispose();
  });
}

class VoicePanel extends StatelessWidget {
  const VoicePanel({super.key, required this.controller});

  final VoiceController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final c = controller;
      final text = Theme.of(context).textTheme;
      final colors = Theme.of(context).colorScheme;
      final listening = c.phase == VoicePhase.listening;
      final (String status, IconData icon) = switch (c.phase) {
        VoicePhase.idle => ('Tap the microphone to speak', Icons.mic_none),
        VoicePhase.preparing => ('Starting…', Icons.mic_none),
        VoicePhase.listening => ('Listening…', Icons.mic),
        VoicePhase.processing => ('Recognising…', Icons.hourglass_top),
        VoicePhase.confirming => ('Please confirm', Icons.help_outline),
        VoicePhase.executing => ('Sending to TV…', Icons.send),
        VoicePhase.done => (
          c.success ? 'Done' : 'Not done',
          c.success ? Icons.check_circle_outline : Icons.error_outline,
        ),
      };
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                liveRegion: true,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 28, color: listening ? colors.primary : null),
                    const SizedBox(width: 8),
                    Text(status, style: text.titleMedium),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                c.transcript.isEmpty ? ' ' : '“${c.transcript}”',
                textAlign: TextAlign.center,
                style: text.headlineSmall,
              ),
              if (c.message != null) ...[
                const SizedBox(height: 12),
                Text(c.message!, textAlign: TextAlign.center, style: text.bodyLarge),
              ],
              const SizedBox(height: 24),
              ..._actions(context, c),
            ],
          ),
        ),
      );
    },
  );

  List<Widget> _actions(BuildContext context, VoiceController c) {
    const height = Size.fromHeight(52);
    return switch (c.phase) {
      VoicePhase.preparing || VoicePhase.listening || VoicePhase.processing => [
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: height),
          onPressed: c.cancel,
          icon: const Icon(Icons.close),
          label: const Text('Cancel'),
        ),
      ],
      VoicePhase.confirming => [
        Text(
          '${c.pending?.description}?',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: height),
                onPressed: c.decline,
                child: const Text('No'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(minimumSize: height),
                onPressed: c.confirm,
                child: const Text('Yes'),
              ),
            ),
          ],
        ),
      ],
      VoicePhase.executing => [const LinearProgressIndicator()],
      VoicePhase.idle || VoicePhase.done => [
        if (c.canDownloadLanguage) ...[
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: height),
            onPressed: c.downloadLanguage,
            icon: const Icon(Icons.download),
            label: const Text('Download offline speech model'),
          ),
          const SizedBox(height: 12),
        ],
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: height),
          onPressed: c.start,
          icon: const Icon(Icons.mic),
          label: const Text('Speak again'),
        ),
      ],
    };
  }
}
