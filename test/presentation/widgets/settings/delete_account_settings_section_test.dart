import 'package:achievia/data/data_source/auth/account_deletion_datasource.dart';
import 'package:achievia/presentation/widgets/settings/delete_account_settings_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeDeletion implements AccountDeletionDataSource {
  int calls = 0;
  Object? error;

  @override
  Future<void> deleteCurrentAccount() async {
    calls++;
    final failure = error;
    if (failure != null) throw failure;
  }
}

void main() {
  late _FakeDeletion fake;
  late int cleared;

  Future<void> open(WidgetTester tester) async {
    fake = _FakeDeletion();
    cleared = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountDeletionProvider.overrideWithValue(fake),
          clearLocalSessionProvider.overrideWithValue(() async => cleared++),
        ],
        child: const MaterialApp(
          home: Scaffold(body: DeleteAccountSettingsSection()),
        ),
      ),
    );
    await tester.tap(find.text('Delete account'));
    await tester.pumpAndSettle();
  }

  const confirmation = ValueKey('delete-account-confirmation');
  const confirm = ValueKey('delete-account-confirm');

  bool confirmEnabled(WidgetTester tester) =>
      tester.widget<TextButton>(find.byKey(confirm)).onPressed != null;

  testWidgets('nothing happens until DELETE is typed and confirmed', (
    tester,
  ) async {
    await open(tester);

    expect(confirmEnabled(tester), isFalse);
    await tester.enterText(find.byKey(confirmation), 'delete it');
    await tester.pump();
    expect(confirmEnabled(tester), isFalse);
    await tester.enterText(find.byKey(confirmation), 'DELETE');
    await tester.pump();
    expect(confirmEnabled(tester), isTrue);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(fake.calls, 0);
    expect(cleared, 0);
  });

  testWidgets('confirming deletes the account and clears the local session', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(find.byKey(confirmation), 'DELETE');
    await tester.pump();
    await tester.tap(find.byKey(confirm));
    await tester.pump();

    expect(fake.calls, 1);
    expect(cleared, 1);
    await tester.pump();
    expect(find.text('Your account has been deleted.'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('a failure says the account still exists', (tester) async {
    await open(tester);
    fake.error = Exception('boom');
    await tester.enterText(find.byKey(confirmation), 'DELETE');
    await tester.pump();
    await tester.tap(find.byKey(confirm));
    await tester.pump();
    await tester.pump();

    expect(cleared, 0);
    expect(find.textContaining('Your account was not deleted'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('a staff account gets its own message', (tester) async {
    await open(tester);
    fake.error = const StaffAccountDeletionException();
    await tester.enterText(find.byKey(confirmation), 'DELETE');
    await tester.pump();
    await tester.tap(find.byKey(confirm));
    await tester.pump();
    await tester.pump();

    expect(cleared, 0);
    expect(
      find.text('Staff accounts cannot be deleted from the app.'),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });
}
