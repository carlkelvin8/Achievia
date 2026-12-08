import 'dart:convert';
import 'dart:io';

import 'package:achievia/presentation/provider/affiliate/affiliate_provider.dart';
import 'package:achievia/presentation/provider/auth/account_scope.dart';
import 'package:achievia/presentation/provider/home/daily_motivation_provider.dart';
import 'package:achievia/presentation/screens/admin/affiliate_admin_screen.dart';
import 'package:achievia/presentation/screens/affiliate/affiliate_dashboard_screen.dart';
import 'package:achievia/presentation/screens/affiliate/cashback_dashboard_screen.dart';
import 'package:achievia/presentation/screens/affiliate/wallet_ledger_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/referral_staging_repository.dart';

void main() {
  final data =
      jsonDecode(
            File(
              'docs/release-evidence/referral-staging.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>;

  Future<void> pump(
    WidgetTester tester,
    Widget screen, {
    bool buyer = false,
  }) async {
    tester.view.physicalSize = const Size(430, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          affiliateRepositoryProvider.overrideWithValue(
            StagingReferralRepository(data, buyer: buyer),
          ),
          activeAccountIdProvider.overrideWith(
            (ref) => Stream.value('staging-user'),
          ),
          isAdminProvider.overrideWith((ref) async => true),
        ],
        child: MaterialApp(home: screen),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'affiliate dashboard shows staging accumulated balance and per-plan commissions',
    (tester) async {
      await pump(tester, const AffiliateDashboardScreen());
      expect(find.text('ACHUSERA'), findsOneWidget);
      expect(find.text('₱239.70'), findsOneWidget);
      for (final text in [
        '₱14.95 · sub_1m',
        '₱29.95 · sub_3m',
        '₱49.95 · sub_6m',
        '₱84.95 · sub_12m',
      ]) {
        expect(find.text(text), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'buyer cashback wallet and history show staged 5 percent without campaign',
    (tester) async {
      await pump(tester, const CashbackDashboardScreen(), buyer: true);
      expect(find.text('₱14.95'), findsOneWidget);
      expect(find.text('₱14.95 · sub_1m'), findsOneWidget);
      expect(
        find.text('No active cashback campaigns right now.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('wallet transaction history renders staging ledger credits', (
    tester,
  ) async {
    await pump(tester, const WalletLedgerScreen());
    for (final amount in ['+₱14.95', '+₱29.95', '+₱49.95', '+₱84.95']) {
      expect(find.text(amount), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('admin reconciliation shows same staging balances', (
    tester,
  ) async {
    await pump(tester, const AffiliateAdminScreen());
    expect(find.text('Financial Reconciliation'), findsOneWidget);
    expect(find.text('₱239.70'), findsNWidgets(2));
    expect(find.text('₱209.75'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });
}
