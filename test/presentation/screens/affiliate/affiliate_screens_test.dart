import 'package:achievia/data/data_source/affiliate/affiliate_remote_datasource.dart';
import 'package:achievia/domain/entities/api/affiliate/affiliate_entities.dart';
import 'package:achievia/presentation/provider/affiliate/affiliate_provider.dart';
import 'package:achievia/presentation/provider/auth/account_scope.dart';
import 'package:achievia/presentation/provider/home/daily_motivation_provider.dart';
import 'package:achievia/presentation/screens/admin/affiliate_admin_screen.dart';
import 'package:achievia/presentation/screens/affiliate/affiliate_dashboard_screen.dart';
import 'package:achievia/presentation/screens/affiliate/affiliate_wallet_hub_screen.dart';
import 'package:achievia/presentation/screens/affiliate/cashback_dashboard_screen.dart';
import 'package:achievia/presentation/screens/affiliate/wallet_ledger_screen.dart';
import 'package:achievia/presentation/screens/affiliate/withdrawal_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeAffiliateRepository implements AffiliateRepository {
  FakeAffiliateRepository({
    this.profile,
    this.wallet = const WalletSummary(
      lifetimeAffiliateCentavos: 50000,
      pendingAffiliateCentavos: 10000,
      availableAffiliateCentavos: 25000,
      paidAffiliateCentavos: 15000,
      pendingCashbackCentavos: 0,
      availableCashbackCentavos: 3000,
      minWithdrawalCentavos: 10000,
      cashbackWithdrawable: false,
      payoutProviderEnabled: false,
    ),
  });

  AffiliateProfile? profile;
  WalletSummary wallet;
  final List<WithdrawalRequest> withdrawals = [];
  ProgramSettings settings = const ProgramSettings(
    affiliateEnabled: true,
    cashbackEnabled: true,
    allowCashbackWithAffiliate: true,
    cashbackWithdrawable: false,
    defaultCommissionType: CommissionType.percentage,
    defaultCommissionBps: 1000,
    defaultCommissionCentavos: 0,
    commissionAppliesToRenewals: true,
    commissionHoldingDays: 0,
    minWithdrawalCentavos: 10000,
    payoutProviderEnabled: false,
    autoApproveAffiliates: true,
  );

  @override
  Future<ReferralValidationResult> validateReferralCode(String code) async =>
      ReferralValidationResult(
        valid: code.toUpperCase() == 'ACHVALID',
        code: code.toUpperCase(),
      );

  @override
  Future<bool> applyReferralCode(String code, {String source = 'link'}) async =>
      true;

  @override
  Future<ProgramSettings> getProgramSettings() async => settings;

  @override
  Future<AffiliateProfile?> getMyAffiliateProfile() async => profile;

  @override
  Future<AffiliateProfile> enrollAffiliate({String? preferredCode}) async {
    profile = AffiliateProfile(
      userId: 'u1',
      referralCode: (preferredCode ?? 'ACH12345').toUpperCase(),
      status: AffiliateStatus.active,
    );
    return profile!;
  }

  @override
  Future<WalletSummary> getMyWalletSummary() async => wallet;

  @override
  Future<List<ReferralAttribution>> getMyReferrals({
    int limit = 50,
    int offset = 0,
  }) async => const [];

  @override
  Future<List<AffiliateCommission>> getMyCommissions({
    int limit = 50,
    int offset = 0,
  }) async => const [];

  @override
  Future<List<CashbackCampaign>> getActiveCashbackCampaigns() async => [
    CashbackCampaign(
      id: 'c1',
      title: 'MTLE 5% Cashback',
      rewardType: CommissionType.percentage,
      rewardBps: 500,
      rewardCentavos: 0,
      maxCashbackCentavos: 10000,
      minAmountCentavos: 29900,
      startsAt: DateTime(2026, 11, 1),
    ),
  ];

  @override
  Future<List<CashbackTransaction>> getMyCashbackTransactions({
    int limit = 50,
    int offset = 0,
  }) async => const [];

  @override
  Future<List<WalletLedgerEntry>> getMyLedgerEntries({
    int limit = 50,
    int offset = 0,
  }) async => [
    WalletLedgerEntry(
      id: 'l1',
      userId: 'u1',
      bucket: 'affiliate_available',
      entryType: 'commission_credit',
      amountCentavos: 25000,
      balanceAfterCentavos: 25000,
      referenceType: 'affiliate_commission',
      description: 'Commission for sub_3m',
      createdAt: DateTime(2026, 11, 20),
    ),
  ];

  @override
  Future<List<WithdrawalRequest>> getMyWithdrawals({
    int limit = 50,
    int offset = 0,
  }) async => withdrawals;

  @override
  Future<WithdrawalRequest> requestWithdrawal({
    required int amountCentavos,
    required PayoutMethod payoutMethod,
    required String accountName,
    required String accountNumber,
    required String idempotencyKey,
    String sourceBucket = 'affiliate_available',
  }) async {
    final req = WithdrawalRequest(
      id: 'w1',
      userId: 'u1',
      amountCentavos: amountCentavos,
      sourceBucket: sourceBucket,
      payoutMethod: payoutMethod,
      payoutAccountName: accountName,
      payoutAccountNumber: accountNumber,
      status: WithdrawalStatus.pending,
      createdAt: DateTime.now(),
    );
    withdrawals.add(req);
    return req;
  }

  @override
  Future<ProgramSettings> adminUpdateProgramSettings(
    Map<String, dynamic> patch,
  ) async => settings;

  @override
  Future<List<AffiliateProfile>> adminListAffiliates({
    String? status,
    String? search,
    int limit = 50,
    int offset = 0,
  }) async => const [];

  @override
  Future<AffiliateProfile> adminUpdateAffiliate({
    required String affiliateUserId,
    required AffiliateStatus status,
    CommissionType? customCommissionType,
    int? customCommissionBps,
    int? customCommissionCentavos,
    String? notes,
  }) async => profile!;

  @override
  Future<List<ReferralAttribution>> adminListReferrals({
    String? search,
    int limit = 50,
    int offset = 0,
  }) async => const [];

  @override
  Future<List<AffiliateCommission>> adminListCommissions({
    String? status,
    int limit = 50,
    int offset = 0,
  }) async => const [];

  @override
  Future<List<CashbackCampaign>> adminListCashbackCampaigns({
    int limit = 50,
    int offset = 0,
  }) async => const [];

  @override
  Future<CashbackCampaign> adminUpsertCashbackCampaign(
    Map<String, dynamic> payload,
  ) async => CashbackCampaign(
    id: 'c1',
    title: 'Saved',
    rewardType: CommissionType.percentage,
    rewardBps: 500,
    rewardCentavos: 0,
    startsAt: DateTime.now(),
  );

  @override
  Future<List<WithdrawalRequest>> adminListWithdrawals({
    String? status,
    int limit = 50,
    int offset = 0,
  }) async => withdrawals;

  @override
  Future<WithdrawalRequest> adminProcessWithdrawal({
    required String withdrawalId,
    required String action,
    String? payoutReference,
    String? adminNotes,
  }) async => withdrawals.first;

  @override
  Future<List<AffiliateFraudFlag>> adminListFraudFlags({
    String? status,
    int limit = 50,
    int offset = 0,
  }) async => const [];

  @override
  Future<AffiliateFraudFlag> adminResolveFraudFlag({
    required String flagId,
    required FraudFlagStatus status,
  }) async => const AffiliateFraudFlag(
    id: 'f1',
    flagType: 'test',
    severity: 'low',
    status: FraudFlagStatus.dismissed,
  );

  @override
  Future<List<FinancialAuditLog>> adminListAuditLogs({
    int limit = 50,
    int offset = 0,
  }) async => const [];

  @override
  Future<AdminReconciliationSummary> adminReconciliationSummary() async =>
      const AdminReconciliationSummary(
        totalPaidOrdersCentavos: 100000,
        totalCommissionsCentavos: 10000,
        totalCashbackCentavos: 5000,
      );
}

Widget _wrap(
  FakeAffiliateRepository repo,
  Widget child, {
  bool isAdmin = false,
}) {
  return ProviderScope(
    overrides: [
      affiliateRepositoryProvider.overrideWithValue(repo),
      activeAccountIdProvider.overrideWith((ref) => Stream.value('u1')),
      isAdminProvider.overrideWith((ref) async => isAdmin),
    ],
    child: MaterialApp(home: child),
  );
}

void main() {
  testWidgets('Wallet hub displays live affiliate & cashback balances', (
    tester,
  ) async {
    final repo = FakeAffiliateRepository();
    await tester.pumpWidget(_wrap(repo, const AffiliateWalletHubScreen()));
    await tester.pumpAndSettle();

    expect(find.text('₱250'), findsOneWidget);
    expect(find.text('₱100'), findsOneWidget);
    expect(find.text('₱500'), findsOneWidget);
    expect(find.text('₱30'), findsOneWidget);
    expect(
      find.text('Cashback credits are non-withdrawable reward credits.'),
      findsOneWidget,
    );
  });

  testWidgets('Affiliate dashboard enrolls user and shows referral code', (
    tester,
  ) async {
    final repo = FakeAffiliateRepository();
    await tester.pumpWidget(_wrap(repo, const AffiliateDashboardScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Join Affiliate Program'), findsOneWidget);
    await tester.tap(find.text('Join Affiliate Program'));
    await tester.pumpAndSettle();

    expect(find.text('ACH12345'), findsOneWidget);
    expect(find.text('Copy Code'), findsOneWidget);
    expect(find.text('Copy Link'), findsOneWidget);
  });

  testWidgets('Cashback dashboard shows active campaign', (tester) async {
    final repo = FakeAffiliateRepository();
    await tester.pumpWidget(_wrap(repo, const CashbackDashboardScreen()));
    await tester.pumpAndSettle();

    expect(find.text('MTLE 5% Cashback'), findsOneWidget);
  });

  testWidgets('Withdrawal screen validates and submits request', (tester) async {
    final repo = FakeAffiliateRepository();
    await tester.pumpWidget(_wrap(repo, const WithdrawalScreen()));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).at(0), '150');
    await tester.enterText(find.byType(TextFormField).at(1), 'Juan Dela Cruz');
    await tester.enterText(find.byType(TextFormField).at(2), '09171234567');
    await tester.tap(find.text('Submit Withdrawal Request'));
    await tester.pumpAndSettle();

    expect(repo.withdrawals.length, 1);
    expect(repo.withdrawals.first.amountCentavos, 15000);
  });

  testWidgets('Wallet ledger renders entries', (tester) async {
    final repo = FakeAffiliateRepository();
    await tester.pumpWidget(_wrap(repo, const WalletLedgerScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Commission for sub_3m'), findsOneWidget);
    expect(find.text('+₱250'), findsOneWidget);
  });

  testWidgets('Admin screen blocks non-admins', (tester) async {
    final repo = FakeAffiliateRepository();
    await tester.pumpWidget(
      _wrap(repo, const AffiliateAdminScreen(), isAdmin: false),
    );
    await tester.pumpAndSettle();
    expect(find.text('Admins only.'), findsOneWidget);
  });

  testWidgets('Admin screen renders settings and reconciliation for admins', (
    tester,
  ) async {
    final repo = FakeAffiliateRepository();
    await tester.pumpWidget(
      _wrap(repo, const AffiliateAdminScreen(), isAdmin: true),
    );
    await tester.pumpAndSettle();
    expect(find.text('Settings & Recon'), findsOneWidget);
    expect(find.text('Affiliate Program Enabled'), findsOneWidget);
  });
}
