import 'dart:async';

import 'package:achievia/core/utils/oauth_pending.dart';
import 'package:achievia/domain/use_cases/auth/user_use_case.dart';
import 'package:achievia/presentation/provider/auth/event/auth_state_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _GoogleUseCase implements UserUseCase {
  int calls = 0;
  Completer<bool> pending = Completer<bool>();

  @override
  Future<bool> signInWithGoogle() {
    calls++;
    return pending.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  tearDown(clearGoogleSignInPending);

  test(
    'concurrent Google launches are ignored and loading always clears',
    () async {
      final useCase = _GoogleUseCase();
      final container = ProviderContainer(
        overrides: [userUseCaseProvider.overrideWithValue(useCase)],
      );
      addTearDown(container.dispose);
      final notifier = container.read(loginFormProvider.notifier);

      final first = notifier.signInWithGoogle();
      expect(await notifier.signInWithGoogle(), isFalse);
      expect(useCase.calls, 1);
      expect(container.read(loginFormProvider).isLoading, isTrue);

      useCase.pending.complete(true);
      expect(await first, isTrue);
      expect(container.read(loginFormProvider).isLoading, isFalse);
      expect(isGoogleSignInPending(), isTrue);
    },
  );

  test('a failed OAuth launch releases the guard for retry', () async {
    final useCase = _GoogleUseCase();
    final container = ProviderContainer(
      overrides: [userUseCaseProvider.overrideWithValue(useCase)],
    );
    addTearDown(container.dispose);
    final notifier = container.read(loginFormProvider.notifier);

    final first = notifier.signInWithGoogle();
    useCase.pending.complete(false);
    expect(await first, isFalse);
    expect(container.read(loginFormProvider).isLoading, isFalse);
    expect(isGoogleSignInPending(), isFalse);

    useCase.pending = Completer<bool>()..complete(true);
    expect(await notifier.signInWithGoogle(), isTrue);
    expect(useCase.calls, 2);
  });
}
