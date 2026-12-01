import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../domain/entities/remote_key.dart';
import '../../domain/entities/tv_session_state.dart';
import '../../domain/services.dart';
import '../../domain/tv_exception.dart';
import '../widgets/common.dart';

/// Types into the focused text field on the TV using the phone keyboard.
///
/// The protocol sets the whole field value, so the phone field mirrors the
/// TV field and each change (debounced) replaces it.
class KeyboardScreen extends StatefulWidget {
  const KeyboardScreen({super.key});

  @override
  State<KeyboardScreen> createState() => _KeyboardScreenState();
}

class _KeyboardScreenState extends State<KeyboardScreen> {
  /// Batches fast typing into one update per pause.
  static const Duration _debounce = Duration(milliseconds: 250);

  final TextEditingController _text = TextEditingController();
  Timer? _pending;
  StreamSubscription<TvSessionState>? _subscription;
  bool _fieldActive = false;
  String? _notice;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_subscription != null) return;
    final connection = context.deps.connection;
    _apply(connection.state);
    _subscription = connection.states.listen(_apply);
  }

  void _apply(TvSessionState state) {
    final becameActive = state.textFieldActive && !_fieldActive;
    if (becameActive) _text.text = state.textFieldValue;
    if (state.textFieldActive != _fieldActive) {
      setState(() => _fieldActive = state.textFieldActive);
    }
  }

  @override
  void dispose() {
    _pending?.cancel();
    unawaited(_subscription?.cancel());
    _text.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _pending?.cancel();
    _pending = Timer(_debounce, () => _send(value));
  }

  Future<void> _send(String value) async {
    try {
      final sent = await context.deps.commands.setText(value);
      if (!mounted) return;
      setState(
        () => _notice = sent == value
            ? null
            : 'Some characters were removed because the TV cannot accept them.',
      );
    } on TvException catch (e) {
      if (mounted) showMessage(context, describeError(e.kind));
    }
  }

  Future<void> _submit() async {
    _pending?.cancel();
    await _send(_text.text);
    if (mounted) await runCommand(context, () => context.deps.commands.press(RemoteKey.enter));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Keyboard')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            _fieldActive
                ? 'Typing into the TV\'s text field.'
                : 'Select a text field on the TV (for example a search box). '
                      'The keyboard activates when the TV is ready for text.',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _text,
            enabled: _fieldActive,
            autofocus: true,
            maxLength: maxTvTextLength,
            textInputAction: TextInputAction.send,
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: 'Text for the TV',
              helperText: _notice,
            ),
            onChanged: _onChanged,
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton.icon(
                onPressed: _fieldActive
                    ? () {
                        _text.clear();
                        _onChanged('');
                      }
                    : null,
                icon: const Icon(Icons.clear),
                label: const Text('Clear'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _fieldActive ? _submit : null,
                icon: const Icon(Icons.keyboard_return),
                label: const Text('Enter'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
