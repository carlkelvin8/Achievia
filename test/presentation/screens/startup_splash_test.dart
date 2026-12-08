import 'dart:async';
import 'package:achievia/presentation/widgets/overlays/startup_splash.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('waits for initialization and animation before revealing child', (
    tester,
  ) async {
    final initialization = Completer<void>();
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(),
        child: StartupSplash(
          initialize: () => initialization.future,
          child: const Text('destination'),
        ),
      ),
    );
    // Asset decoding runs asynchronously before the animation starts.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('destination'), findsNothing);
    initialization.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('destination'), findsOneWidget);
  });

  testWidgets('reduced motion skips the animation', (tester) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: StartupSplash(
          initialize: () async {},
          child: const Text('destination'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('destination'), findsOneWidget);
  });

  testWidgets('initialization failure displays an error', (tester) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(),
        child: StartupSplash(
          initialize: () async => throw StateError('failure'),
          child: const Text('destination'),
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('Unable to start Achievia'), findsOneWidget);
    expect(find.text('destination'), findsNothing);
  });
}
