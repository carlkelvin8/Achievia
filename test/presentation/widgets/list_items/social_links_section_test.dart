import 'package:achievia/presentation/widgets/list_items/social_links_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows accessible, tappable Instagram and Facebook profiles', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    const urlLauncherChannel = MethodChannel('plugins.flutter.io/url_launcher');
    final launchedUrls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(urlLauncherChannel, (call) async {
          if (call.method == 'launch') {
            launchedUrls.add((call.arguments as Map)['url'] as String);
            return true;
          }
          return false;
        });
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: SocialLinksSection()),
        ),
      ),
    );

    expect(find.text('Follow Achievia'), findsOneWidget);
    expect(find.text('Instagram'), findsOneWidget);
    expect(find.text('@achieviareview'), findsOneWidget);
    expect(find.text('Facebook'), findsOneWidget);
    expect(find.text('Achievia Review'), findsOneWidget);
    expect(find.bySemanticsLabel('Open Achievia on Instagram'), findsOneWidget);
    expect(find.bySemanticsLabel('Open Achievia on Facebook'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('social-link-instagram')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('social-link-facebook')));
    await tester.pumpAndSettle();
    expect(launchedUrls, [
      'https://www.instagram.com/achieviareview/',
      'https://www.facebook.com/profile.php?id=61584529926847',
    ]);
    expect(tester.takeException(), isNull);
    semantics.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(urlLauncherChannel, null);
  });
}
