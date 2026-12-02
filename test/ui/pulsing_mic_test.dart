import 'package:bravia_remote/presentation/voice/pulsing_mic.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child, {bool disableAnimations = false}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: disableAnimations),
    child: Scaffold(body: Center(child: child)),
  ),
);

void main() {
  testWidgets('pulses while listening and stops afterwards', (tester) async {
    await tester.pumpWidget(_host(const PulsingMic(active: true)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.hasRunningAnimations, isTrue);

    await tester.pumpWidget(
      _host(const PulsingMic(active: false, icon: Icons.check_circle_outline)),
    );
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
    expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
  });

  testWidgets('holds still when the phone asks for fewer animations', (tester) async {
    await tester.pumpWidget(_host(const PulsingMic(active: true), disableAnimations: true));
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
    expect(find.byIcon(Icons.mic), findsOneWidget);
  });
}
