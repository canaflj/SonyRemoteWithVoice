import 'package:flutter/material.dart';

/// The voice panel's microphone. While [active] (listening) it glows and sends
/// out soft rings, so it is obvious the phone is recording. Otherwise it shows
/// [icon] for the current step without moving.
///
/// When the phone's "remove animations" accessibility setting is on, the
/// active state is a steady glow instead of a pulse.
class PulsingMic extends StatefulWidget {
  const PulsingMic({super.key, required this.active, this.icon = Icons.mic, this.size = 72});

  final bool active;
  final IconData icon;

  /// Diameter of the centre circle. The rings spread out to twice this.
  final double size;

  @override
  State<PulsingMic> createState() => _PulsingMicState();
}

class _PulsingMicState extends State<PulsingMic> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  bool get _animate => widget.active && !MediaQuery.disableAnimationsOf(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(PulsingMic oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    if (_animate) {
      if (!_pulse.isAnimating) _pulse.repeat();
    } else {
      _pulse
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final active = widget.active;
    final size = widget.size;
    return SizedBox.square(
      dimension: size * 2,
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (context, _) => Stack(
          alignment: Alignment.center,
          children: [
            // Two rings half a cycle apart, each growing and fading out.
            if (_animate)
              for (final offset in const [0.0, 0.5])
                _ring(colors.primary, (_pulse.value + offset) % 1.0, size),
            AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: active ? colors.primary : colors.surfaceContainerHighest,
                boxShadow: active
                    ? [
                        BoxShadow(
                          color: colors.primary.withValues(alpha: 0.6),
                          blurRadius: 16 + 12 * _glow,
                          spreadRadius: 2 + 4 * _glow,
                        ),
                      ]
                    : null,
              ),
              child: Icon(
                widget.icon,
                size: size * 0.5,
                color: active ? colors.onPrimary : colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Glow strength: rises and falls once per cycle; steady when not pulsing.
  double get _glow => _animate ? (1 - (2 * _pulse.value - 1).abs()) : 0.5;

  static Widget _ring(Color color, double t, double size) {
    final diameter = size * (1 + t);
    return IgnorePointer(
      child: Container(
        width: diameter,
        height: diameter,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color.withValues(alpha: 0.35 * (1 - t)),
        ),
      ),
    );
  }
}
