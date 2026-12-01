import 'package:flutter/material.dart';

import '../../domain/entities/remote_key.dart';
import 'common.dart';

/// Directional pad with a central OK button.
class DPad extends StatelessWidget {
  const DPad({super.key});

  static const double _button = 72;
  static const double _gap = 4;

  @override
  Widget build(BuildContext context) {
    const diameter = _button * 3 + _gap * 4;
    return Container(
      width: diameter,
      height: diameter,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Theme.of(context).colorScheme.surfaceContainer,
      ),
      child: const Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          KeyButton(
            remoteKey: RemoteKey.up,
            icon: Icons.keyboard_arrow_up,
            label: 'Up',
            size: _button,
          ),
          SizedBox(height: _gap),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              KeyButton(
                remoteKey: RemoteKey.left,
                icon: Icons.keyboard_arrow_left,
                label: 'Left',
                size: _button,
              ),
              SizedBox(width: _gap),
              KeyButton(
                remoteKey: RemoteKey.select,
                icon: Icons.circle_outlined,
                label: 'OK',
                size: _button,
              ),
              SizedBox(width: _gap),
              KeyButton(
                remoteKey: RemoteKey.right,
                icon: Icons.keyboard_arrow_right,
                label: 'Right',
                size: _button,
              ),
            ],
          ),
          SizedBox(height: _gap),
          KeyButton(
            remoteKey: RemoteKey.down,
            icon: Icons.keyboard_arrow_down,
            label: 'Down',
            size: _button,
          ),
        ],
      ),
    );
  }
}
