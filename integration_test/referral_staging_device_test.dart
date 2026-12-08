import 'dart:convert';

import 'package:achievia/core/constants/app_theme.dart';
import 'package:achievia/presentation/provider/affiliate/affiliate_provider.dart';
import 'package:achievia/presentation/provider/auth/account_scope.dart';
import 'package:achievia/presentation/provider/home/daily_motivation_provider.dart';
import 'package:achievia/presentation/screens/admin/affiliate_admin_screen.dart';
import 'package:achievia/presentation/screens/affiliate/affiliate_dashboard_screen.dart';
import 'package:achievia/presentation/screens/affiliate/affiliate_wallet_hub_screen.dart';
import 'package:achievia/presentation/screens/affiliate/cashback_dashboard_screen.dart';
import 'package:achievia/presentation/screens/affiliate/wallet_ledger_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:go_router/go_router.dart';

import '../test/support/referral_staging_repository.dart';
import '../test/support/referral_staging_fixture.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final data = jsonDecode(referralStagingSnapshotJson) as Map<String, dynamic>;

  testWidgets('verified referral amounts and navigation on Android emulator', (
    tester,
  ) async {
    await binding.convertFlutterSurfaceToImage();

    Future<void> open(Widget screen, {bool buyer = false}) async {
      // A real route push/pop exercises returning to the device host screen.
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () => context.push('/screen'),
                  child: const Text('Open staging screen'),
                ),
              ),
            ),
          ),
          GoRoute(path: '/screen', builder: (context, state) => screen),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            affiliateRepositoryProvider.overrideWithValue(
              StagingReferralRepository(data, buyer: buyer),
            ),
            activeAccountIdProvider.overrideWith(
              (ref) => Stream.value('synthetic-staging-user'),
            ),
            isAdminProvider.overrideWith((ref) async => true),
          ],
          child: MaterialApp.router(
            theme: AppTheme.lightTheme,
            debugShowCheckedModeBanner: false,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open staging screen'));
      await tester.pumpAndSettle();
    }

    Future<void> capture(String name) async {
      expect(tester.takeException(), isNull, reason: name);
      await binding.takeScreenshot(name);
    }

    await open(const AffiliateWalletHubScreen());
    expect(find.text('₱239.70'), findsNWidgets(2));
    await capture('01-affiliate-wallet');
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('Open staging screen'), findsOneWidget);

    await open(const AffiliateDashboardScreen());
    expect(find.text('ACHUSERA'), findsOneWidget);
    expect(find.text('₱239.70'), findsOneWidget);
    await capture('02-affiliate-dashboard');
    await tester.scrollUntilVisible(
      find.text('₱84.95 · sub_12m'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await capture('03-commission-history');

    await open(const CashbackDashboardScreen(), buyer: true);
    expect(find.text('₱14.95'), findsOneWidget);
    expect(find.text('₱14.95 · sub_1m'), findsOneWidget);
    await capture('04-buyer-cashback');

    await open(const WalletLedgerScreen());
    expect(find.text('+₱14.95'), findsOneWidget);
    await capture('05-affiliate-ledger');
    await tester.tap(find.text('Cashback'));
    await tester.pumpAndSettle();
    expect(find.text('No ledger entries match this filter.'), findsOneWidget);
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    expect(find.text('+₱14.95'), findsOneWidget);

    await open(const AffiliateAdminScreen());
    expect(find.text('Financial Reconciliation'), findsOneWidget);
    expect(find.text('₱239.70'), findsNWidgets(2));
    expect(find.text('₱209.75'), findsNWidgets(2));
    await capture('06-admin-reconciliation');
  });
}
