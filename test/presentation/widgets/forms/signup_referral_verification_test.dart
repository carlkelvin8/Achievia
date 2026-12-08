import 'dart:async';

import 'package:achievia/data/data_source/affiliate/affiliate_remote_datasource.dart';
import 'package:achievia/domain/entities/api/affiliate/affiliate_entities.dart';
import 'package:achievia/domain/use_cases/auth/user_use_case.dart';
import 'package:achievia/presentation/provider/affiliate/affiliate_provider.dart';
import 'package:achievia/presentation/provider/auth/event/auth_state_provider.dart';
import 'package:achievia/presentation/widgets/forms/signup_form.dart';
import 'package:achievia/presentation/widgets/inputs/reusable_form_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _UnusedUserUseCase implements UserUseCase {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ReferralRepository implements AffiliateRepository {
  final requests = <String, Completer<ReferralValidationResult>>{};

  @override
  Future<ReferralValidationResult> validateReferralCode(String code) =>
      (requests[code] = Completer<ReferralValidationResult>()).future;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'restored referral fills an empty signup field without replacing input',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            userUseCaseProvider.overrideWithValue(_UnusedUserUseCase()),
            affiliateRepositoryProvider.overrideWithValue(
              _ReferralRepository(),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: SingleChildScrollView(child: SignupForm())),
          ),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SignupForm)),
      );
      container.read(pendingReferralCodeProvider.notifier).setCode('RESTORED');
      await tester.pump();
      final controller = container
          .read(loginFormProvider.notifier)
          .referralCodeController;
      expect(controller.text, 'RESTORED');
      controller.text = 'MANUAL';
      container.read(pendingReferralCodeProvider.notifier).setCode('ANOTHER');
      await tester.pump();
      expect(controller.text, 'MANUAL');
    },
  );

  testWidgets('changing the code discards an older verification result', (
    tester,
  ) async {
    final repository = _ReferralRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          userUseCaseProvider.overrideWithValue(_UnusedUserUseCase()),
          affiliateRepositoryProvider.overrideWithValue(repository),
        ],
        child: const MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: SignupForm())),
        ),
      ),
    );
    final field = find.descendant(
      of: find.byWidgetPredicate(
        (widget) =>
            widget is ReusableField &&
            widget.hintText == 'Referral Code (Optional)',
      ),
      matching: find.byType(TextFormField),
    );
    await tester.ensureVisible(field);
    await tester.enterText(field, 'FIRST1');
    await tester.tap(find.byKey(const ValueKey('signup-verify-referral')));
    await tester.pump();
    await tester.enterText(field, 'SECOND2');
    repository.requests['FIRST1']!.complete(
      const ReferralValidationResult(valid: true),
    );
    await tester.pump();
    expect(find.text('Referral code verified.'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('signup-verify-referral')));
    await tester.pump();
    repository.requests['SECOND2']!.complete(
      const ReferralValidationResult(valid: true),
    );
    await tester.pump();
    expect(find.text('Referral code verified.'), findsOneWidget);
    await tester.enterText(field, 'THIRD3');
    await tester.pump();
    expect(find.text('Referral code verified.'), findsNothing);
  });
}
