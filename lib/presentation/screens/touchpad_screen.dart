import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../domain/entities/remote_key.dart';
import '../widgets/common.dart';

/// Swipe to move, tap to select.
///
/// The remote protocol has no pointer events, so gestures become D-pad key
/// presses (as in Google's own remote). Each [_baseStepPx] of finger travel,
/// divided by the sensitivity setting, produces one key press.
class TouchpadScreen extends StatefulWidget {
  const TouchpadScreen({super.key});

  @override
  State<TouchpadScreen> createState() => _TouchpadScreenState();
}

class _TouchpadScreenState extends State<TouchpadScreen> {
  /// Finger travel (logical pixels) per step at sensitivity 1.0.
  static const double _baseStepPx = 48;

  Offset _accumulated = Offset.zero;

  void _press(RemoteKey key) => runCommand(context, () => context.deps.commands.press(key));

  void _onPan(DragUpdateDetails details) {
    final step = _baseStepPx / context.settings.value.touchpadSensitivity;
    _accumulated += details.delta;
    // Move along the dominant axis only, so diagonal swipes stay predictable.
    while (_accumulated.dx.abs() >= step || _accumulated.dy.abs() >= step) {
      if (_accumulated.dx.abs() >= _accumulated.dy.abs()) {
        final right = _accumulated.dx > 0;
        _press(right ? RemoteKey.right : RemoteKey.left);
        _accumulated = Offset(_accumulated.dx + (right ? -step : step), 0);
      } else {
        final down = _accumulated.dy > 0;
        _press(down ? RemoteKey.down : RemoteKey.up);
        _accumulated = Offset(0, _accumulated.dy + (down ? -step : step));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Touchpad')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Expanded(
                child: Semantics(
                  label: 'Touchpad. Swipe to move, tap to select.',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _press(RemoteKey.select),
                    onPanStart: (_) => _accumulated = Offset.zero,
                    onPanUpdate: _onPan,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.surfaceContainer,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Center(
                        child: Text(
                          'Swipe to move\nTap to select',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: colors.onSurfaceVariant),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  KeyButton(remoteKey: RemoteKey.back, icon: Icons.arrow_back, label: 'Back'),
                  KeyButton(remoteKey: RemoteKey.home, icon: Icons.home_outlined, label: 'Home'),
                  KeyButton(
                    remoteKey: RemoteKey.playPause,
                    icon: Icons.play_arrow,
                    label: 'Play / pause',
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
