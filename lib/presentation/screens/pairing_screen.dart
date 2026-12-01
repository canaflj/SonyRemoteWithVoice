import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_scope.dart';
import '../../domain/entities/tv_device.dart';
import '../../domain/services.dart';
import '../../domain/tv_exception.dart';
import '../widgets/common.dart';
import 'remote_screen.dart';

/// Six-character hexadecimal pairing (the TV shows e.g. "4F0A9C").
class PairingScreen extends StatefulWidget {
  const PairingScreen({super.key, required this.endpoint});

  final TvEndpoint endpoint;

  @override
  State<PairingScreen> createState() => _PairingScreenState();
}

enum _Step { connecting, enterCode, verifying, failed }

class _PairingScreenState extends State<PairingScreen> {
  static const int _codeLength = 6;

  final TextEditingController _code = TextEditingController();
  PairingSession? _session;
  _Step _step = _Step.connecting;
  String? _error;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    unawaited(_begin());
  }

  @override
  void dispose() {
    unawaited(_session?.cancel());
    _code.dispose();
    super.dispose();
  }

  Future<void> _begin() async {
    setState(() {
      _step = _Step.connecting;
      _error = null;
      _code.clear();
    });
    try {
      final session = await context.deps.pairing.beginPairing(widget.endpoint);
      if (!mounted) {
        unawaited(session.cancel());
        return;
      }
      setState(() {
        _session = session;
        _step = _Step.enterCode;
      });
    } on TvException catch (e) {
      if (mounted) {
        setState(() {
          _step = _Step.failed;
          _error = describeError(e.kind);
        });
      }
    }
  }

  Future<void> _submit() async {
    final session = _session;
    if (session == null || _code.text.length != _codeLength) return;
    final deps = context.deps;
    setState(() => _step = _Step.verifying);
    try {
      final device = await session.submitCode(_code.text);
      await deps.devices.save(device);
      unawaited(deps.connection.connect(device));
      if (!mounted) return;
      await Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: (_) => const RemoteScreen()),
        (_) => false,
      );
    } on TvException catch (e) {
      if (!mounted) return;
      if (e.kind == TvErrorKind.invalidCode) {
        // Session still open: let the user correct the code.
        setState(() {
          _step = _Step.enterCode;
          _error = describeError(e.kind);
          _code.clear();
        });
      } else {
        setState(() {
          _step = _Step.failed;
          _error = describeError(e.kind);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text('Pair with ${widget.endpoint.name}')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: switch (_step) {
            _Step.connecting => [
              const SizedBox(height: 48),
              const Center(child: CircularProgressIndicator()),
              const SizedBox(height: 24),
              Text(
                'Asking the TV to show a pairing code…',
                textAlign: TextAlign.center,
                style: text.bodyLarge,
              ),
            ],
            _Step.failed => [
              const Icon(Icons.error_outline, size: 48),
              const SizedBox(height: 16),
              Text(_error ?? 'Pairing failed.', textAlign: TextAlign.center, style: text.bodyLarge),
              const SizedBox(height: 24),
              FilledButton(onPressed: _begin, child: const Text('Try again')),
            ],
            _Step.enterCode || _Step.verifying => _codeEntry(text),
          },
        ),
      ),
    );
  }

  List<Widget> _codeEntry(TextTheme text) => [
    Text('Enter the code shown on your TV', style: text.titleLarge),
    const SizedBox(height: 8),
    Text('It has 6 characters: digits 0–9 and letters A–F.', style: text.bodyMedium),
    const SizedBox(height: 24),
    TextField(
      controller: _code,
      autofocus: true,
      enabled: _step == _Step.enterCode,
      maxLength: _codeLength,
      textAlign: TextAlign.center,
      textCapitalization: TextCapitalization.characters,
      autocorrect: false,
      enableSuggestions: false,
      keyboardType: TextInputType.visiblePassword,
      style: text.headlineMedium?.copyWith(
        letterSpacing: 8,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp('[0-9a-fA-F]')),
        _UpperCaseFormatter(),
      ],
      decoration: InputDecoration(
        border: const OutlineInputBorder(),
        errorText: _error,
        counterText: '',
      ),
      onChanged: (value) {
        if (_error != null) setState(() => _error = null);
        if (value.length == _codeLength) unawaited(_submit());
      },
    ),
    const SizedBox(height: 16),
    FilledButton(
      onPressed: _step == _Step.enterCode ? _submit : null,
      child: _step == _Step.verifying
          ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
          : const Text('Pair'),
    ),
  ];
}

class _UpperCaseFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) =>
      newValue.copyWith(text: newValue.text.toUpperCase());
}
