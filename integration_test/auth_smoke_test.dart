import 'package:achievia/main.dart' as app;
import 'package:achievia/presentation/widgets/inputs/reusable_form_field.dart';
import 'package:achievia/presentation/screens/auth/login_screen.dart';
import 'package:achievia/presentation/screens/auth/signup_screen.dart';
import 'package:achievia/presentation/screens/auth/forgot_password_screen_handler.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

Finder field(String hint) => find.byWidgetPredicate(
  (widget) => widget is ReusableField && widget.hintText == hint,
);

Future<void> tapVisible(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('signed-out launch, login validation, and auth navigation', (
    tester,
  ) async {
    // Use a signed-out emulator. This test never submits valid credentials,
    // creates accounts, sends reset emails, or signs out an existing session.
    await app.main();
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(
      find.byType(LoginScreen),
      findsOneWidget,
      reason: 'Run this smoke test on a signed-out emulator.',
    );
    expect(find.byKey(const ValueKey('login-logo')), findsOneWidget);

    await tapVisible(tester, find.text('Log in'));
    expect(find.text('Email is required'), findsOneWidget);
    expect(find.text('Password is required'), findsOneWidget);

    await tester.enterText(field('Email'), 'invalid-email');
    await tester.enterText(field('Password'), 'short');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Log in'));
    expect(find.text('Email is required'), findsNothing);
    expect(find.text('Password is required'), findsNothing);
    expect(find.textContaining('valid email'), findsOneWidget);
    expect(find.textContaining('Password must be 8+'), findsOneWidget);

    final password = find.descendant(
      of: field('Password'),
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(password).obscureText, isTrue);
    await tapVisible(tester, find.byIcon(Icons.visibility_off));
    expect(tester.widget<EditableText>(password).obscureText, isFalse);
    await tapVisible(tester, find.byIcon(Icons.visibility));
    expect(tester.widget<EditableText>(password).obscureText, isTrue);

    await tapVisible(tester, find.text('Register'));
    expect(find.byType(SignupScreen), findsOneWidget);
    expect(find.text('Create your account'), findsOneWidget);
    expect(field('First Name'), findsOneWidget);
    await tapVisible(tester, find.byIcon(Icons.arrow_back));
    expect(find.byType(LoginScreen), findsOneWidget);

    await tapVisible(tester, find.text('Forgot Password?'));
    expect(find.byType(ForgotPasswordScreenHandler), findsOneWidget);
    expect(find.text('Reset your password'), findsOneWidget);
    await tapVisible(tester, find.text('Continue >'));
    expect(find.text('email is required'), findsOneWidget);
    await tapVisible(tester, find.byIcon(Icons.arrow_back));
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
